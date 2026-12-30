//! Group v2 HTTP endpoints with HMAC-SHA256 authentication, transitive trust, gossip sync, and video deletion.
// Real-time WebSocket remote playback endpoint lives in ./http_v2_ws.rs.

use crate::commands::serve::auth::SignedRequestHeaders;
use crate::commands::serve::catalog::{now_secs, MediaCatalog};
use crate::commands::serve::group::{DeviceRole, GroupSyncRequest};
use crate::commands::serve::http_io::{serve_video_asset, write_json, HttpRequest};
use crate::commands::serve::lan::DeviceEndpoint;
use crate::commands::serve::state::{MirrorState, PairError, ServerSnapshot};
use crate::commands::serve::study::{StudyStore, SyncedStudyState};
use crate::commands::serve::util::is_safe_video_id;
use serde::Deserialize;
use serde_json::json;
use std::net::TcpStream;
use std::sync::{Arc, Mutex};

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct GroupJoinRequestBody {
    code: String,
    #[serde(default)]
    device_name: Option<String>,
    #[serde(default)]
    device_id: Option<String>,
    #[serde(default)]
    role: Option<DeviceRole>,
    #[serde(default)]
    endpoints: Option<Vec<DeviceEndpoint>>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct GroupRevokeRequestBody {
    target_device_id: String,
}

#[derive(Default, Deserialize)]
#[serde(rename_all = "camelCase")]
struct StudySyncRequestBody {
    #[serde(default)]
    since: Option<u64>,
    #[serde(default)]
    states: Vec<SyncedStudyState>,
}

pub(crate) fn handle_v2_health(stream: &mut TcpStream, state: &Arc<Mutex<MirrorState>>) {
    let body = {
        let guard = state.lock().unwrap();
        json!({
            "ok": true,
            "protocolVersion": 2,
            "serverId": guard.server_id,
            "serverName": guard.server_name,
            "shortName": guard.short_name(),
            "groupId": guard.group_id,
            "groupName": guard.group_name,
            "keyVersion": guard.group_key_version,
            "role": guard.role,
            "endpoints": guard.endpoints,
            "version": env!("CARGO_PKG_VERSION"),
        })
    };
    let _ = write_json(stream, 200, "OK", &body);
}

pub(crate) fn handle_v2_group_join(
    stream: &mut TcpStream,
    req: &HttpRequest,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) {
    let Ok(payload) = serde_json::from_slice::<GroupJoinRequestBody>(&req.body) else {
        let _ = write_json(
            stream,
            400,
            "Bad Request",
            &json!({ "error": "invalid_json" }),
        );
        return;
    };
    let library_count = catalog.scan().len();
    let (result, snap) = {
        let mut guard = state.lock().unwrap();
        let res = guard.join_group(
            &payload.code,
            payload.device_name.as_deref().unwrap_or("iPhone"),
            payload.device_id.as_deref(),
            payload.role.unwrap_or(DeviceRole::Mobile),
            payload.endpoints.unwrap_or_default(),
            library_count,
        );
        let snapshot = guard.snapshot(library_count);
        (res, snapshot)
    };
    match result {
        Ok(join_payload) => {
            on_change(snap);
            let body = serde_json::to_value(&join_payload).unwrap_or_else(|_| json!({}));
            let _ = write_json(stream, 200, "OK", &body);
        }
        Err(PairError::Locked) => {
            on_change(snap);
            let _ = write_json(
                stream,
                429,
                "Too Many Requests",
                &json!({ "error": "pair_locked" }),
            );
        }
        Err(PairError::CodeExpired) => {
            on_change(snap);
            let _ = write_json(
                stream,
                401,
                "Unauthorized",
                &json!({ "error": "code_expired" }),
            );
        }
        Err(PairError::InvalidCode { attempts_remaining }) => {
            on_change(snap);
            let _ = write_json(
                stream,
                401,
                "Unauthorized",
                &json!({ "error": "invalid_code", "attemptsRemaining": attempts_remaining }),
            );
        }
        Err(PairError::EntropyUnavailable(_)) => {
            let _ = write_json(
                stream,
                503,
                "Service Unavailable",
                &json!({ "error": "entropy_unavailable" }),
            );
        }
    }
}

pub(crate) fn handle_v2_group_sync(
    stream: &mut TcpStream,
    req: &HttpRequest,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) {
    let Some(auth) = require_group_auth(stream, req, state, catalog, on_change) else {
        return;
    };
    let payload = if req.body.is_empty() {
        GroupSyncRequest::default()
    } else {
        match serde_json::from_slice::<GroupSyncRequest>(&req.body) {
            Ok(p) => p,
            Err(_) => {
                let _ = write_json(
                    stream,
                    400,
                    "Bad Request",
                    &json!({ "error": "invalid_json" }),
                );
                return;
            }
        }
    };
    let library_count = catalog.scan().len();
    let (body, snap) = {
        let mut guard = state.lock().unwrap();
        let now = now_secs();
        let (host_device, members, revocations) =
            guard.sync_group_at(now, &auth.device_id, payload, library_count);
        let active_sessions = guard.active_sessions_at(now);
        let resp = json!({
            "ok": true,
            "groupId": guard.group_id,
            "groupName": guard.group_name,
            "keyVersion": guard.group_key_version,
            "hostDevice": host_device,
            "members": members,
            "revocations": revocations,
            "activeSessions": active_sessions,
            "libraryCount": library_count,
        });
        let snapshot = guard.snapshot(library_count);
        (resp, snapshot)
    };
    on_change(snap);
    let _ = write_json(stream, 200, "OK", &body);
}

pub(crate) fn handle_v2_group_revoke(
    stream: &mut TcpStream,
    req: &HttpRequest,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) -> Option<String> {
    let auth = require_group_auth(stream, req, state, catalog, on_change)?;
    let Ok(payload) = serde_json::from_slice::<GroupRevokeRequestBody>(&req.body) else {
        let _ = write_json(
            stream,
            400,
            "Bad Request",
            &json!({ "error": "invalid_json" }),
        );
        return None;
    };
    let library_count = catalog.scan().len();
    let outcome = {
        let mut guard = state.lock().unwrap();
        if guard.revoke_device(&payload.target_device_id, &auth.device_id) {
            let revoked_id = payload.target_device_id.trim().to_string();
            let body = json!({
                "ok": true,
                "revokedDeviceId": revoked_id,
                "revocations": guard.revocations,
            });
            let snap = guard.snapshot(library_count);
            Some((revoked_id, body, snap))
        } else {
            None
        }
    };
    match outcome {
        Some((revoked_id, body, snap)) => {
            on_change(snap);
            let _ = write_json(stream, 200, "OK", &body);
            Some(revoked_id)
        }
        None => {
            let _ = write_json(
                stream,
                400,
                "Bad Request",
                &json!({ "error": "invalid_target" }),
            );
            None
        }
    }
}

pub(crate) fn handle_v2_library(
    stream: &mut TcpStream,
    req: &HttpRequest,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) {
    let Some(_auth) = require_group_auth(stream, req, state, catalog, on_change) else {
        return;
    };
    let items = catalog.scan();
    let caption_updates = catalog.scan_caption_updates();
    let (group_id, device_id, device_name) = {
        let guard = state.lock().unwrap();
        (
            guard.group_id.clone(),
            guard.server_id.clone(),
            guard.server_name.clone(),
        )
    };
    let body = json!({
        "groupId": group_id,
        "deviceId": device_id,
        "deviceName": device_name,
        "items": items,
        "captionUpdates": caption_updates,
    });
    let _ = write_json(stream, 200, "OK", &body);
}

pub(crate) fn handle_v2_video_asset(
    stream: &mut TcpStream,
    req: &HttpRequest,
    path: &str,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) {
    let rest = &path["/v2/videos/".len()..];
    let parts: Vec<&str> = rest.split('/').collect();
    // AVURLAsset HTTP Range streaming reuses the same static signed headers across multiple
    // byte-range requests; allow reusable nonces only for read-only GET .../media while
    // still enforcing HMAC signature, groupId, revocation, and timestamp window checks.
    let is_media_stream = req.method == "GET" && parts.len() == 2 && parts[1] == "media";
    let Some(_auth) =
        require_group_auth_with_replay(stream, req, state, catalog, on_change, !is_media_stream)
    else {
        return;
    };
    if parts.len() != 2 {
        let _ = write_json(stream, 404, "Not Found", &json!({ "error": "not_found" }));
        return;
    }
    serve_video_asset(stream, req, parts[0], parts[1], catalog);
}

pub(crate) fn handle_v2_video_delete(
    stream: &mut TcpStream,
    req: &HttpRequest,
    path: &str,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) {
    let Some(_auth) = require_group_auth(stream, req, state, catalog, on_change) else {
        return;
    };
    let video_id = &path["/v2/videos/".len()..];
    match catalog.delete_video(video_id) {
        Ok(true) => {
            let count = catalog.scan().len();
            let snap = state.lock().unwrap().snapshot(count);
            on_change(snap);
            let _ = write_json(
                stream,
                200,
                "OK",
                &json!({ "ok": true, "deleted": true, "videoId": video_id }),
            );
        }
        Ok(false) => {
            let _ = write_json(stream, 404, "Not Found", &json!({ "error": "not_found" }));
        }
        Err(err) => {
            let _ = write_json(stream, 400, "Bad Request", &json!({ "error": err }));
        }
    }
}

pub(crate) fn handle_v2_study_sync(
    stream: &mut TcpStream,
    req: &HttpRequest,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
    study_store: &Arc<StudyStore>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) {
    let Some(_auth) = require_group_auth(stream, req, state, catalog, on_change) else {
        return;
    };
    let payload = if req.body.is_empty() {
        StudySyncRequestBody::default()
    } else {
        match serde_json::from_slice::<StudySyncRequestBody>(&req.body) {
            Ok(p) => p,
            Err(_) => {
                let _ = write_json(
                    stream,
                    400,
                    "Bad Request",
                    &json!({ "error": "invalid_json" }),
                );
                return;
            }
        }
    };
    if !payload.states.is_empty() {
        let _ = study_store.merge_batch(payload.states);
    }
    let states = study_store.load_since(payload.since);
    let body = json!({
        "ok": true,
        "serverTime": now_secs(),
        "states": states,
    });
    let _ = write_json(stream, 200, "OK", &body);
}

pub(crate) fn handle_v2_study_get(
    stream: &mut TcpStream,
    req: &HttpRequest,
    path: &str,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
    study_store: &Arc<StudyStore>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) {
    let Some(_auth) = require_group_auth(stream, req, state, catalog, on_change) else {
        return;
    };
    let video_id = &path["/v2/study/".len()..];
    if !is_safe_video_id(video_id) {
        let _ = write_json(
            stream,
            400,
            "Bad Request",
            &json!({ "error": "invalid_video_id" }),
        );
        return;
    }
    match study_store.load_one(video_id) {
        Some(study_state) => {
            let body = serde_json::to_value(&study_state).unwrap_or_else(|_| json!({}));
            let _ = write_json(stream, 200, "OK", &body);
        }
        None => {
            let _ = write_json(stream, 404, "Not Found", &json!({ "error": "not_found" }));
        }
    }
}

pub(crate) fn require_group_auth(
    stream: &mut TcpStream,
    req: &HttpRequest,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) -> Option<SignedRequestHeaders> {
    require_group_auth_with_replay(stream, req, state, catalog, on_change, true)
}

fn require_group_auth_with_replay(
    stream: &mut TcpStream,
    req: &HttpRequest,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
    check_replay: bool,
) -> Option<SignedRequestHeaders> {
    let (result, admitted) = {
        let mut guard = state.lock().unwrap();
        let before = guard.devices.len();
        let res = guard.verify_group_request_with_replay(
            &req.headers,
            &req.method,
            &req.path,
            &req.body,
            check_replay,
        );
        let after = guard.devices.len();
        (res, after > before)
    };
    match result {
        Ok(parsed) => {
            if admitted {
                let count = catalog.scan().len();
                let snap = state.lock().unwrap().snapshot(count);
                on_change(snap);
            }
            Some(parsed)
        }
        Err(err) => {
            let _ = write_json(
                stream,
                401,
                "Unauthorized",
                &json!({ "error": err.error_code() }),
            );
            None
        }
    }
}
