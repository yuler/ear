use super::*;
use crate::commands::serve::auth::{
    sign_request, HEADER_DEVICE_ID, HEADER_GROUP_ID, HEADER_NONCE, HEADER_SIGNATURE,
    HEADER_TIMESTAMP,
};
use crate::commands::serve::crypto::hmac_sha256_hex;
use crate::commands::serve::group::{DeviceRole, RevokedDevice};
use crate::commands::serve::lan::{build_server_endpoints, EndpointKind};
use std::fs;
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

static TEST_COUNTER: AtomicU64 = AtomicU64::new(0);

fn unique_tmp_dir(prefix: &str) -> PathBuf {
    let seq = TEST_COUNTER.fetch_add(1, Ordering::Relaxed);
    let dir = std::env::temp_dir().join(format!(
        "ear-{prefix}-{}-{}-{seq}",
        std::process::id(),
        state::now_secs()
    ));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    dir
}

fn send_http(port: u16, raw_request: &str) -> (u16, String, Vec<u8>) {
    let mut sock = TcpStream::connect(("127.0.0.1", port)).unwrap();
    let _ = sock.write_all(raw_request.as_bytes());
    let mut resp = Vec::new();
    let mut buf = [0u8; 4096];
    loop {
        match sock.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => resp.extend_from_slice(&buf[..n]),
            Err(e) if e.kind() == std::io::ErrorKind::ConnectionReset && !resp.is_empty() => break,
            Err(e) => panic!("read HTTP response failed: {e}"),
        }
    }
    let sep = resp
        .windows(4)
        .position(|w| w == b"\r\n\r\n")
        .expect("HTTP header separator");
    let head = String::from_utf8_lossy(&resp[..sep]).to_string();
    let status = head
        .lines()
        .next()
        .unwrap()
        .split_whitespace()
        .nth(1)
        .unwrap()
        .parse::<u16>()
        .unwrap();
    (status, head, resp[sep + 4..].to_vec())
}

#[allow(clippy::too_many_arguments)]
fn send_signed_http(
    port: u16,
    method: &str,
    path: &str,
    body: &str,
    group_id: &str,
    group_secret: &str,
    device_id: &str,
    timestamp: u64,
    nonce: &str,
) -> (u16, String, Vec<u8>) {
    let sig = sign_request(
        group_secret,
        method,
        path,
        timestamp,
        nonce,
        device_id,
        body.as_bytes(),
    );
    let raw = format!(
        "{method} {path} HTTP/1.1\r\n\
         Host: 127.0.0.1\r\n\
         Content-Type: application/json\r\n\
         Content-Length: {}\r\n\
         {HEADER_GROUP_ID}: {group_id}\r\n\
         {HEADER_DEVICE_ID}: {device_id}\r\n\
         {HEADER_TIMESTAMP}: {timestamp}\r\n\
         {HEADER_NONCE}: {nonce}\r\n\
         {HEADER_SIGNATURE}: {sig}\r\n\r\n\
         {body}",
        body.len()
    );
    send_http(port, &raw)
}

fn spawn_test_server(
    st: Arc<Mutex<MirrorState>>,
    cat: Arc<MediaCatalog>,
) -> (u16, Arc<AtomicBool>, thread::JoinHandle<()>) {
    let listener = TcpListener::bind(("127.0.0.1", 0)).unwrap();
    let port = listener.local_addr().unwrap().port();
    listener.set_nonblocking(true).unwrap();
    let stop = Arc::new(AtomicBool::new(false));
    let stop_srv = Arc::clone(&stop);
    let handle = thread::spawn(move || {
        let noop = |_s: ServerSnapshot| {};
        while !stop_srv.load(Ordering::Relaxed) {
            if let Ok((stream, _)) = listener.accept() {
                let _ = stream.set_nonblocking(false);
                http::handle_connection(stream, Arc::clone(&st), Arc::clone(&cat), &noop);
            } else {
                thread::sleep(Duration::from_millis(5));
            }
        }
    });
    (port, stop, handle)
}

#[test]
fn group_v2_hmac_join_replay_skew_transitive_trust_and_revocation_gossip() {
    assert_eq!(
        hmac_sha256_hex(b"key", b"The quick brown fox jumps over the lazy dog"),
        "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8"
    );

    let tmp = unique_tmp_dir("group-v2-e2e");
    let lib_dir = tmp.join("library");
    let vid_dir = lib_dir.join("vid12345678");
    fs::create_dir_all(&vid_dir).unwrap();
    let media_path = vid_dir.join("vid12345678.mp4");
    fs::write(&media_path, b"abcdefghij0123456789").unwrap();
    let cap_path = vid_dir.join("captions.json");
    fs::write(&cap_path, r#"{"videoId":"vid12345678","cues":[]}"#).unwrap();
    fs::write(
        lib_dir.join("vid12345678.json"),
        serde_json::to_string(&json!({
            "videoId": "vid12345678",
            "title": "Group Sync Video",
            "state": "ready",
            "videoPath": media_path.to_string_lossy(),
            "captionsPath": cap_path.to_string_lossy(),
            "updatedAt": 1700000000000u64
        }))
        .unwrap(),
    )
    .unwrap();

    let state_path = tmp.join("mirror-state.json");
    let cat = Arc::new(MediaCatalog::new(lib_dir));
    let mut initial_state = MirrorState::load_or_init(
        state_path.clone(),
        Some("Studio Mac".to_string()),
        "192.168.1.20".to_string(),
        32783,
    )
    .unwrap();
    initial_state.set_tailscale_ip(Some("100.89.181.44".to_string()));
    initial_state.set_manual_endpoint(Some("https://studio.example.com".to_string()));

    // Verify v2 pair URL includes gid and Tailscale IP
    let pair_url = initial_state.pair_url();
    assert!(pair_url.starts_with("ear://group/join?v=2&"));
    assert!(pair_url.contains(&format!("gid={}", initial_state.group_id)));
    assert!(pair_url.contains("&ts=100.89.181.44"));

    let join_code = initial_state.code.clone();
    let st = Arc::new(Mutex::new(initial_state));
    let (port, stop, handle) = spawn_test_server(Arc::clone(&st), Arc::clone(&cat));

    // 1. GET /v2/health (unauthenticated) + CSRF Origin check
    let (status, _, body) = send_http(port, "GET /v2/health HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n");
    assert_eq!(status, 200);
    let health: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert_eq!(health["ok"], true);
    assert_eq!(health["protocolVersion"], 2);
    assert_eq!(health["role"], "hub");
    assert_eq!(health["endpoints"].as_array().unwrap().len(), 3);

    let (csrf_status, _, _) = send_http(
        port,
        "GET /v2/health HTTP/1.1\r\nHost: 127.0.0.1\r\nOrigin: https://evil.example\r\n\r\n",
    );
    assert_eq!(csrf_status, 403);

    // 2. POST /v2/group/join with 4-digit pairing code
    let join_body = json!({
        "code": join_code,
        "deviceName": "Alice iPhone",
        "deviceId": "ios-alice",
        "role": "mobile"
    })
    .to_string();
    let (status, _, body) = send_http(
        port,
        &format!(
            "POST /v2/group/join HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: {}\r\n\r\n{}",
            join_body.len(),
            join_body
        ),
    );
    assert_eq!(status, 200);
    let joined: serde_json::Value = serde_json::from_slice(&body).unwrap();
    let group_id = joined["groupId"].as_str().unwrap().to_string();
    let group_secret = joined["groupSecret"].as_str().unwrap().to_string();
    assert_eq!(joined["deviceId"], "ios-alice");
    assert_eq!(joined["keyVersion"], 1);
    assert_eq!(joined["hostDevice"]["role"], "hub");

    let now = state::now_secs();

    // 3. GET /v2/library with valid HMAC signature
    let (status, _, body) = send_signed_http(
        port,
        "GET",
        "/v2/library?ignored=1",
        "",
        &group_id,
        &group_secret,
        "ios-alice",
        now,
        "nonce-lib-1",
    );
    assert_eq!(status, 200);
    let lib: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert_eq!(lib["groupId"], group_id);
    assert_eq!(lib["deviceName"], "Studio Mac");
    assert_eq!(lib["items"].as_array().unwrap().len(), 1);

    // 4. Replay attack with identical nonce is rejected with 401 replay_detected
    let (status, _, body) = send_signed_http(
        port,
        "GET",
        "/v2/library?ignored=1",
        "",
        &group_id,
        &group_secret,
        "ios-alice",
        now,
        "nonce-lib-1",
    );
    assert_eq!(status, 401);
    assert!(String::from_utf8_lossy(&body).contains("replay_detected"));

    // 5. Timestamp skew > 300s is rejected with 401 invalid_timestamp
    let (status, _, body) = send_signed_http(
        port,
        "GET",
        "/v2/library",
        "",
        &group_id,
        &group_secret,
        "ios-alice",
        now.saturating_sub(350),
        "nonce-skew-1",
    );
    assert_eq!(status, 401);
    assert!(String::from_utf8_lossy(&body).contains("invalid_timestamp"));

    // 6. Signed media Range & captions download via /v2/videos/:id/...
    let (status, _, body) = send_signed_http(
        port,
        "GET",
        "/v2/videos/vid12345678/captions",
        "",
        &group_id,
        &group_secret,
        "ios-alice",
        now,
        "nonce-cap-1",
    );
    assert_eq!(status, 200);
    assert!(String::from_utf8_lossy(&body).contains("vid12345678"));

    // 7. Transitive trust: unseen device "ipad-bob" signing with groupSecret is auto-admitted!
    let sync_body = json!({
        "deviceName": "Bob iPad",
        "role": "mobile",
        "syncedCount": 1,
        "totalCount": 1,
        "background": false
    })
    .to_string();
    let (status, _, body) = send_signed_http(
        port,
        "POST",
        "/v2/group/sync",
        &sync_body,
        &group_id,
        &group_secret,
        "ipad-bob",
        now,
        "nonce-bob-1",
    );
    assert_eq!(status, 200);
    let sync_resp: serde_json::Value = serde_json::from_slice(&body).unwrap();
    let members = sync_resp["members"].as_array().unwrap();
    assert!(members
        .iter()
        .any(|m| m["id"] == "ipad-bob" && m["name"] == "Bob iPad"));

    // 8. Revocation: Alice revokes Bob via /v2/group/revoke; Bob immediately gets 401 revoked
    let revoke_body = json!({ "targetDeviceId": "ipad-bob" }).to_string();
    let (status, _, _) = send_signed_http(
        port,
        "POST",
        "/v2/group/revoke",
        &revoke_body,
        &group_id,
        &group_secret,
        "ios-alice",
        now,
        "nonce-rev-1",
    );
    assert_eq!(status, 200);

    let (status, _, body) = send_signed_http(
        port,
        "GET",
        "/v2/library",
        "",
        &group_id,
        &group_secret,
        "ipad-bob",
        now,
        "nonce-bob-after-revoke",
    );
    assert_eq!(status, 401);
    assert!(String::from_utf8_lossy(&body).contains("revoked"));

    // 9. Revocation gossip via /v2/group/sync propagates incoming & local tombstones
    let gossip_body = json!({
        "revocations": [
            RevokedDevice {
                device_id: "ios-stolen".to_string(),
                revoked_at: now,
                revoked_by: "ios-alice".to_string(),
                version: 1,
            }
        ]
    })
    .to_string();
    let (status, _, body) = send_signed_http(
        port,
        "POST",
        "/v2/group/sync",
        &gossip_body,
        &group_id,
        &group_secret,
        "ios-alice",
        now,
        "nonce-gossip-1",
    );
    assert_eq!(status, 200);
    let gossip_resp: serde_json::Value = serde_json::from_slice(&body).unwrap();
    let revs = gossip_resp["revocations"].as_array().unwrap();
    assert!(revs.iter().any(|r| r["deviceId"] == "ipad-bob"));
    assert!(revs.iter().any(|r| r["deviceId"] == "ios-stolen"));

    // 10. reset_group_key invalidates old groupSecret signatures
    {
        let mut guard = st.lock().unwrap();
        guard.reset_group_key().unwrap();
        assert_eq!(guard.group_key_version, 2);
        assert!(guard.devices.is_empty());
        assert!(guard.revocations.is_empty());
    }
    let (status, _, body) = send_signed_http(
        port,
        "GET",
        "/v2/library",
        "",
        &group_id,
        &group_secret,
        "ios-alice",
        now,
        "nonce-after-reset",
    );
    assert_eq!(status, 401);
    assert!(String::from_utf8_lossy(&body).contains("invalid_signature"));

    stop.store(true, Ordering::Relaxed);
    let _ = handle.join();
    let _ = fs::remove_dir_all(&tmp);
}

#[test]
fn delete_video_removes_library_files_and_protects_outside_paths_and_unsafe_ids() {
    let tmp = unique_tmp_dir("group-delete");
    let lib_dir = tmp.join("library");
    let vid_dir = lib_dir.join("del12345678");
    fs::create_dir_all(&vid_dir).unwrap();

    // Outside file must NEVER be deleted even if referenced in metadata!
    let outside_media = tmp.join("keep-outside.mp4");
    fs::write(&outside_media, b"keep-me-safe").unwrap();
    let inside_cap = vid_dir.join("captions.json");
    fs::write(&inside_cap, r#"{"cues":[]}"#).unwrap();
    let meta_path = lib_dir.join("del12345678.json");
    fs::write(
        &meta_path,
        serde_json::to_string(&json!({
            "videoId": "del12345678",
            "title": "Deletable",
            "state": "ready",
            "videoPath": outside_media.to_string_lossy(),
            "captionsPath": inside_cap.to_string_lossy(),
            "updatedAt": 1700000000000u64
        }))
        .unwrap(),
    )
    .unwrap();

    let state_path = tmp.join("mirror-state.json");
    let cat = Arc::new(MediaCatalog::new(lib_dir.clone()));
    let st = Arc::new(Mutex::new(
        MirrorState::load_or_init(
            state_path,
            Some("Delete Test Mac".to_string()),
            "127.0.0.1".to_string(),
            0,
        )
        .unwrap(),
    ));
    let (group_id, group_secret) = {
        let g = st.lock().unwrap();
        (g.group_id.clone(), g.group_secret.clone())
    };
    let (port, stop, handle) = spawn_test_server(Arc::clone(&st), Arc::clone(&cat));
    let now = state::now_secs();

    // Unsafe video ID rejected with 400
    let (status, _, _) = send_signed_http(
        port,
        "DELETE",
        "/v2/videos/../outside",
        "",
        &group_id,
        &group_secret,
        "ios-del",
        now,
        "nonce-del-bad",
    );
    assert_eq!(status, 400);

    // Valid video ID deleted with 200; library metadata & subdir removed; outside media preserved
    let (status, _, body) = send_signed_http(
        port,
        "DELETE",
        "/v2/videos/del12345678",
        "",
        &group_id,
        &group_secret,
        "ios-del",
        now,
        "nonce-del-ok",
    );
    assert_eq!(status, 200);
    assert!(String::from_utf8_lossy(&body).contains("\"deleted\":true"));
    assert!(!meta_path.exists());
    assert!(!vid_dir.exists());
    assert!(outside_media.exists());

    // Deleting again returns 404
    let (status, _, _) = send_signed_http(
        port,
        "DELETE",
        "/v2/videos/del12345678",
        "",
        &group_id,
        &group_secret,
        "ios-del",
        now,
        "nonce-del-again",
    );
    assert_eq!(status, 404);

    stop.store(true, Ordering::Relaxed);
    let _ = handle.join();
    let _ = fs::remove_dir_all(&tmp);
}

#[test]
fn multi_endpoint_builder_and_manual_endpoint_persistence() {
    let eps = build_server_endpoints(
        "192.168.10.5",
        32783,
        Some("100.64.12.34"),
        Some("https://ear.home.arpa:8443"),
    );
    assert_eq!(eps.len(), 3);
    assert_eq!(eps[0].kind, EndpointKind::Lan);
    assert_eq!(eps[1].kind, EndpointKind::Tailscale);
    assert_eq!(eps[1].host, "100.64.12.34");
    assert_eq!(eps[2].kind, EndpointKind::Manual);
    assert_eq!(eps[2].scheme, "https");
    assert_eq!(eps[2].host, "ear.home.arpa");
    assert_eq!(eps[2].port, 8443);

    let tmp = unique_tmp_dir("group-manual-ep");
    let state_path = tmp.join("mirror-state.json");
    {
        let mut st = MirrorState::load_or_init(
            state_path.clone(),
            Some("Endpoint Mac".to_string()),
            "192.168.10.5".to_string(),
            32783,
        )
        .unwrap();
        assert_eq!(st.role, DeviceRole::Hub);
        st.set_manual_endpoint(Some("https://ear.home.arpa:8443".to_string()));
        assert!(st
            .endpoints
            .iter()
            .any(|e| e.kind == EndpointKind::Manual && e.host == "ear.home.arpa"));
    }

    // Reload from disk preserves manualEndpoint and groupId/groupSecret
    let reloaded = MirrorState::load_or_init(
        state_path,
        Some("Endpoint Mac".to_string()),
        "192.168.10.5".to_string(),
        32783,
    )
    .unwrap();
    assert_eq!(
        reloaded.manual_endpoint.as_deref(),
        Some("https://ear.home.arpa:8443")
    );
    assert!(reloaded
        .endpoints
        .iter()
        .any(|e| e.kind == EndpointKind::Manual && e.port == 8443));

    let _ = fs::remove_dir_all(&tmp);
}
