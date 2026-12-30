//! Unit and loopback TCP WebSocket integration tests for M4 real-time remote playback control.

use super::*;
use crate::commands::serve::auth::{
    sign_request, HEADER_DEVICE_ID, HEADER_GROUP_ID, HEADER_NONCE, HEADER_SIGNATURE,
    HEADER_TIMESTAMP,
};
use crate::commands::serve::group::DeviceRole;
use crate::commands::serve::remote::{
    RemoteAction, RemoteBroker, RemoteControlCommand, RemoteEnvelope, RemotePlaybackState,
};
use crate::commands::serve::ws::{
    compute_accept_key, read_frame, write_masked_frame, WsFrame, OPCODE_CLOSE, OPCODE_PING,
    OPCODE_TEXT,
};
use std::fs;
use std::io::{Read, Write};
use std::net::{TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

static REMOTE_TEST_COUNTER: AtomicU64 = AtomicU64::new(0);

fn unique_tmp_dir(prefix: &str) -> PathBuf {
    let seq = REMOTE_TEST_COUNTER.fetch_add(1, Ordering::Relaxed);
    let dir = std::env::temp_dir().join(format!(
        "ear-{prefix}-{}-{}-{seq}",
        std::process::id(),
        state::now_secs()
    ));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    dir
}

fn sample_state(device_id: &str, is_playing: bool, updated_at: u64) -> RemotePlaybackState {
    RemotePlaybackState {
        device_id: device_id.to_string(),
        device_name: format!("Device {device_id}"),
        role: DeviceRole::Mobile,
        video_id: Some("dQw4w9WgXcQ".to_string()),
        title: Some("Sample Video".to_string()),
        is_playing,
        position_sec: 42.5,
        duration_sec: Some(212.0),
        rate: 1.25,
        sentence_index: Some(4),
        total_sentences: Some(40),
        ab_loop_active: true,
        updated_at,
    }
}

fn sample_command(from: &str, target: &str, action: RemoteAction) -> RemoteControlCommand {
    RemoteControlCommand {
        command_id: "cmd-1".to_string(),
        from_device_id: from.to_string(),
        from_device_name: format!("Device {from}"),
        target_device_id: target.to_string(),
        action,
        position_sec: Some(12.5),
        rate: None,
        video_id: None,
        sent_at: 1_700_000_000,
    }
}

fn read_http_head(stream: &mut TcpStream) -> (u16, String) {
    let mut raw = Vec::new();
    let mut byte = [0u8; 1];
    while !raw.ends_with(b"\r\n\r\n") {
        let n = stream.read(&mut byte).expect("read HTTP response header");
        assert!(n > 0, "unexpected EOF while reading HTTP header");
        raw.push(byte[0]);
    }
    let head = String::from_utf8_lossy(&raw).to_string();
    let status = head
        .lines()
        .next()
        .unwrap()
        .split_whitespace()
        .nth(1)
        .unwrap()
        .parse::<u16>()
        .unwrap();
    (status, head)
}

#[test]
fn remote_action_toggle_ab_loop_serializes_exact_camel_case_and_round_trips() {
    let json_val = serde_json::to_string(&RemoteAction::ToggleABLoop).unwrap();
    assert_eq!(json_val, "\"toggleABLoop\"");
    let decoded: RemoteAction = serde_json::from_str(&json_val).unwrap();
    assert_eq!(decoded, RemoteAction::ToggleABLoop);

    let env = RemoteEnvelope::Command(sample_command("ios-1", "hub-1", RemoteAction::ToggleABLoop));
    let wire = serde_json::to_string(&env).unwrap();
    assert!(wire.contains("\"type\":\"command\""));
    assert!(wire.contains("\"commandId\":\"cmd-1\""));
    assert!(wire.contains("\"action\":\"toggleABLoop\""));
    let back: RemoteEnvelope = serde_json::from_str(&wire).unwrap();
    assert_eq!(back, env);

    let ack = RemoteEnvelope::Ack {
        command_id: "cmd-1".to_string(),
        target_device_id: "hub-1".to_string(),
        delivered: true,
        reason: None,
    };
    let ack_wire = serde_json::to_string(&ack).unwrap();
    assert!(ack_wire.contains("\"type\":\"ack\""));
    assert!(ack_wire.contains("\"commandId\":\"cmd-1\""));
    assert!(ack_wire.contains("\"targetDeviceId\":\"hub-1\""));
    assert!(ack_wire.contains("\"delivered\":true"));
    assert_eq!(serde_json::from_str::<RemoteEnvelope>(&ack_wire).unwrap(), ack);
}

#[test]
fn remote_broker_routes_to_hub_peer_and_offline_and_broadcasts_states() {
    let hub_events: Arc<Mutex<Vec<serde_json::Value>>> = Arc::new(Mutex::new(Vec::new()));
    let hub_events_cb = Arc::clone(&hub_events);
    let broker = RemoteBroker::new(Some(Arc::new(move |ev| {
        hub_events_cb.lock().unwrap().push(ev);
    })));

    let (conn_a, rx_a, snap_a) = broker.register_client("ios-a");
    assert!(snap_a.is_empty());
    let (conn_b, rx_b, _) = broker.register_client("ios-b");

    // 1. Route command targeting Hub -> invokes Hub callback
    let to_hub = sample_command("ios-a", "hub-1", RemoteAction::TogglePlay);
    assert_eq!(broker.route_command(to_hub, "hub-1"), (true, None));
    {
        let events = hub_events.lock().unwrap();
        assert_eq!(events.len(), 1);
        assert_eq!(events[0]["type"], "remote_command");
        assert_eq!(events[0]["command"]["action"], "togglePlay");
    }

    // 2. Route command targeting connected peer ios-b -> delivered to rx_b
    let to_b = sample_command("ios-a", "ios-b", RemoteAction::NextSentence);
    assert_eq!(broker.route_command(to_b, "hub-1"), (true, None));
    let raw_b = rx_b.recv_timeout(Duration::from_secs(2)).unwrap();
    let parsed_b: RemoteEnvelope = serde_json::from_str(&raw_b).unwrap();
    assert!(matches!(
        parsed_b,
        RemoteEnvelope::Command(c) if c.action == RemoteAction::NextSentence
    ));

    // 3. Route command targeting offline peer -> target_offline
    let to_offline = sample_command("ios-a", "ios-offline", RemoteAction::Pause);
    assert_eq!(
        broker.route_command(to_offline, "hub-1"),
        (false, Some("target_offline".to_string()))
    );

    // 4. State update from ios-a broadcasts to ios-b (not back to ios-a) and emits remote_states to Hub
    broker.update_state(sample_state("ios-a", true, 1_700_000_010));
    let state_msg_b = rx_b.recv_timeout(Duration::from_secs(2)).unwrap();
    let state_env_b: RemoteEnvelope = serde_json::from_str(&state_msg_b).unwrap();
    assert!(matches!(
        state_env_b,
        RemoteEnvelope::State { state } if state.device_id == "ios-a" && state.is_playing
    ));
    assert!(rx_a.try_recv().is_err());
    {
        let events = hub_events.lock().unwrap();
        assert_eq!(events.last().unwrap()["type"], "remote_states");
        assert_eq!(events.last().unwrap()["states"].as_array().unwrap().len(), 1);
    }

    broker.unregister_client("ios-a", conn_a);
    broker.unregister_client("ios-b", conn_b);
}

#[test]
fn loopback_ws_rejects_unauth_and_routes_signed_command_to_hub_with_ack() {
    let dir = unique_tmp_dir("remote-ws");
    let lib_dir = dir.join("library");
    fs::create_dir_all(&lib_dir).unwrap();
    let state_file = dir.join("mirror-state.json");
    let study_store = Arc::new(StudyStore::new(dir.join("study")));
    let catalog = Arc::new(MediaCatalog::new(lib_dir));
    let st = Arc::new(Mutex::new(
        MirrorState::load_or_init(state_file, Some("Test Hub".to_string()), "127.0.0.1".to_string(), 0)
            .unwrap(),
    ));

    let (group_id, group_secret, hub_id) = {
        let guard = st.lock().unwrap();
        (
            guard.group_id.clone(),
            guard.group_secret.clone(),
            guard.server_id.clone(),
        )
    };

    let hub_events: Arc<Mutex<Vec<serde_json::Value>>> = Arc::new(Mutex::new(Vec::new()));
    let hub_events_cb = Arc::clone(&hub_events);
    let broker = Arc::new(RemoteBroker::new(Some(Arc::new(move |ev| {
        hub_events_cb.lock().unwrap().push(ev);
    }))));
    broker.update_state(sample_state(&hub_id, true, state::now_secs()));

    let listener = TcpListener::bind(("127.0.0.1", 0)).unwrap();
    let port = listener.local_addr().unwrap().port();
    listener.set_nonblocking(true).unwrap();
    let stop = Arc::new(AtomicBool::new(false));
    let stop_srv = Arc::clone(&stop);
    let st_srv = Arc::clone(&st);
    let cat_srv = Arc::clone(&catalog);
    let study_srv = Arc::clone(&study_store);
    let broker_srv = Arc::clone(&broker);
    let server = thread::spawn(move || {
        let noop = |_s: ServerSnapshot| {};
        while !stop_srv.load(Ordering::Relaxed) {
            if let Ok((stream, _)) = listener.accept() {
                let _ = stream.set_nonblocking(false);
                let st_c = Arc::clone(&st_srv);
                let cat_c = Arc::clone(&cat_srv);
                let study_c = Arc::clone(&study_srv);
                let broker_c = Arc::clone(&broker_srv);
                thread::spawn(move || {
                    http::handle_connection_full(stream, st_c, cat_c, study_c, broker_c, &noop);
                });
            } else {
                thread::sleep(Duration::from_millis(5));
            }
        }
    });

    // 1. Unauthorized upgrade is rejected with 401
    {
        let mut sock = TcpStream::connect(("127.0.0.1", port)).unwrap();
        let _ = sock.set_read_timeout(Some(Duration::from_secs(3)));
        let req = "GET /v2/remote/ws HTTP/1.1\r\n\
                   Host: 127.0.0.1\r\n\
                   Upgrade: websocket\r\n\
                   Connection: Upgrade\r\n\
                   Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\
                   Sec-WebSocket-Version: 13\r\n\r\n";
        sock.write_all(req.as_bytes()).unwrap();
        let (status, _) = read_http_head(&mut sock);
        assert_eq!(status, 401);
    }

    // 2. HMAC-signed upgrade succeeds with 101, delivers state_snapshot, handles ping, and acks command to Hub
    {
        let mut sock = TcpStream::connect(("127.0.0.1", port)).unwrap();
        let _ = sock.set_read_timeout(Some(Duration::from_secs(3)));
        let ts = state::now_secs();
        let nonce = "ws-nonce-1";
        let device_id = "ios-peer-1";
        let sig = sign_request(&group_secret, "GET", "/v2/remote/ws", ts, nonce, device_id, b"");
        let ws_key = "dGhlIHNhbXBsZSBub25jZQ==";
        let req = format!(
            "GET /v2/remote/ws HTTP/1.1\r\n\
             Host: 127.0.0.1\r\n\
             Upgrade: websocket\r\n\
             Connection: Upgrade\r\n\
             Sec-WebSocket-Key: {ws_key}\r\n\
             Sec-WebSocket-Version: 13\r\n\
             {HEADER_GROUP_ID}: {group_id}\r\n\
             {HEADER_DEVICE_ID}: {device_id}\r\n\
             {HEADER_TIMESTAMP}: {ts}\r\n\
             {HEADER_NONCE}: {nonce}\r\n\
             {HEADER_SIGNATURE}: {sig}\r\n\r\n"
        );
        sock.write_all(req.as_bytes()).unwrap();
        let (status, head) = read_http_head(&mut sock);
        assert_eq!(status, 101);
        let expected_accept = compute_accept_key(ws_key);
        assert!(head.contains(&format!("Sec-WebSocket-Accept: {expected_accept}")));

        // Initial frame is state_snapshot containing the Hub's playback state
        let WsFrame::Text(snap_text) = read_frame(&mut sock).unwrap() else {
            panic!("expected initial state_snapshot text frame");
        };
        let snap_env: RemoteEnvelope = serde_json::from_str(&snap_text).unwrap();
        assert!(matches!(
            snap_env,
            RemoteEnvelope::StateSnapshot { states } if states.len() == 1 && states[0].device_id == hub_id
        ));

        // Ping -> Pong
        write_masked_frame(&mut sock, OPCODE_PING, b"hi", [9, 8, 7, 6]).unwrap();
        assert_eq!(read_frame(&mut sock).unwrap(), WsFrame::Pong(b"hi".to_vec()));

        // Command targeting Hub -> ack + Hub callback fired
        let cmd_env = RemoteEnvelope::Command(sample_command(
            device_id,
            &hub_id,
            RemoteAction::ToggleABLoop,
        ));
        let cmd_json = serde_json::to_string(&cmd_env).unwrap();
        write_masked_frame(&mut sock, OPCODE_TEXT, cmd_json.as_bytes(), [1, 2, 3, 4]).unwrap();

        let WsFrame::Text(ack_text) = read_frame(&mut sock).unwrap() else {
            panic!("expected ack text frame");
        };
        let ack_env: RemoteEnvelope = serde_json::from_str(&ack_text).unwrap();
        assert_eq!(
            ack_env,
            RemoteEnvelope::Ack {
                command_id: "cmd-1".to_string(),
                target_device_id: hub_id.clone(),
                delivered: true,
                reason: None,
            }
        );

        let events = hub_events.lock().unwrap();
        assert!(events
            .iter()
            .any(|ev| ev["type"] == "remote_command" && ev["command"]["action"] == "toggleABLoop"));

        write_masked_frame(&mut sock, OPCODE_CLOSE, &[], [4, 3, 2, 1]).unwrap();
    }

    stop.store(true, Ordering::Relaxed);
    let _ = server.join();
    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn remote_broker_disconnects_revoked_and_reset_peers_immediately() {
    let broker = RemoteBroker::noop();
    let (_c1, rx1, _) = broker.register_client("ios-1");
    let (_c2, rx2, _) = broker.register_client("ipad-2");

    broker.update_state(RemotePlaybackState {
        device_id: "ios-1".to_string(),
        device_name: "iPhone".to_string(),
        role: DeviceRole::Mobile,
        video_id: Some("vid1".to_string()),
        title: Some("Lesson 1".to_string()),
        is_playing: true,
        position_sec: 12.0,
        duration_sec: Some(120.0),
        rate: 1.0,
        sentence_index: Some(1),
        total_sentences: Some(10),
        ab_loop_active: false,
        updated_at: 100,
    });
    assert!(rx2.try_recv().is_ok());

    // Revoking ios-1 drops its channel and removes its state immediately.
    broker.disconnect_device("ios-1");
    assert_eq!(rx1.try_recv(), Err(std::sync::mpsc::TryRecvError::Disconnected));
    assert!(broker.states_snapshot().is_empty());

    // Drain the state_snapshot broadcast sent to ipad-2 by clear_state, then reset group key.
    let _ = rx2.try_recv();
    broker.disconnect_all(Some("hub-1"));
    assert_eq!(rx2.try_recv(), Err(std::sync::mpsc::TryRecvError::Disconnected));
}
