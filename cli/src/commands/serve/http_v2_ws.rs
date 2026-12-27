//! Real-time WebSocket endpoint (`GET /v2/remote/ws`) for Group M4 remote playback control.

use crate::commands::serve::catalog::{now_secs, MediaCatalog};
use crate::commands::serve::group::{is_device_revoked, DeviceRole};
use crate::commands::serve::http_io::{write_json, HttpRequest};
use crate::commands::serve::http_v2::require_group_auth;
use crate::commands::serve::remote::{RemoteBroker, RemoteEnvelope};
use crate::commands::serve::state::{MirrorState, ServerSnapshot};
use crate::commands::serve::ws::{self, WsFrame};
use serde_json::json;
use std::net::{Shutdown, TcpStream};
use std::sync::{Arc, Mutex};
use std::time::Duration;

pub(crate) fn handle_v2_remote_ws(
    mut stream: TcpStream,
    req: &HttpRequest,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
    remote_broker: &Arc<RemoteBroker>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) {
    let Some(auth) = require_group_auth(&mut stream, req, state, catalog, on_change) else {
        return;
    };

    let upgrade_ok = req
        .headers
        .get("upgrade")
        .map(|v| v.eq_ignore_ascii_case("websocket"))
        .unwrap_or(false);
    let ws_key = req
        .headers
        .get("sec-websocket-key")
        .map(|s| s.trim())
        .filter(|s| !s.is_empty());
    let Some(ws_key) = ws_key.filter(|_| upgrade_ok) else {
        let _ = write_json(
            &mut stream,
            400,
            "Bad Request",
            &json!({ "error": "invalid_websocket_upgrade" }),
        );
        return;
    };

    let accept_key = ws::compute_accept_key(ws_key);
    if ws::write_handshake_response(&mut stream, &accept_key).is_err() {
        return;
    }

    let _ = stream.set_read_timeout(None);
    let _ = stream.set_write_timeout(Some(Duration::from_secs(15)));

    let Ok(write_stream) = stream.try_clone() else {
        return;
    };
    let shared_writer = Arc::new(Mutex::new(write_stream));
    let caller_id = auth.device_id;
    let (conn_id, rx, initial_states) = remote_broker.register_client(&caller_id);

    if let Ok(snapshot_json) = serde_json::to_string(&RemoteEnvelope::StateSnapshot {
        states: initial_states,
    }) {
        let mut w = shared_writer.lock().unwrap();
        if ws::write_text_frame(&mut *w, &snapshot_json).is_err() {
            drop(w);
            remote_broker.unregister_client(&caller_id, conn_id);
            return;
        }
    }

    let writer_clone = Arc::clone(&shared_writer);
    let writer_handle = std::thread::Builder::new()
        .name("ear-ws-writer".to_string())
        .spawn(move || {
            while let Ok(msg) = rx.recv() {
                let mut w = writer_clone.lock().unwrap();
                if ws::write_text_frame(&mut *w, &msg).is_err() {
                    break;
                }
            }
        });

    let send_envelope = |env: &RemoteEnvelope| -> bool {
        let Ok(payload) = serde_json::to_string(env) else {
            return false;
        };
        let mut w = shared_writer.lock().unwrap();
        ws::write_text_frame(&mut *w, &payload).is_ok()
    };

    loop {
        match ws::read_frame(&mut stream) {
            Ok(WsFrame::Ping(payload)) => {
                let mut w = shared_writer.lock().unwrap();
                if ws::write_pong_frame(&mut *w, &payload).is_err() {
                    break;
                }
            }
            Ok(WsFrame::Pong(_)) => {}
            Ok(WsFrame::Close) => {
                let mut w = shared_writer.lock().unwrap();
                let _ = ws::write_close_frame(&mut *w);
                break;
            }
            Ok(WsFrame::Text(text)) => {
                let (hub_device_id, caller_name, caller_role, revoked) = {
                    let guard = state.lock().unwrap();
                    let revoked = is_device_revoked(&guard.revocations, &caller_id);
                    let (name, role) = if caller_id == guard.server_id {
                        (guard.server_name.clone(), guard.role)
                    } else if let Some(dev) = guard.devices.iter().find(|d| d.id == caller_id) {
                        (dev.name.clone(), dev.role)
                    } else {
                        ("Group Device".to_string(), DeviceRole::Mobile)
                    };
                    (guard.server_id.clone(), name, role, revoked)
                };
                if revoked {
                    let _ = send_envelope(&RemoteEnvelope::Error {
                        message: "revoked".to_string(),
                    });
                    let mut w = shared_writer.lock().unwrap();
                    let _ = ws::write_close_frame(&mut *w);
                    break;
                }

                let envelope = match serde_json::from_str::<RemoteEnvelope>(&text) {
                    Ok(env) => env,
                    Err(_) => {
                        if !send_envelope(&RemoteEnvelope::Error {
                            message: "invalid_json".to_string(),
                        }) {
                            break;
                        }
                        continue;
                    }
                };

                match envelope {
                    RemoteEnvelope::Command(mut cmd) => {
                        if !cmd.from_device_id.trim().is_empty() && cmd.from_device_id != caller_id {
                            if !send_envelope(&RemoteEnvelope::Error {
                                message: "device_id_mismatch".to_string(),
                            }) {
                                break;
                            }
                            continue;
                        }
                        cmd.from_device_id = caller_id.clone();
                        if cmd.from_device_name.trim().is_empty() {
                            cmd.from_device_name = caller_name;
                        }
                        if cmd.sent_at == 0 {
                            cmd.sent_at = now_secs();
                        }
                        let command_id = cmd.command_id.clone();
                        let target_device_id = cmd.target_device_id.clone();
                        let (delivered, reason) =
                            remote_broker.route_command(cmd, &hub_device_id);
                        if !send_envelope(&RemoteEnvelope::Ack {
                            command_id,
                            target_device_id,
                            delivered,
                            reason,
                        }) {
                            break;
                        }
                    }
                    RemoteEnvelope::State {
                        state: mut playback,
                    } => {
                        if !playback.device_id.trim().is_empty() && playback.device_id != caller_id {
                            if !send_envelope(&RemoteEnvelope::Error {
                                message: "device_id_mismatch".to_string(),
                            }) {
                                break;
                            }
                            continue;
                        }
                        playback.device_id = caller_id.clone();
                        if playback.device_name.trim().is_empty() {
                            playback.device_name = caller_name;
                        }
                        playback.role = caller_role;
                        if playback.updated_at == 0 {
                            playback.updated_at = now_secs();
                        }
                        {
                            let mut guard = state.lock().unwrap();
                            if let Some(presence) = playback.to_now_playing_presence() {
                                guard.set_now_playing(presence);
                            } else {
                                guard.clear_now_playing(&caller_id);
                            }
                        }
                        remote_broker.update_state(playback);
                    }
                    RemoteEnvelope::Ack { .. }
                    | RemoteEnvelope::StateSnapshot { .. }
                    | RemoteEnvelope::Error { .. } => {}
                }
            }
            Err(_) => break,
        }
    }

    remote_broker.unregister_client(&caller_id, conn_id);
    let _ = stream.shutdown(Shutdown::Both);
    if let Ok(handle) = writer_handle {
        let _ = handle.join();
    }
}
