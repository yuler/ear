// Group v2 HMAC-authenticated endpoints live in ./http_v2.rs.
// HTTP transport, range streaming, and shared asset helpers live in ./http_io.rs.
pub use crate::commands::serve::http_io::{parse_byte_range, write_service_unavailable};

use crate::commands::serve::catalog::MediaCatalog;
use crate::commands::serve::http_io::{
    read_request, serve_video_asset, write_json, HttpReadError, HttpRequest,
};
use crate::commands::serve::http_v2;
use crate::commands::serve::http_v2_ws;
use crate::commands::serve::remote::RemoteBroker;
use crate::commands::serve::state::{DeviceInventoryItem, MirrorState, PairError, ServerSnapshot};
use crate::commands::serve::study::StudyStore;
use serde::Deserialize;
use serde_json::json;
use std::net::TcpStream;
use std::sync::{Arc, Mutex};
use std::time::Duration;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct PairRequestBody {
    code: String,
    device_name: Option<String>,
    device_id: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct DeviceStatusBody {
    synced_count: usize,
    total_count: usize,
    background: Option<bool>,
    #[serde(default)]
    items: Option<Vec<DeviceInventoryItem>>,
}

pub fn handle_connection(
    stream: TcpStream,
    state: Arc<Mutex<MirrorState>>,
    catalog: Arc<MediaCatalog>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) {
    let study_dir = catalog
        .library_dir
        .parent()
        .unwrap_or(&catalog.library_dir)
        .join("study");
    handle_connection_with_study(
        stream,
        state,
        catalog,
        Arc::new(StudyStore::new(study_dir)),
        on_change,
    );
}

pub fn handle_connection_with_study(
    stream: TcpStream,
    state: Arc<Mutex<MirrorState>>,
    catalog: Arc<MediaCatalog>,
    study_store: Arc<StudyStore>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) {
    handle_connection_full(
        stream,
        state,
        catalog,
        study_store,
        Arc::new(RemoteBroker::noop()),
        on_change,
    );
}

pub fn handle_connection_full(
    mut stream: TcpStream,
    state: Arc<Mutex<MirrorState>>,
    catalog: Arc<MediaCatalog>,
    study_store: Arc<StudyStore>,
    remote_broker: Arc<RemoteBroker>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) {
    let _ = stream.set_write_timeout(Some(Duration::from_secs(60)));

    let req = match read_request(&mut stream) {
        Ok(req) => req,
        Err(HttpReadError::Eof) => return,
        Err(HttpReadError::HeaderTooLarge) => {
            let _ = write_json(
                &mut stream,
                431,
                "Request Header Fields Too Large",
                &json!({ "error": "header_too_large" }),
            );
            return;
        }
        Err(HttpReadError::BodyTooLarge) => {
            let _ = write_json(
                &mut stream,
                413,
                "Payload Too Large",
                &json!({ "error": "body_too_large" }),
            );
            return;
        }
        Err(HttpReadError::Timeout) => {
            let _ = write_json(
                &mut stream,
                408,
                "Request Timeout",
                &json!({ "error": "request_timeout" }),
            );
            return;
        }
        Err(HttpReadError::BadRequest) => {
            let _ = write_json(
                &mut stream,
                400,
                "Bad Request",
                &json!({ "error": "bad_request" }),
            );
            return;
        }
    };

    // Native mirror clients never send browser Origin headers; reject browser CSRF/LAN probing.
    if req.headers.contains_key("origin") {
        let _ = write_json(
            &mut stream,
            403,
            "Forbidden",
            &json!({ "error": "origin_not_allowed" }),
        );
        return;
    }

    let clean_path = req.path.split('?').next().unwrap_or(&req.path);
    match (req.method.as_str(), clean_path) {
        // ---- Group v2 API ----
        ("GET", "/v2/health") => http_v2::handle_v2_health(&mut stream, &state),
        ("GET", "/v2/remote/ws") => {
            http_v2_ws::handle_v2_remote_ws(
                stream,
                &req,
                &state,
                &catalog,
                &remote_broker,
                on_change,
            );
            return;
        }
        ("POST", "/v2/group/join") => {
            http_v2::handle_v2_group_join(&mut stream, &req, &state, &catalog, on_change);
        }
        ("POST", "/v2/group/sync") => {
            http_v2::handle_v2_group_sync(&mut stream, &req, &state, &catalog, on_change);
        }
        ("POST", "/v2/group/revoke") => {
            if let Some(revoked_id) =
                http_v2::handle_v2_group_revoke(&mut stream, &req, &state, &catalog, on_change)
            {
                remote_broker.disconnect_device(&revoked_id);
            }
        }
        ("GET", "/v2/library") => {
            http_v2::handle_v2_library(&mut stream, &req, &state, &catalog, on_change);
        }
        ("POST", "/v2/study/sync") => {
            http_v2::handle_v2_study_sync(
                &mut stream,
                &req,
                &state,
                &catalog,
                &study_store,
                on_change,
            );
        }
        ("GET", p) if p.starts_with("/v2/study/") => {
            http_v2::handle_v2_study_get(
                &mut stream,
                &req,
                p,
                &state,
                &catalog,
                &study_store,
                on_change,
            );
        }
        ("GET", p) if p.starts_with("/v2/videos/") => {
            http_v2::handle_v2_video_asset(&mut stream, &req, p, &state, &catalog, on_change);
        }
        ("DELETE", p) if p.starts_with("/v2/videos/") => {
            http_v2::handle_v2_video_delete(&mut stream, &req, p, &state, &catalog, on_change);
        }

        // ---- Legacy v1 LAN Mirror API ----
        ("GET", "/v1/health") => {
            let body = {
                let guard = state.lock().unwrap();
                json!({
                    "ok": true,
                    "serverId": guard.server_id,
                    "serverName": guard.server_name,
                    "shortName": guard.short_name(),
                    "version": env!("CARGO_PKG_VERSION"),
                    "transport": "lan",
                })
            };
            let _ = write_json(&mut stream, 200, "OK", &body);
        }
        ("POST", "/v1/pair") => handle_pair(&mut stream, &req, &state, &catalog, on_change),
        ("GET", "/v1/library") => handle_library(&mut stream, &req, &state, &catalog),
        ("POST", "/v1/device/status") => {
            handle_device_status(&mut stream, &req, &state, &catalog, on_change);
        }
        ("POST", "/v1/unpair") => handle_unpair(&mut stream, &req, &state, &catalog, on_change),
        ("GET", p) if p.starts_with("/v1/videos/") => {
            handle_video_asset(&mut stream, &req, p, &state, &catalog);
        }
        _ => {
            let _ = write_json(&mut stream, 404, "Not Found", &json!({ "error": "not_found" }));
        }
    }
}

fn handle_pair(
    stream: &mut TcpStream,
    req: &HttpRequest,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) {
    let Ok(payload) = serde_json::from_slice::<PairRequestBody>(&req.body) else {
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
        let res = guard.pair_device(
            &payload.code,
            payload.device_name.as_deref().unwrap_or("iPhone"),
            payload.device_id.as_deref(),
            library_count,
        );
        let snapshot = guard.snapshot(library_count);
        (res, snapshot)
    };
    match result {
        Ok(issued) => {
            on_change(snap.clone());
            let body = json!({
                "serverId": snap.server_id,
                "serverName": snap.server_name,
                "shortName": snap.short_name,
                "deviceId": issued.device.id,
                "token": issued.token,
                "transport": "lan",
            });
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

fn handle_library(
    stream: &mut TcpStream,
    req: &HttpRequest,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
) {
    let Some(_device_id) = require_auth(stream, req, state) else {
        return;
    };
    let items = catalog.scan();
    let caption_updates = catalog.scan_caption_updates();
    let (server_id, server_name, short_name) = {
        let guard = state.lock().unwrap();
        (
            guard.server_id.clone(),
            guard.server_name.clone(),
            guard.short_name(),
        )
    };
    let body = json!({
        "serverId": server_id,
        "serverName": server_name,
        "shortName": short_name,
        "items": items,
        "captionUpdates": caption_updates,
    });
    let _ = write_json(stream, 200, "OK", &body);
}

fn handle_device_status(
    stream: &mut TcpStream,
    req: &HttpRequest,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) {
    let Some(device_id) = require_auth(stream, req, state) else {
        return;
    };
    let Ok(payload) = serde_json::from_slice::<DeviceStatusBody>(&req.body) else {
        let _ = write_json(
            stream,
            400,
            "Bad Request",
            &json!({ "error": "invalid_json" }),
        );
        return;
    };
    let library_count = catalog.scan().len();
    let snap = {
        let mut guard = state.lock().unwrap();
        guard.update_device_status(
            &device_id,
            payload.synced_count,
            payload.total_count,
            payload.background.unwrap_or(false),
            payload.items,
        );
        guard.snapshot(library_count)
    };
    on_change(snap);
    let _ = write_json(stream, 200, "OK", &json!({ "ok": true }));
}

fn handle_unpair(
    stream: &mut TcpStream,
    req: &HttpRequest,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
    on_change: &(dyn Fn(ServerSnapshot) + Send + Sync),
) {
    let Some(device_id) = require_auth(stream, req, state) else {
        return;
    };
    let library_count = catalog.scan().len();
    let snap = {
        let mut guard = state.lock().unwrap();
        guard.remove_device(&device_id);
        guard.snapshot(library_count)
    };
    on_change(snap);
    let _ = write_json(stream, 200, "OK", &json!({ "ok": true }));
}

fn handle_video_asset(
    stream: &mut TcpStream,
    req: &HttpRequest,
    path: &str,
    state: &Arc<Mutex<MirrorState>>,
    catalog: &Arc<MediaCatalog>,
) {
    let Some(_device_id) = require_auth(stream, req, state) else {
        return;
    };
    let rest = &path["/v1/videos/".len()..];
    let parts: Vec<&str> = rest.split('/').collect();
    if parts.len() != 2 {
        let _ = write_json(stream, 404, "Not Found", &json!({ "error": "not_found" }));
        return;
    }
    serve_video_asset(stream, req, parts[0], parts[1], catalog);
}

fn require_auth(
    stream: &mut TcpStream,
    req: &HttpRequest,
    state: &Arc<Mutex<MirrorState>>,
) -> Option<String> {
    let auth = req
        .headers
        .get("authorization")
        .map(String::as_str)
        .unwrap_or("");
    let token = auth.strip_prefix("Bearer ").map(str::trim).unwrap_or("");
    if token.is_empty() {
        let _ = write_json(
            stream,
            401,
            "Unauthorized",
            &json!({ "error": "unpaired" }),
        );
        return None;
    }
    let verified = {
        let mut guard = state.lock().unwrap();
        guard.verify_token(token)
    };
    if verified.is_none() {
        let _ = write_json(
            stream,
            401,
            "Unauthorized",
            &json!({ "error": "unpaired" }),
        );
    }
    verified
}
