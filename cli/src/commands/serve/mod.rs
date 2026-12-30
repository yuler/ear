// Integration and security regression tests live in ./tests.rs, ./group_tests.rs, ./study_tests.rs, and ./remote_tests.rs.
pub mod auth;
pub mod catalog;
pub mod catalog_ops;
pub mod crypto;
pub mod group;
pub mod http;
pub mod http_io;
pub mod http_v2;
pub mod http_v2_ws;
pub mod lan;
pub mod port;
pub mod remote;
pub mod state;
pub mod state_group;
pub mod state_types;
pub mod study;
pub mod util;
pub mod ws;
#[cfg(test)]
mod group_tests;
#[cfg(test)]
mod remote_tests;
#[cfg(test)]
mod study_tests;
#[cfg(test)]
mod tests;

use crate::cli::ServeArgs;
use crate::emit::emit_json;
use catalog::MediaCatalog;
use group::NowPlayingPresence;
use port::{bind_mirror_port, remembered_port};
use serde::Deserialize;
use serde_json::json;
use state::{default_library_dir, detect_lan_ip, MirrorState, ServerSnapshot};
use study::StudyStore;
use std::io::{self, BufRead};
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

const MAX_CONCURRENT_CONNECTIONS: usize = 64;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ControlCommand {
    cmd: String,
    device_id: Option<String>,
    url: Option<String>,
    now_playing: Option<NowPlayingPresence>,
    command: Option<remote::RemoteControlCommand>,
    state: Option<remote::RemotePlaybackState>,
}

struct ActiveConnectionGuard {
    counter: Arc<AtomicUsize>,
}

impl ActiveConnectionGuard {
    fn try_acquire(counter: &Arc<AtomicUsize>, max: usize) -> Option<Self> {
        let mut cur = counter.load(Ordering::Acquire);
        loop {
            if cur >= max {
                return None;
            }
            match counter.compare_exchange_weak(cur, cur + 1, Ordering::AcqRel, Ordering::Acquire) {
                Ok(_) => {
                    return Some(Self {
                        counter: Arc::clone(counter),
                    });
                }
                Err(actual) => cur = actual,
            }
        }
    }
}

impl Drop for ActiveConnectionGuard {
    fn drop(&mut self) {
        self.counter.fetch_sub(1, Ordering::AcqRel);
    }
}

fn should_emit_json_events(as_json: bool, control_stdin: bool) -> bool {
    // `--control-stdin` is the desktop NDJSON control protocol; always emit
    // JSON events even if an older desktop bundle omits `--json`.
    as_json || control_stdin
}

pub fn run(opts: &ServeArgs, as_json: bool) -> Result<(), String> {
    let emit_events = should_emit_json_events(as_json, opts.control_stdin);
    let library_dir = opts.library_dir.clone().unwrap_or_else(default_library_dir);
    let data_dir = library_dir
        .parent()
        .unwrap_or(&library_dir)
        .to_path_buf();
    let state_file = opts
        .state_file
        .clone()
        .unwrap_or_else(|| data_dir.join("mirror-state.json"));
    let study_store = Arc::new(StudyStore::new(data_dir.join("study")));

    let remembered = if opts.port.is_none() {
        remembered_port(&state_file)
    } else {
        None
    };
    let (listener, actual_port) = bind_mirror_port(opts.port, remembered)?;
    let advertised_host = opts.host.clone().unwrap_or_else(detect_lan_ip);

    let catalog = Arc::new(MediaCatalog::new(library_dir));
    let mirror_state = Arc::new(Mutex::new(MirrorState::load_or_init(
        state_file,
        opts.name.clone(),
        advertised_host,
        actual_port,
    )?));
    let running = Arc::new(AtomicBool::new(true));
    let active_connections = Arc::new(AtomicUsize::new(0));
    let remote_broker = Arc::new(remote::RemoteBroker::new(if emit_events {
        Some(Arc::new(|event: serde_json::Value| {
            emit_json(event);
        }))
    } else {
        None
    }));

    let emit_snapshot = Arc::new(move |snap: ServerSnapshot| {
        if emit_events {
            emit_json(json!({
                "v": 1,
                "type": "state",
                "state": snap,
            }));
        } else {
            println!(
                "Pairing code updated: {} (paired devices: {}, videos: {})",
                snap.code,
                snap.devices.len(),
                snap.library_count
            );
        }
    });

    let initial_count = catalog.scan().len();
    let initial = mirror_state.lock().unwrap().snapshot(initial_count);
    if emit_events {
        emit_json(json!({
            "v": 1,
            "type": "ready",
            "state": initial,
        }));
    } else {
        println!(
            "Ear LAN mirror server listening on http://{}:{}",
            initial.host, initial.port
        );
        println!("  Host name:    {}", initial.server_name);
        println!("  Pairing code: {}", initial.code);
        println!("  Videos:       {}", initial.library_count);
    }

    // Background ticker rotates the 4-digit pairing code every 2 minutes (while unlocked).
    {
        let st = Arc::clone(&mirror_state);
        let cat = Arc::clone(&catalog);
        let run_flag = Arc::clone(&running);
        let emit_cb = Arc::clone(&emit_snapshot);
        thread::spawn(move || {
            while run_flag.load(Ordering::Relaxed) {
                thread::sleep(Duration::from_secs(1));
                let changed = {
                    let mut guard = st.lock().unwrap();
                    let rotated = guard.ensure_fresh_code().unwrap_or(false);
                    let pruned = guard.prune_expired_now_playing();
                    rotated || pruned
                };
                if changed {
                    let count = cat.scan().len();
                    let snap = st.lock().unwrap().snapshot(count);
                    emit_cb(snap);
                }
            }
        });
    }

    // Optional NDJSON control loop on stdin (used by Desktop app).
    if opts.control_stdin {
        let st = Arc::clone(&mirror_state);
        let cat = Arc::clone(&catalog);
        let run_flag = Arc::clone(&running);
        let emit_cb = Arc::clone(&emit_snapshot);
        let broker = Arc::clone(&remote_broker);
        thread::spawn(move || {
            let stdin = io::stdin();
            for line in stdin.lock().lines().map_while(Result::ok) {
                let trimmed = line.trim();
                if trimmed.is_empty() {
                    continue;
                }
                let Ok(cmd) = serde_json::from_str::<ControlCommand>(trimmed) else {
                    continue;
                };
                match cmd.cmd.as_str() {
                    "refresh_code" => {
                        let ok = {
                            let mut guard = st.lock().unwrap();
                            guard.reopen_pairing().is_ok()
                        };
                        if ok {
                            let count = cat.scan().len();
                            let snap = st.lock().unwrap().snapshot(count);
                            emit_cb(snap);
                        }
                    }
                    "remove_device" => {
                        if let Some(id) = cmd.device_id.as_deref() {
                            let count = cat.scan().len();
                            let snap = {
                                let mut guard = st.lock().unwrap();
                                guard.remove_device(id);
                                guard.snapshot(count)
                            };
                            broker.disconnect_device(id);
                            emit_cb(snap);
                        }
                    }
                    "reset_group_key" => {
                        let (ok, server_id) = {
                            let mut guard = st.lock().unwrap();
                            (guard.reset_group_key().is_ok(), guard.server_id.clone())
                        };
                        if ok {
                            broker.disconnect_all(Some(&server_id));
                            let count = cat.scan().len();
                            let snap = st.lock().unwrap().snapshot(count);
                            emit_cb(snap);
                        }
                    }
                    "set_manual_endpoint" => {
                        let count = cat.scan().len();
                        let snap = {
                            let mut guard = st.lock().unwrap();
                            guard.set_manual_endpoint(cmd.url.clone());
                            guard.snapshot(count)
                        };
                        emit_cb(snap);
                    }
                    "set_now_playing" => {
                        let count = cat.scan().len();
                        let snap = {
                            let mut guard = st.lock().unwrap();
                            if let Some(mut presence) = cmd.now_playing {
                                presence.device_id = guard.server_id.clone();
                                if presence.device_name.trim().is_empty() {
                                    presence.device_name = guard.server_name.clone();
                                }
                                presence.role = guard.role;
                                guard.set_now_playing(presence);
                            } else {
                                let server_id = guard.server_id.clone();
                                guard.clear_now_playing(&server_id);
                            }
                            guard.snapshot(count)
                        };
                        emit_cb(snap);
                    }
                    "send_remote_command" => {
                        if let Some(mut remote_cmd) = cmd.command {
                            let (server_id, server_name) = {
                                let guard = st.lock().unwrap();
                                (guard.server_id.clone(), guard.server_name.clone())
                            };
                            if remote_cmd.from_device_id.trim().is_empty() {
                                remote_cmd.from_device_id = server_id.clone();
                            }
                            if remote_cmd.from_device_name.trim().is_empty() {
                                remote_cmd.from_device_name = server_name;
                            }
                            if remote_cmd.sent_at == 0 {
                                remote_cmd.sent_at = state::now_secs();
                            }
                            let _ = broker.route_command(remote_cmd, &server_id);
                        }
                    }
                    "publish_remote_state" => {
                        let count = cat.scan().len();
                        let (snap, updated_state, clear_id) = {
                            let mut guard = st.lock().unwrap();
                            let server_id = guard.server_id.clone();
                            let server_name = guard.server_name.clone();
                            let role = guard.role;
                            if let Some(mut playback) = cmd.state {
                                playback.device_id = server_id.clone();
                                if playback.device_name.trim().is_empty() {
                                    playback.device_name = server_name;
                                }
                                playback.role = role;
                                if playback.updated_at == 0 {
                                    playback.updated_at = state::now_secs();
                                }
                                if let Some(presence) = playback.to_now_playing_presence() {
                                    guard.set_now_playing(presence);
                                } else {
                                    guard.clear_now_playing(&server_id);
                                }
                                (guard.snapshot(count), Some(playback), None)
                            } else {
                                guard.clear_now_playing(&server_id);
                                (guard.snapshot(count), None, Some(server_id))
                            }
                        };
                        if let Some(playback) = updated_state {
                            broker.update_state(playback);
                        } else if let Some(id) = clear_id {
                            broker.clear_state(&id);
                        }
                        emit_cb(snap);
                    }
                    "status" => {
                        let count = cat.scan().len();
                        let snap = st.lock().unwrap().snapshot(count);
                        emit_cb(snap);
                    }
                    "stop" => {
                        run_flag.store(false, Ordering::Relaxed);
                        break;
                    }
                    _ => {}
                }
            }
            run_flag.store(false, Ordering::Relaxed);
        });
    }

    listener
        .set_nonblocking(true)
        .map_err(|e| format!("Failed to set nonblocking accept: {e}"))?;

    while running.load(Ordering::Relaxed) {
        match listener.accept() {
            Ok((mut stream, _peer)) => {
                let _ = stream.set_nonblocking(false);
                let Some(conn_guard) =
                    ActiveConnectionGuard::try_acquire(&active_connections, MAX_CONCURRENT_CONNECTIONS)
                else {
                    http::write_service_unavailable(&mut stream);
                    continue;
                };
                let st = Arc::clone(&mirror_state);
                let cat = Arc::clone(&catalog);
                let study = Arc::clone(&study_store);
                let broker = Arc::clone(&remote_broker);
                let emit_cb = Arc::clone(&emit_snapshot);
                let spawned = thread::Builder::new()
                    .name("ear-serve-conn".to_string())
                    .spawn(move || {
                        let _guard = conn_guard;
                        http::handle_connection_full(
                            stream,
                            st,
                            cat,
                            study,
                            broker,
                            emit_cb.as_ref(),
                        );
                    });
                if spawned.is_err() {
                    // conn_guard was moved into closure and dropped on failure.
                }
            }
            Err(err) if err.kind() == io::ErrorKind::WouldBlock => {
                thread::sleep(Duration::from_millis(25));
            }
            Err(_) => {
                thread::sleep(Duration::from_millis(50));
            }
        }
    }

    Ok(())
}
