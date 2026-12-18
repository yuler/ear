use super::*;
use std::fs;
use std::io::{Read, Write};
use std::net::TcpStream;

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

#[test]
fn parse_byte_range_handles_standard_ranges() {
    assert_eq!(http::parse_byte_range("bytes=0-9", 100), Some((0, 9)));
    assert_eq!(http::parse_byte_range("bytes=50-", 100), Some((50, 99)));
    assert_eq!(http::parse_byte_range("bytes=0-500", 100), Some((0, 99)));
    assert_eq!(http::parse_byte_range("bytes=-10", 100), Some((90, 99)));
    assert_eq!(http::parse_byte_range("bytes=100-120", 100), None);
}

#[test]
fn end_to_end_pair_catalog_range_and_revoke() {
    let tmp = std::env::temp_dir().join(format!(
        "ear-serve-test-{}-{}",
        std::process::id(),
        state::now_secs()
    ));
    let lib_dir = tmp.join("library");
    let vid_dir = lib_dir.join("abc12345678");
    fs::create_dir_all(&vid_dir).unwrap();

    let media_path = tmp.join("abc12345678.mp4");
    fs::write(&media_path, b"0123456789abcdefghij").unwrap();
    let cap_path = vid_dir.join("captions.json");
    fs::write(&cap_path, r#"{"videoId":"abc12345678","cues":[]}"#).unwrap();
    let poster_path = vid_dir.join("poster.jpg");
    fs::write(&poster_path, b"\xFF\xD8\xFF\xE0mock-jpeg").unwrap();
    fs::write(
        lib_dir.join("abc12345678.json"),
        serde_json::to_string(&json!({
            "videoId": "abc12345678",
            "title": "Test Lesson",
            "url": "https://www.youtube.com/watch?v=abc12345678",
            "site": "YouTube",
            "state": "ready",
            "videoPath": media_path.to_string_lossy(),
            "captionsPath": cap_path.to_string_lossy(),
            "posterPath": poster_path.to_string_lossy(),
            "durationMs": 60000,
            "videoWidth": 1920,
            "videoHeight": 1080,
            "quality": "1080p",
            "subtitleLabel": "English · 人工",
            "subtitleIsAuto": false,
            "createdAt": 1700000000000u64,
            "updatedAt": 1700000005000u64
        }))
        .unwrap(),
    )
    .unwrap();

    let listener = std::net::TcpListener::bind(("127.0.0.1", 0)).unwrap();
    let port = listener.local_addr().unwrap().port();
    let state_path = tmp.join("mirror-state.json");
    let cat = Arc::new(MediaCatalog::new(lib_dir));
    let st = Arc::new(Mutex::new(
        MirrorState::load_or_init(
            state_path.clone(),
            Some("Home MacBook Pro".to_string()),
            "127.0.0.1".to_string(),
            port,
        )
        .unwrap(),
    ));

    let initial_code = st.lock().unwrap().code.clone();
    let st_srv = Arc::clone(&st);
    let cat_srv = Arc::clone(&cat);
    let stop = Arc::new(AtomicBool::new(false));
    let stop_srv = Arc::clone(&stop);
    listener.set_nonblocking(true).unwrap();

    let handle = thread::spawn(move || {
        let noop = |_s: ServerSnapshot| {};
        while !stop_srv.load(Ordering::Relaxed) {
            if let Ok((stream, _)) = listener.accept() {
                let _ = stream.set_nonblocking(false);
                http::handle_connection(stream, Arc::clone(&st_srv), Arc::clone(&cat_srv), &noop);
            } else {
                thread::sleep(Duration::from_millis(5));
            }
        }
    });

    // 1. Health check (must not expose wildcard CORS headers)
    let (status, head, body) = send_http(port, "GET /v1/health HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n");
    assert_eq!(status, 200);
    assert!(!head.to_ascii_lowercase().contains("access-control-allow-origin"));
    let health: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert_eq!(health["ok"], true);
    assert_eq!(health["serverName"], "Home MacBook Pro");

    // 1b. Browser cross-origin requests are rejected with 403
    let (status, _, body) = send_http(
        port,
        "GET /v1/health HTTP/1.1\r\nHost: 127.0.0.1\r\nOrigin: https://evil.example\r\n\r\n",
    );
    assert_eq!(status, 403);
    assert!(String::from_utf8_lossy(&body).contains("origin_not_allowed"));

    // 1c. Oversized header without newline returns 431 instead of allocating unbounded memory
    let huge_line = format!("GET /{} HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n", "a".repeat(40 * 1024));
    let (status, _, body) = send_http(port, &huge_line);
    assert_eq!(status, 431);
    assert!(String::from_utf8_lossy(&body).contains("header_too_large"));

    // 2. Wrong code rejected
    let bad_body = r#"{"code":"0000","deviceName":"Test iPhone"}"#;
    let (status, _, _) = send_http(
        port,
        &format!(
            "POST /v1/pair HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: {}\r\n\r\n{}",
            bad_body.len(),
            bad_body
        ),
    );
    assert_eq!(status, 401);

    // 3. Valid code pairs, rotates code, and persists hashed token with 0600 permissions
    let pair_body = format!(r#"{{"code":"{initial_code}","deviceName":"Test iPhone"}}"#);
    let (status, _, body) = send_http(
        port,
        &format!(
            "POST /v1/pair HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: {}\r\n\r\n{}",
            pair_body.len(),
            pair_body
        ),
    );
    assert_eq!(status, 200);
    let paired: serde_json::Value = serde_json::from_slice(&body).unwrap();
    let token = paired["token"].as_str().unwrap().to_string();
    let device_id = paired["deviceId"].as_str().unwrap().to_string();
    assert_ne!(st.lock().unwrap().code, initial_code);

    // Persisted mirror-state.json must not contain the plaintext bearer token.
    let state_raw = fs::read_to_string(&state_path).unwrap();
    assert!(!state_raw.contains(&token));
    assert!(state_raw.contains("tokenSha256"));
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let mode = fs::metadata(&state_path).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode, 0o600);
    }

    // 4. Missing Authorization header returns 401 unpaired
    let (status, _, body) = send_http(port, "GET /v1/library HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n");
    assert_eq!(status, 401);
    assert!(String::from_utf8_lossy(&body).contains("unpaired"));

    // 5. Library listing with bearer token includes contentSha256
    let (status, _, body) = send_http(
        port,
        &format!(
            "GET /v1/library HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer {token}\r\n\r\n"
        ),
    );
    assert_eq!(status, 200);
    let lib: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert_eq!(lib["items"].as_array().unwrap().len(), 1);
    assert_eq!(lib["items"][0]["videoId"], "abc12345678");
    assert_eq!(lib["items"][0]["sizeBytes"], 20);
    assert_eq!(lib["items"][0]["url"], "https://www.youtube.com/watch?v=abc12345678");
    assert_eq!(lib["items"][0]["site"], "YouTube");
    assert_eq!(lib["items"][0]["videoWidth"], 1920);
    assert_eq!(lib["items"][0]["videoHeight"], 1080);
    assert_eq!(lib["items"][0]["quality"], "1080p");
    assert_eq!(lib["items"][0]["subtitleLabel"], "English · 人工");
    assert_eq!(lib["items"][0]["subtitleIsAuto"], false);
    assert_eq!(lib["items"][0]["hasPoster"], true);
    assert_eq!(lib["items"][0]["createdAt"], 1700000000000u64);
    assert_eq!(lib["items"][0]["updatedAt"], 1700000005000u64);
    let sha = lib["items"][0]["contentSha256"].as_str().unwrap().to_string();
    assert_eq!(sha.len(), 64);

    // 6. Partial Range media download with matching If-Match (bytes=10-14 -> "abcde")
    let (status, head, body) = send_http(
        port,
        &format!(
            "GET /v1/videos/abc12345678/media HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer {token}\r\nRange: bytes=10-14\r\nIf-Match: \"sha256:{sha}\"\r\n\r\n"
        ),
    );
    assert_eq!(status, 206);
    assert!(head.contains("Content-Range: bytes 10-14/20"));
    assert!(head.contains(&format!("ETag: \"sha256:{sha}\"")));
    assert_eq!(body, b"abcde");

    // 7. Conditional Range with stale If-Match returns 412 Precondition Failed
    let (status, _, body) = send_http(
        port,
        &format!(
            "GET /v1/videos/abc12345678/media HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer {token}\r\nRange: bytes=0-4\r\nIf-Match: \"sha256:0000\"\r\n\r\n"
        ),
    );
    assert_eq!(status, 412);
    assert!(String::from_utf8_lossy(&body).contains("representation_changed"));

    // 8. Captions download
    let (status, _, body) = send_http(
        port,
        &format!(
            "GET /v1/videos/abc12345678/captions HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer {token}\r\n\r\n"
        ),
    );
    assert_eq!(status, 200);
    assert!(String::from_utf8_lossy(&body).contains("abc12345678"));

    // 8b. Poster download
    let (status, head, body) = send_http(
        port,
        &format!(
            "GET /v1/videos/abc12345678/poster HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer {token}\r\n\r\n"
        ),
    );
    assert_eq!(status, 200);
    assert!(head.contains("Content-Type: image/jpeg"));
    assert_eq!(body, b"\xFF\xD8\xFF\xE0mock-jpeg");

    // 9. Revoking device returns 401 unpaired
    assert!(st.lock().unwrap().remove_device(&device_id));
    let (status, _, body) = send_http(
        port,
        &format!(
            "GET /v1/library HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer {token}\r\n\r\n"
        ),
    );
    assert_eq!(status, 401);
    assert!(String::from_utf8_lossy(&body).contains("unpaired"));

    stop.store(true, Ordering::Relaxed);
    let _ = handle.join();
    let _ = fs::remove_dir_all(&tmp);
}

#[test]
fn catalog_scan_parses_desktop_metadata_fields() {
    let tmp = std::env::temp_dir().join(format!(
        "ear-catalog-meta-{}-{}",
        std::process::id(),
        state::now_secs()
    ));
    let lib_dir = tmp.join("library");
    let vid_dir = lib_dir.join("meta1234567");
    fs::create_dir_all(&vid_dir).unwrap();

    let media_path = tmp.join("meta1234567.mp4");
    fs::write(&media_path, b"video-bytes-here").unwrap();
    fs::write(
        lib_dir.join("meta1234567.json"),
        serde_json::to_string(&json!({
            "videoId": "meta1234567",
            "title": "Desktop Meta Video",
            "url": "https://www.youtube.com/watch?v=meta1234567",
            "site": "YouTube",
            "state": "ready",
            "videoPath": media_path.to_string_lossy(),
            "durationMs": 45000,
            "videoWidth": 720,
            "videoHeight": 1280,
            "quality": "720p",
            "subtitleLabel": "English · CC 机翻",
            "subtitleIsAuto": true,
            "createdAt": 1700000100000u64,
            "updatedAt": 1700000200000u64
        }))
        .unwrap(),
    )
    .unwrap();

    let cat = MediaCatalog::new(lib_dir);
    let items = cat.scan();
    assert_eq!(items.len(), 1);
    let item = &items[0];
    assert_eq!(item.video_id, "meta1234567");
    assert_eq!(item.url.as_deref(), Some("https://www.youtube.com/watch?v=meta1234567"));
    assert_eq!(item.site.as_deref(), Some("YouTube"));
    assert_eq!(item.video_width, Some(720));
    assert_eq!(item.video_height, Some(1280));
    assert_eq!(item.quality.as_deref(), Some("720p"));
    assert_eq!(item.subtitle_label.as_deref(), Some("English · CC 机翻"));
    assert_eq!(item.subtitle_is_auto, Some(true));
    assert_eq!(item.created_at, Some(1700000100000));
    assert_eq!(item.updated_at, 1700000200000);

    let serialized = serde_json::to_value(item).unwrap();
    assert_eq!(serialized["url"], "https://www.youtube.com/watch?v=meta1234567");
    assert_eq!(serialized["site"], "YouTube");
    assert_eq!(serialized["videoWidth"], 720);
    assert_eq!(serialized["videoHeight"], 1280);
    assert_eq!(serialized["subtitleLabel"], "English · CC 机翻");
    assert_eq!(serialized["subtitleIsAuto"], true);
    assert_eq!(serialized["createdAt"], 1700000100000u64);

    let _ = fs::remove_dir_all(&tmp);
}

#[test]
fn pairing_lockout_stays_locked_until_manual_recovery_and_migrates_legacy_tokens() {
    let tmp = std::env::temp_dir().join(format!(
        "ear-serve-lockout-{}-{}",
        std::process::id(),
        state::now_secs()
    ));
    fs::create_dir_all(&tmp).unwrap();
    let state_path = tmp.join("mirror-state.json");

    // Seed legacy plaintext token state to verify one-time migration to tokenSha256.
    let legacy_token = "legacy-secret-token-value-1234567890";
    fs::write(
        &state_path,
        serde_json::to_string(&json!({
            "serverId": "srv-legacy",
            "serverName": "Lockout Test Mac",
            "devices": [{
                "id": "paired-device",
                "name": "Old iPhone",
                "token": legacy_token,
                "pairedAt": 1,
                "lastSeenAt": 1,
                "syncedCount": 0,
                "totalCount": 0,
                "background": false
            }]
        }))
        .unwrap(),
    )
    .unwrap();

    let mut st = MirrorState::load_or_init(
        state_path.clone(),
        Some("Lockout Test Mac".to_string()),
        "127.0.0.1".to_string(),
        7890,
    )
    .unwrap();

    // Legacy token still authenticates via its migrated SHA-256 digest, and plaintext is gone from disk.
    assert_eq!(st.verify_token(legacy_token).as_deref(), Some("paired-device"));
    let persisted = fs::read_to_string(&state_path).unwrap();
    assert!(!persisted.contains(legacy_token));
    assert!(persisted.contains("tokenSha256"));
    st.devices.clear();

    let t0 = 1_700_000_000u64;
    st.reopen_pairing_at(t0).unwrap();
    let valid_code = st.code.clone();
    let wrong_code = if valid_code == "0000" { "9999" } else { "0000" };

    // Exhaust the aggregate attempt budget with wrong codes.
    for attempt in 1..state::PAIR_MAX_FAILED_ATTEMPTS {
        let err = st
            .pair_device_at(t0 + attempt as u64, wrong_code, "Attacker", None, 0)
            .unwrap_err();
        assert_eq!(
            err,
            state::PairError::InvalidCode {
                attempts_remaining: state::PAIR_MAX_FAILED_ATTEMPTS - attempt
            }
        );
        assert!(st.devices.is_empty());
    }

    // The Nth wrong attempt locks pairing indefinitely until explicit desktop reopen.
    let lock_time = t0 + state::PAIR_MAX_FAILED_ATTEMPTS as u64;
    let err = st
        .pair_device_at(lock_time, wrong_code, "Attacker", None, 0)
        .unwrap_err();
    assert_eq!(err, state::PairError::Locked);
    assert!(st.code.is_empty());
    assert!(st.is_pair_locked());

    // Even 10,000 seconds later, ticker and pair attempts must NOT auto-unlock.
    assert!(!st.ensure_fresh_code_at(lock_time + 10_000).unwrap());
    assert!(st.code.is_empty());
    assert_eq!(
        st.pair_device_at(lock_time + 10_000, &valid_code, "Late Client", None, 0)
            .unwrap_err(),
        state::PairError::Locked
    );
    assert!(st.devices.is_empty());

    // Explicit desktop reopen_pairing unlocks with a fresh code.
    st.reopen_pairing_at(lock_time + 10_001).unwrap();
    assert!(!st.is_pair_locked());
    let fresh_code = st.code.clone();
    assert_eq!(fresh_code.len(), 4);

    // One-use pairing succeeds once, then immediately invalidates the code.
    let issued = st
        .pair_device_at(lock_time + 10_002, &fresh_code, "Owner iPhone", None, 0)
        .unwrap();
    assert_eq!(issued.token.len(), 64);
    assert_eq!(st.devices.len(), 1);
    assert_ne!(st.code, fresh_code);
    assert!(st
        .pair_device_at(lock_time + 10_003, &fresh_code, "Replay", None, 0)
        .is_err());

    let _ = fs::remove_dir_all(&tmp);
}

#[test]
fn control_stdin_implies_json_event_output() {
    assert!(!should_emit_json_events(false, false));
    assert!(should_emit_json_events(true, false));
    assert!(should_emit_json_events(false, true));
    assert!(should_emit_json_events(true, true));
}

#[test]
fn serves_secondary_captions_and_exposes_catalog_metadata() {
    let tmp = std::env::temp_dir().join(format!(
        "ear-serve-bilingual-{}-{}",
        std::process::id(),
        state::now_secs()
    ));
    let lib_dir = tmp.join("library");
    let vid_dir = lib_dir.join("bi123456789");
    fs::create_dir_all(&vid_dir).unwrap();
    let media_path = tmp.join("bi123456789.mp4");
    fs::write(&media_path, b"mp4-content").unwrap();
    let cap_path = vid_dir.join("captions.json");
    fs::write(&cap_path, r#"{"cues":[{"startMs":0,"endMs":1000,"text":"Hello"}]}"#).unwrap();
    let sec_cap_path = vid_dir.join("captions.secondary.json");
    let sec_body = r#"{"cues":[{"startMs":0,"endMs":1000,"text":"你好"}]}"#;
    fs::write(&sec_cap_path, sec_body).unwrap();

    fs::write(
        lib_dir.join("bi123456789.json"),
        serde_json::to_string_pretty(&json!({
            "videoId": "bi123456789",
            "title": "Bilingual Demo",
            "state": "ready",
            "videoPath": media_path.to_string_lossy(),
            "captionsPath": cap_path.to_string_lossy(),
            "secondaryCaptionsPath": sec_cap_path.to_string_lossy(),
            "subtitleLabel": "English · 人工",
            "subtitleIsAuto": false,
            "secondarySubtitleLabel": "简体中文 · 人工",
            "secondarySubtitleIsAuto": false,
            "updatedAt": 1700000200000u64
        }))
        .unwrap(),
    )
    .unwrap();

    let catalog = Arc::new(MediaCatalog::new(lib_dir.clone()));
    let items = catalog.scan();
    assert_eq!(items.len(), 1);
    assert!(items[0].has_captions);
    assert!(items[0].has_secondary_captions);
    assert_eq!(items[0].secondary_subtitle_label.as_deref(), Some("简体中文 · 人工"));
    assert_eq!(items[0].secondary_subtitle_is_auto, Some(false));

    let state_path = tmp.join("mirror-state.json");
    let st = MirrorState::load_or_init(
        state_path,
        Some("Bilingual Mac".to_string()),
        "127.0.0.1".to_string(),
        0,
    )
    .unwrap();
    let code = st.code.clone();
    let state = Arc::new(Mutex::new(st));
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let port = listener.local_addr().unwrap().port();

    let server_state = Arc::clone(&state);
    let server_catalog = Arc::clone(&catalog);
    thread::spawn(move || {
        for incoming in listener.incoming().take(3) {
            if let Ok(stream) = incoming {
                http::handle_connection(
                    stream,
                    Arc::clone(&server_state),
                    Arc::clone(&server_catalog),
                    &|_| {},
                );
            }
        }
    });

    // 1. Pair
    let pair_body = format!(r#"{{"code":"{code}","deviceName":"Test iPhone"}}"#);
    let (pair_status, _, pair_bytes) = send_http(
        port,
        &format!(
            "POST /v1/pair HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\nContent-Length: {}\r\n\r\n{}",
            pair_body.len(),
            pair_body
        ),
    );
    assert_eq!(pair_status, 200);
    let pair_json: serde_json::Value = serde_json::from_slice(&pair_bytes).unwrap();
    let token = pair_json["token"].as_str().unwrap();

    // 2. Fetch secondary captions
    let (sec_status, _, sec_bytes) = send_http(
        port,
        &format!(
            "GET /v1/videos/bi123456789/secondary-captions HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer {token}\r\n\r\n"
        ),
    );
    assert_eq!(sec_status, 200);
    assert_eq!(String::from_utf8(sec_bytes).unwrap(), sec_body);

    // 3. Missing secondary captions returns 404
    let (miss_status, _, _) = send_http(
        port,
        &format!(
            "GET /v1/videos/unknown1234/secondary-captions HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer {token}\r\n\r\n"
        ),
    );
    assert_eq!(miss_status, 404);

    let _ = fs::remove_dir_all(&tmp);
}

#[test]
fn serve_device_inventory_and_staged_caption_updates_roundtrip() {
    let tmp = std::env::temp_dir().join(format!(
        "ear-serve-inventory-test-{}",
        std::process::id()
    ));
    let lib_dir = tmp.join("library");
    let staged_dir = tmp.join("mirror-captions").join("iosOnly1234");
    let _ = fs::remove_dir_all(&tmp);
    fs::create_dir_all(&lib_dir).unwrap();
    fs::create_dir_all(&staged_dir).unwrap();

    let cap_body = r#"{"videoId":"iosOnly1234","cues":[{"start":0,"end":1,"text":"Hello"}]}"#;
    let sec_body = r#"{"videoId":"iosOnly1234","cues":[{"start":0,"end":1,"text":"你好"}]}"#;
    fs::write(staged_dir.join("captions.json"), cap_body).unwrap();
    fs::write(staged_dir.join("captions.secondary.json"), sec_body).unwrap();
    fs::write(
        staged_dir.join("meta.json"),
        serde_json::json!({
            "videoId": "iosOnly1234",
            "subtitleLabel": "English",
            "subtitleIsAuto": false,
            "secondarySubtitleLabel": "简体中文 · CC",
            "secondarySubtitleIsAuto": true,
            "updatedAt": 1700000000000u64,
        })
        .to_string(),
    )
    .unwrap();

    let state_path = tmp.join("mirror-state.json");
    let catalog = Arc::new(MediaCatalog::new(lib_dir));
    let st = MirrorState::load_or_init(
        state_path.clone(),
        Some("Inventory Mac".to_string()),
        "127.0.0.1".to_string(),
        0,
    )
    .unwrap();
    let code = st.code.clone();
    let state = Arc::new(Mutex::new(st));
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let port = listener.local_addr().unwrap().port();

    let server_state = Arc::clone(&state);
    let server_catalog = Arc::clone(&catalog);
    thread::spawn(move || {
        for incoming in listener.incoming().take(5) {
            if let Ok(stream) = incoming {
                http::handle_connection(
                    stream,
                    Arc::clone(&server_state),
                    Arc::clone(&server_catalog),
                    &|_| {},
                );
            }
        }
    });

    // 1. Pair
    let pair_body = format!(r#"{{"code":"{code}","deviceName":"Test iPhone"}}"#);
    let (pair_status, _, pair_bytes) = send_http(
        port,
        &format!(
            "POST /v1/pair HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\nContent-Length: {}\r\n\r\n{}",
            pair_body.len(),
            pair_body
        ),
    );
    assert_eq!(pair_status, 200);
    let pair_json: serde_json::Value = serde_json::from_slice(&pair_bytes).unwrap();
    let token = pair_json["token"].as_str().unwrap();

    // 2. Report device inventory via /v1/device/status
    let status_body = serde_json::json!({
        "syncedCount": 1,
        "totalCount": 1,
        "background": false,
        "items": [
            {
                "videoId": "iosOnly1234",
                "title": "Old iOS Video",
                "thumbnailUrl": "https://i.ytimg.com/vi/iosOnly1234/hqdefault.jpg",
                "url": "https://www.youtube.com/watch?v=iosOnly1234",
                "hasCaptions": false,
                "hasSecondaryCaptions": false,
                "updatedAt": 1690000000000u64
            },
            {
                "videoId": "../escape",
                "title": "Bad",
                "hasCaptions": false
            }
        ]
    })
    .to_string();
    let (st_code, _, _) = send_http(
        port,
        &format!(
            "POST /v1/device/status HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer {token}\r\nContent-Type: application/json\r\nContent-Length: {}\r\n\r\n{}",
            status_body.len(),
            status_body
        ),
    );
    assert_eq!(st_code, 200);

    let snap = state.lock().unwrap().snapshot(0);
    assert_eq!(snap.devices.len(), 1);
    assert_eq!(snap.devices[0].inventory.len(), 1);
    assert_eq!(snap.devices[0].inventory[0].video_id, "iosOnly1234");
    assert!(snap.devices[0].inventory_updated_at.is_some());

    // 3. GET /v1/library includes captionUpdates for staged iOS-only video
    let (lib_status, _, lib_bytes) = send_http(
        port,
        &format!(
            "GET /v1/library HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer {token}\r\n\r\n"
        ),
    );
    assert_eq!(lib_status, 200);
    let lib_json: serde_json::Value = serde_json::from_slice(&lib_bytes).unwrap();
    let updates = lib_json["captionUpdates"].as_array().unwrap();
    assert_eq!(updates.len(), 1);
    assert_eq!(updates[0]["videoId"], "iosOnly1234");
    assert_eq!(updates[0]["hasCaptions"], true);
    assert_eq!(updates[0]["hasSecondaryCaptions"], true);
    assert_eq!(updates[0]["captionsSha256"].as_str().unwrap().len(), 64);
    assert_eq!(
        updates[0]["secondaryCaptionsSha256"].as_str().unwrap().len(),
        64
    );

    // 4 & 5. Fetch staged primary & secondary captions
    let (cap_status, _, cap_bytes) = send_http(
        port,
        &format!(
            "GET /v1/videos/iosOnly1234/captions HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer {token}\r\n\r\n"
        ),
    );
    assert_eq!(cap_status, 200);
    assert_eq!(String::from_utf8(cap_bytes).unwrap(), cap_body);

    let (sec_status, _, sec_bytes) = send_http(
        port,
        &format!(
            "GET /v1/videos/iosOnly1234/secondary-captions HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer {token}\r\n\r\n"
        ),
    );
    assert_eq!(sec_status, 200);
    assert_eq!(String::from_utf8(sec_bytes).unwrap(), sec_body);

    let _ = fs::remove_dir_all(&tmp);
}
