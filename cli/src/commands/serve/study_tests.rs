use super::*;
use crate::commands::serve::auth::{
    sign_request, HEADER_DEVICE_ID, HEADER_GROUP_ID, HEADER_NONCE, HEADER_SIGNATURE,
    HEADER_TIMESTAMP,
};
use crate::commands::serve::group::{DeviceRole, NOW_PLAYING_TTL_SECS};
use crate::commands::serve::study::{
    merge_study_state, BoolPresenceRecord, CompletedRecord, NoteRecord, StudyProgressRecord,
    SyncedStudyState,
};
use std::collections::BTreeMap;
use std::fs;
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::atomic::AtomicU64;

static STUDY_TEST_COUNTER: AtomicU64 = AtomicU64::new(0);

fn unique_study_tmp_dir(prefix: &str) -> PathBuf {
    let seq = STUDY_TEST_COUNTER.fetch_add(1, Ordering::Relaxed);
    let dir = std::env::temp_dir().join(format!(
        "ear-{prefix}-{}-{}-{seq}",
        std::process::id(),
        state::now_secs()
    ));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    dir
}

fn empty_study(video_id: &str, updated_at: u64) -> SyncedStudyState {
    SyncedStudyState {
        video_id: video_id.to_string(),
        progress: None,
        completed: None,
        bookmarks: BTreeMap::new(),
        starred_words: BTreeMap::new(),
        notes: BTreeMap::new(),
        updated_at,
    }
}

fn bp(present: bool, updated_at: u64) -> BoolPresenceRecord {
    BoolPresenceRecord {
        present,
        updated_at,
    }
}

fn note(text: &str, deleted: bool, updated_at: u64) -> NoteRecord {
    NoteRecord {
        text: text.to_string(),
        deleted,
        updated_at,
    }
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

fn spawn_study_test_server(
    st: Arc<Mutex<MirrorState>>,
    cat: Arc<MediaCatalog>,
    study_store: Arc<StudyStore>,
    snapshots: Arc<Mutex<Vec<ServerSnapshot>>>,
) -> (u16, Arc<AtomicBool>, thread::JoinHandle<()>) {
    let listener = TcpListener::bind(("127.0.0.1", 0)).unwrap();
    let port = listener.local_addr().unwrap().port();
    listener.set_nonblocking(true).unwrap();
    let stop = Arc::new(AtomicBool::new(false));
    let stop_srv = Arc::clone(&stop);
    let handle = thread::spawn(move || {
        let on_change = move |snap: ServerSnapshot| {
            snapshots.lock().unwrap().push(snap);
        };
        while !stop_srv.load(Ordering::Relaxed) {
            if let Ok((stream, _)) = listener.accept() {
                let _ = stream.set_nonblocking(false);
                http::handle_connection_with_study(
                    stream,
                    Arc::clone(&st),
                    Arc::clone(&cat),
                    Arc::clone(&study_store),
                    &on_change,
                );
            } else {
                thread::sleep(Duration::from_millis(5));
            }
        }
    });
    (port, stop, handle)
}

#[test]
fn crdt_merge_combines_bookmarks_words_notes_tombstones_and_progress_lww() {
    let mut local = empty_study("abc12345678", 200);
    local.progress = Some(StudyProgressRecord {
        position_sec: 120.5,
        duration_sec: Some(600.0),
        sentence_index: Some(12),
        total_sentences: Some(120),
        updated_at: 200,
        device_id: "dev-a".to_string(),
        device_name: "MacBook".to_string(),
    });
    local.completed = Some(CompletedRecord {
        value: false,
        updated_at: 180,
    });
    local.bookmarks.insert("12".to_string(), bp(true, 100));
    local.bookmarks.insert("20".to_string(), bp(false, 150));
    local.bookmarks.insert("30".to_string(), bp(true, 120));
    local
        .starred_words
        .insert("resilient".to_string(), bp(true, 110));
    local
        .starred_words
        .insert("tie-word".to_string(), bp(false, 130));
    local
        .notes
        .insert("12".to_string(), note("great phrasing", false, 100));
    local.notes.insert("25".to_string(), note("", true, 200));

    let mut incoming = empty_study("abc12345678", 210);
    // Equal-timestamp tie-break: lexicographically larger device_id ("dev-b" > "dev-a") wins.
    incoming.progress = Some(StudyProgressRecord {
        position_sec: 222.5,
        duration_sec: Some(600.0),
        sentence_index: Some(42),
        total_sentences: Some(120),
        updated_at: 200,
        device_id: "dev-b".to_string(),
        device_name: "Yule's iPhone".to_string(),
    });
    // Equal-timestamp tie-break: value == true wins.
    incoming.completed = Some(CompletedRecord {
        value: true,
        updated_at: 180,
    });
    incoming.bookmarks.insert("15".to_string(), bp(true, 105));
    // Equal-timestamp tie-break: present == true wins; newer tombstone wins on "30".
    incoming.bookmarks.insert("20".to_string(), bp(true, 150));
    incoming.bookmarks.insert("30".to_string(), bp(false, 190));
    incoming
        .starred_words
        .insert("eloquent".to_string(), bp(true, 115));
    incoming
        .starred_words
        .insert("tie-word".to_string(), bp(true, 130));
    // Newer tombstone deletes "12"; equal-timestamp tie-break keeps !deleted on "25".
    incoming
        .notes
        .insert("12".to_string(), note("", true, 250));
    incoming
        .notes
        .insert("25".to_string(), note("survives tie", false, 200));

    let merged_ab = merge_study_state(&local, &incoming);
    let merged_ba = merge_study_state(&incoming, &local);
    assert_eq!(merged_ab, merged_ba);
    assert_eq!(merge_study_state(&merged_ab, &merged_ab), merged_ab);

    let prog = merged_ab.progress.as_ref().unwrap();
    assert_eq!(prog.device_id, "dev-b");
    assert_eq!(prog.position_sec, 222.5);
    assert!(merged_ab.completed.as_ref().unwrap().value);

    assert!(merged_ab.bookmarks["12"].present);
    assert!(merged_ab.bookmarks["15"].present);
    assert!(merged_ab.bookmarks["20"].present);
    assert!(!merged_ab.bookmarks["30"].present);

    assert!(merged_ab.starred_words["resilient"].present);
    assert!(merged_ab.starred_words["eloquent"].present);
    assert!(merged_ab.starred_words["tie-word"].present);

    assert!(merged_ab.notes["12"].deleted);
    assert_eq!(merged_ab.notes["12"].updated_at, 250);
    assert!(!merged_ab.notes["25"].deleted);
    assert_eq!(merged_ab.notes["25"].text, "survives tie");
    assert_eq!(merged_ab.updated_at, 250);
}

#[test]
fn study_store_persists_atomically_filters_since_and_rejects_unsafe_video_ids() {
    let tmp = unique_study_tmp_dir("study-store");
    let store = StudyStore::new(tmp.join("study"));

    for bad_id in ["", "../escape", "a/b", "index"] {
        assert!(store.merge_and_save(empty_study(bad_id, 100)).is_err());
        assert!(store.load_one(bad_id).is_none());
    }

    let mut s1 = empty_study("vid_older_01", 1000);
    s1.completed = Some(CompletedRecord {
        value: true,
        updated_at: 1000,
    });
    let mut s2 = empty_study("vid_newer_02", 2000);
    s2.completed = Some(CompletedRecord {
        value: false,
        updated_at: 2000,
    });

    assert_eq!(store.merge_and_save(s1).unwrap().updated_at, 1000);
    assert_eq!(store.merge_and_save(s2).unwrap().updated_at, 2000);

    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let path = store.study_dir().join("vid_older_01.json");
        let mode = fs::metadata(&path).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode, 0o600);
    }

    assert_eq!(store.load_since(None).len(), 2);
    assert_eq!(store.load_since(Some(0)).len(), 2);
    let after_1000 = store.load_since(Some(1000));
    assert_eq!(after_1000.len(), 1);
    assert_eq!(after_1000[0].video_id, "vid_newer_02");
    assert!(store.load_since(Some(2000)).is_empty());

    let _ = fs::remove_dir_all(&tmp);
}

#[test]
fn http_v2_study_sync_and_get_enforce_hmac_and_merge_across_devices() {
    let tmp = unique_study_tmp_dir("study-http");
    let lib_dir = tmp.join("library");
    fs::create_dir_all(&lib_dir).unwrap();
    let cat = Arc::new(MediaCatalog::new(lib_dir));
    let study_store = Arc::new(StudyStore::new(tmp.join("study")));
    let st = Arc::new(Mutex::new(
        MirrorState::load_or_init(
            tmp.join("mirror-state.json"),
            Some("Study Hub Mac".to_string()),
            "127.0.0.1".to_string(),
            0,
        )
        .unwrap(),
    ));
    let (group_id, group_secret) = {
        let g = st.lock().unwrap();
        (g.group_id.clone(), g.group_secret.clone())
    };
    let snapshots = Arc::new(Mutex::new(Vec::new()));
    let (port, stop, handle) = spawn_study_test_server(
        Arc::clone(&st),
        Arc::clone(&cat),
        Arc::clone(&study_store),
        Arc::clone(&snapshots),
    );
    let now = state::now_secs();

    // Unauthenticated requests are rejected with 401.
    let (status, _, _) = send_http(
        port,
        "POST /v2/study/sync HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 2\r\n\r\n{}",
    );
    assert_eq!(status, 401);
    let (status, _, _) = send_http(
        port,
        "GET /v2/study/abc12345678 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n",
    );
    assert_eq!(status, 401);

    // Missing video -> 404; unsafe videoId -> 400.
    let (s404, _, _) = send_signed_http(
        port,
        "GET",
        "/v2/study/abc12345678",
        "",
        &group_id,
        &group_secret,
        "ios-alice",
        now,
        "n-404",
    );
    assert_eq!(s404, 404);
    let (s400, _, _) = send_signed_http(
        port,
        "GET",
        "/v2/study/../etc",
        "",
        &group_id,
        &group_secret,
        "ios-alice",
        now,
        "n-400",
    );
    assert_eq!(s400, 400);

    // Alice pushes initial study state.
    let alice_sync = json!({
        "since": 0,
        "states": [{
            "videoId": "abc12345678",
            "progress": {
                "positionSec": 222.5, "durationSec": 600.0,
                "sentenceIndex": 42, "totalSentences": 120,
                "updatedAt": 1735240000u64, "deviceId": "ios-alice", "deviceName": "Alice iPhone"
            },
            "completed": { "value": false, "updatedAt": 1735240000u64 },
            "bookmarks": { "12": { "present": true, "updatedAt": 1735240000u64 } },
            "starredWords": { "resilient": { "present": true, "updatedAt": 1735240000u64 } },
            "notes": { "12": { "text": "great phrasing", "deleted": false, "updatedAt": 1735240000u64 } },
            "updatedAt": 1735240000u64
        }]
    })
    .to_string();
    let (status, _, body) = send_signed_http(
        port,
        "POST",
        "/v2/study/sync",
        &alice_sync,
        &group_id,
        &group_secret,
        "ios-alice",
        now,
        "n-alice",
    );
    assert_eq!(status, 200);
    let resp: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert_eq!(resp["ok"], true);
    assert!(resp["serverTime"].as_u64().unwrap() > 0);
    assert_eq!(resp["states"][0]["progress"]["positionSec"], 222.5);

    // Bob merges newer progress, bookmark "15", and note "12" deletion tombstone.
    let bob_sync = json!({
        "states": [{
            "videoId": "abc12345678",
            "progress": {
                "positionSec": 300.0, "durationSec": 600.0,
                "sentenceIndex": 60, "totalSentences": 120,
                "updatedAt": 1735240100u64, "deviceId": "mac-bob", "deviceName": "Bob Mac"
            },
            "bookmarks": { "15": { "present": true, "updatedAt": 1735240050u64 } },
            "notes": { "12": { "text": "", "deleted": true, "updatedAt": 1735240100u64 } },
            "updatedAt": 1735240100u64
        }]
    })
    .to_string();
    let (status, _, body) = send_signed_http(
        port,
        "POST",
        "/v2/study/sync",
        &bob_sync,
        &group_id,
        &group_secret,
        "mac-bob",
        now,
        "n-bob",
    );
    assert_eq!(status, 200);
    let resp: serde_json::Value = serde_json::from_slice(&body).unwrap();
    let merged = &resp["states"][0];
    assert_eq!(merged["progress"]["deviceId"], "mac-bob");
    assert_eq!(merged["bookmarks"]["12"]["present"], true);
    assert_eq!(merged["bookmarks"]["15"]["present"], true);
    assert_eq!(merged["starredWords"]["resilient"]["present"], true);
    assert_eq!(merged["notes"]["12"]["deleted"], true);

    // Incremental since == updatedAt returns empty; GET returns merged JSON.
    let (status, _, body) = send_signed_http(
        port,
        "POST",
        "/v2/study/sync",
        r#"{"since":1735240100}"#,
        &group_id,
        &group_secret,
        "ios-alice",
        now,
        "n-since",
    );
    assert_eq!(status, 200);
    let since_resp: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert!(since_resp["states"].as_array().unwrap().is_empty());

    let (status, _, body) = send_signed_http(
        port,
        "GET",
        "/v2/study/abc12345678",
        "",
        &group_id,
        &group_secret,
        "ios-alice",
        now,
        "n-get",
    );
    assert_eq!(status, 200);
    let fetched: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert_eq!(fetched["videoId"], "abc12345678");
    assert_eq!(fetched["bookmarks"]["15"]["present"], true);
    assert_eq!(fetched["notes"]["12"]["deleted"], true);

    stop.store(true, Ordering::Relaxed);
    let _ = handle.join();
    let _ = fs::remove_dir_all(&tmp);
}

#[test]
fn now_playing_presence_sync_spoof_prevention_clear_and_ttl() {
    let tmp = unique_study_tmp_dir("now-playing");
    let lib_dir = tmp.join("library");
    fs::create_dir_all(&lib_dir).unwrap();
    let cat = Arc::new(MediaCatalog::new(lib_dir));
    let study_store = Arc::new(StudyStore::new(tmp.join("study")));
    let st = Arc::new(Mutex::new(
        MirrorState::load_or_init(
            tmp.join("mirror-state.json"),
            Some("Handoff Hub Mac".to_string()),
            "127.0.0.1".to_string(),
            0,
        )
        .unwrap(),
    ));

    // Unit-level 90s TTL expiration check.
    {
        let mut guard = st.lock().unwrap();
        let server_id = guard.server_id.clone();
        let t0 = 1_735_240_000u64;
        assert!(guard.set_now_playing_at(
            t0,
            NowPlayingPresence {
                device_id: server_id,
                device_name: "Handoff Hub Mac".to_string(),
                role: DeviceRole::Hub,
                video_id: "ttl12345678".to_string(),
                title: "TTL Lesson".to_string(),
                position_sec: 45.0,
                duration_sec: Some(300.0),
                is_playing: true,
                updated_at: t0,
            },
        ));
        assert_eq!(guard.active_sessions_at(t0 + NOW_PLAYING_TTL_SECS).len(), 1);
        assert!(guard
            .active_sessions_at(t0 + NOW_PLAYING_TTL_SECS + 1)
            .is_empty());
        assert!(guard.prune_now_playing_at(t0 + NOW_PLAYING_TTL_SECS + 1));
    }

    // NDJSON set_now_playing control command parsing for object & null.
    let set_cmd: ControlCommand = serde_json::from_str(
        r#"{"cmd":"set_now_playing","nowPlaying":{"deviceId":"","deviceName":"Mac","role":"hub","videoId":"abc12345678","title":"Lesson","positionSec":12.5,"durationSec":100.0,"isPlaying":true,"updatedAt":1735240000}}"#,
    )
    .unwrap();
    assert_eq!(set_cmd.now_playing.as_ref().unwrap().video_id, "abc12345678");
    let clear_cmd: ControlCommand =
        serde_json::from_str(r#"{"cmd":"set_now_playing","nowPlaying":null}"#).unwrap();
    assert!(clear_cmd.now_playing.is_none());

    let (group_id, group_secret) = {
        let g = st.lock().unwrap();
        (g.group_id.clone(), g.group_secret.clone())
    };
    let snapshots = Arc::new(Mutex::new(Vec::new()));
    let (port, stop, handle) = spawn_study_test_server(
        Arc::clone(&st),
        Arc::clone(&cat),
        Arc::clone(&study_store),
        Arc::clone(&snapshots),
    );
    let now = state::now_secs();

    // Report nowPlaying via POST /v2/group/sync; server overrides spoofed deviceId and accepts clearNowPlaying: null.
    let sync_body = json!({
        "deviceName": "Yule's iPhone",
        "role": "mobile",
        "clearNowPlaying": null,
        "nowPlaying": {
            "deviceId": "spoofed-other",
            "deviceName": "Yule's iPhone",
            "role": "mobile",
            "videoId": "abc12345678",
            "title": "Video Title",
            "positionSec": 222.5,
            "durationSec": 600.0,
            "isPlaying": true,
            "updatedAt": now
        }
    })
    .to_string();
    let (status, _, body) = send_signed_http(
        port,
        "POST",
        "/v2/group/sync",
        &sync_body,
        &group_id,
        &group_secret,
        "ios-a1b2c3",
        now,
        "n-np-set",
    );
    assert_eq!(status, 200);
    let resp: serde_json::Value = serde_json::from_slice(&body).unwrap();
    let sessions = resp["activeSessions"].as_array().unwrap();
    assert_eq!(sessions.len(), 1);
    assert_eq!(sessions[0]["deviceId"], "ios-a1b2c3");
    assert_eq!(sessions[0]["positionSec"], 222.5);
    assert_eq!(
        snapshots.lock().unwrap().last().unwrap().active_sessions[0].device_id,
        "ios-a1b2c3"
    );

    // Clear presence via clearNowPlaying: true.
    let (status, _, body) = send_signed_http(
        port,
        "POST",
        "/v2/group/sync",
        r#"{"clearNowPlaying":true}"#,
        &group_id,
        &group_secret,
        "ios-a1b2c3",
        now,
        "n-np-clear",
    );
    assert_eq!(status, 200);
    let resp: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert!(resp["activeSessions"].as_array().unwrap().is_empty());
    assert!(snapshots
        .lock()
        .unwrap()
        .last()
        .unwrap()
        .active_sessions
        .is_empty());

    stop.store(true, Ordering::Relaxed);
    let _ = handle.join();
    let _ = fs::remove_dir_all(&tmp);
}

#[test]
fn http_v2_media_range_stream_allows_reusable_signed_headers_for_avurlasset() {
    let tmp = std::env::temp_dir().join(format!("ear-stream-range-test-{}", std::process::id()));
    let _ = fs::remove_dir_all(&tmp);
    let lib_dir = tmp.join("library");
    fs::create_dir_all(&lib_dir).unwrap();
    let media_path = tmp.join("vid12345678.mp4");
    fs::write(&media_path, b"0123456789abcdefghijklmnopqrstuvwxyz").unwrap();
    fs::write(
        lib_dir.join("vid12345678.json"),
        json!({
            "videoId": "vid12345678",
            "title": "Stream Test",
            "url": "https://www.youtube.com/watch?v=vid12345678",
            "site": "YouTube",
            "state": "ready",
            "videoPath": media_path.to_string_lossy(),
            "createdAt": 1700000000000u64,
            "updatedAt": 1700000005000u64
        })
        .to_string(),
    )
    .unwrap();

    let state_file = tmp.join("mirror-state.json");
    let study_store = Arc::new(StudyStore::new(tmp.join("study")));
    let st = Arc::new(Mutex::new(
        MirrorState::load_or_init(state_file, Some("Mac".into()), "127.0.0.1".into(), 0).unwrap(),
    ));
    let cat = Arc::new(MediaCatalog::new(lib_dir));
    let (group_id, group_secret) = {
        let g = st.lock().unwrap();
        (g.group_id.clone(), g.group_secret.clone())
    };
    let snapshots = Arc::new(Mutex::new(Vec::new()));
    let (port, stop, handle) = spawn_study_test_server(
        Arc::clone(&st),
        Arc::clone(&cat),
        Arc::clone(&study_store),
        Arc::clone(&snapshots),
    );
    let now = state::now_secs();
    let path = "/v2/videos/vid12345678/media";
    let sig = auth::sign_request(&group_secret, "GET", path, now, "static-stream-nonce", "ios-1", b"");

    let send_range = |range: &str| -> (u16, Vec<u8>) {
        let mut s = std::net::TcpStream::connect(("127.0.0.1", port)).unwrap();
        let req = format!(
            "GET {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nRange: {range}\r\nX-Ear-Group-Id: {group_id}\r\nX-Ear-Device-Id: ios-1\r\nX-Ear-Timestamp: {now}\r\nX-Ear-Nonce: static-stream-nonce\r\nX-Ear-Signature: {sig}\r\nConnection: close\r\n\r\n"
        );
        std::io::Write::write_all(&mut s, req.as_bytes()).unwrap();
        let mut buf = Vec::new();
        std::io::Read::read_to_end(&mut s, &mut buf).unwrap();
        let split = buf.windows(4).position(|w| w == b"\r\n\r\n").unwrap();
        let head = String::from_utf8_lossy(&buf[..split]);
        let status: u16 = head
            .lines()
            .next()
            .unwrap()
            .split_whitespace()
            .nth(1)
            .unwrap()
            .parse()
            .unwrap();
        (status, buf[split + 4..].to_vec())
    };

    // First Range probe (e.g. bytes=0-1) and subsequent chunk (bytes=10-19) reuse the same signed headers.
    let (s1, b1) = send_range("bytes=0-1");
    assert_eq!(s1, 206);
    assert_eq!(b1, b"01");

    let (s2, b2) = send_range("bytes=10-19");
    assert_eq!(s2, 206);
    assert_eq!(b2, b"abcdefghij");

    // Revoking the device still blocks the reused stream signature immediately.
    st.lock().unwrap().revoke_device("ios-1", "mac-host");
    let (s3, _) = send_range("bytes=0-1");
    assert_eq!(s3, 401);

    stop.store(true, Ordering::Relaxed);
    let _ = handle.join();
    let _ = fs::remove_dir_all(&tmp);
}
