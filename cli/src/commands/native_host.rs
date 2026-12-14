use crate::commands::download::library_sync::{
    find_existing_ready_media, get_library_dir, load_entry, now_millis,
};
use crate::youtube::extract_video_id;
use serde_json::{json, Value};
use std::env;
use std::io::{self, BufRead, BufReader, Read, Write};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;

const MAX_NATIVE_MESSAGE_BYTES: usize = 1024 * 1024; // 1 MiB (Chrome Native Messaging limit)

pub fn read_native_message<R: Read>(reader: &mut R) -> io::Result<Option<Value>> {
    let mut len_buf = [0u8; 4];
    match reader.read_exact(&mut len_buf) {
        Ok(()) => {}
        Err(err) if err.kind() == io::ErrorKind::UnexpectedEof => return Ok(None),
        Err(err) => return Err(err),
    }

    let len = u32::from_le_bytes(len_buf) as usize;
    if len == 0 || len > MAX_NATIVE_MESSAGE_BYTES {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            format!("Invalid native message length: {len}"),
        ));
    }

    let mut payload = vec![0u8; len];
    reader.read_exact(&mut payload)?;
    let val: Value = serde_json::from_slice(&payload)
        .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))?;
    Ok(Some(val))
}

pub fn write_native_message<W: Write>(writer: &mut W, value: &Value) -> io::Result<()> {
    let bytes = serde_json::to_vec(value)
        .map_err(|e| io::Error::new(io::ErrorKind::InvalidData, e))?;
    let len = bytes.len() as u32;
    writer.write_all(&len.to_le_bytes())?;
    writer.write_all(&bytes)?;
    writer.flush()
}

fn send_locked(out: &Arc<Mutex<io::Stdout>>, value: Value) {
    if let Ok(mut guard) = out.lock() {
        let _ = write_native_message(&mut *guard, &value);
    }
}

/// Library the extension's downloads land in. Mirrors desktop/env.ts `resolveDataDir`:
/// explicit `EAR_LIBRARY_DIR`/`EAR_DATA_DIR` win, otherwise a dev CLI (or `EAR_ENV=dev`)
/// writes to `<dataDir>/dev/library` so a running dev desktop sees live progress.
fn native_library_dir() -> Option<PathBuf> {
    let explicit = ["EAR_LIBRARY_DIR", "EAR_DATA_DIR"]
        .iter()
        .any(|k| env::var(k).is_ok_and(|v| !v.trim().is_empty()));
    let dev = match env::var("EAR_ENV").ok().map(|v| v.trim().to_lowercase()).as_deref() {
        Some("dev") => true,
        Some("prod") => false,
        _ => crate::is_dev_build(),
    };
    get_library_dir().map(|lib| dev_isolated(lib, explicit, dev))
}

fn dev_isolated(lib: PathBuf, explicit: bool, dev: bool) -> PathBuf {
    if explicit || !dev {
        return lib;
    }
    match lib.parent() {
        Some(data_dir) => data_dir.join("dev").join("library"),
        None => lib,
    }
}

const EXTERNAL_DOWNLOAD_FRESH_MS: u64 = 10_000;

fn handle_check(req_id: &str, raw_target: &str, library_dir: Option<&PathBuf>) -> Value {
    let video_id = extract_video_id(raw_target).unwrap_or_default();
    if video_id.is_empty() {
        return json!({
            "id": req_id,
            "type": "status",
            "videoId": "",
            "exists": false,
            "status": "none",
        });
    }
    if let Some(lib_dir) = library_dir {
        if let Some(existing) = find_existing_ready_media(lib_dir, &video_id) {
            return json!({
                "id": req_id,
                "type": "status",
                "videoId": video_id,
                "exists": true,
                "status": "ready",
                "title": existing.entry.title,
                "quality": existing.entry.quality,
                "path": existing.media_path.to_string_lossy(),
                "sizeBytes": existing.size_bytes,
                "percent": 100,
            });
        }
        if let Some(entry) = load_entry(lib_dir, &video_id) {
            if entry.state == "downloading"
                && now_millis().saturating_sub(entry.updated_at) < EXTERNAL_DOWNLOAD_FRESH_MS
            {
                return json!({
                    "id": req_id,
                    "type": "status",
                    "videoId": video_id,
                    "exists": false,
                    "status": "downloading",
                    "title": entry.title,
                    "quality": entry.quality,
                    "percent": entry.percent.unwrap_or(0.0),
                    "downloadedBytes": entry.downloaded_bytes.unwrap_or(0),
                    "totalBytes": entry.size_bytes.unwrap_or(0),
                    "speedBps": entry.speed_bps.unwrap_or(0),
                    "etaSeconds": entry.eta_seconds,
                });
            }
        }
    }
    json!({
        "id": req_id,
        "type": "status",
        "videoId": video_id,
        "exists": false,
        "status": "none",
    })
}

fn handle_ping(req_id: &str) -> Value {
    json!({
        "id": req_id,
        "type": "pong",
        "version": env!("CARGO_PKG_VERSION"),
        "isDev": crate::is_dev_build(),
        "libraryDir": native_library_dir().map(|p| p.to_string_lossy().to_string()),
    })
}

fn spawn_cli_stream(out: Arc<Mutex<io::Stdout>>, req_id: String, sub_args: Vec<String>) {
    thread::spawn(move || {
        let exe = match env::current_exe() {
            Ok(p) => p,
            Err(err) => {
                send_locked(
                    &out,
                    json!({ "id": req_id, "type": "error", "message": format!("Failed to locate ear binary: {err}") }),
                );
                return;
            }
        };

        let mut child = match Command::new(&exe)
            .args(&sub_args)
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
        {
            Ok(c) => c,
            Err(err) => {
                send_locked(
                    &out,
                    json!({ "id": req_id, "type": "error", "message": format!("Failed to spawn ear: {err}") }),
                );
                return;
            }
        };

        let mut saw_terminal = false;
        if let Some(stdout) = child.stdout.take() {
            let reader = BufReader::new(stdout);
            for line in reader.lines().map_while(Result::ok) {
                let trimmed = line.trim();
                if trimmed.is_empty() {
                    continue;
                }
                if let Ok(mut val) = serde_json::from_str::<Value>(trimmed) {
                    if let Some(obj) = val.as_object_mut() {
                        let msg_type = obj.get("type").and_then(|v| v.as_str()).unwrap_or("");
                        if matches!(msg_type, "result" | "done" | "error") {
                            saw_terminal = true;
                        }
                        obj.insert("id".to_string(), json!(req_id));
                    }
                    send_locked(&out, val);
                }
            }
        }

        let status = child.wait();
        if !saw_terminal {
            let err_msg = match status {
                Ok(s) if s.success() => return,
                Ok(s) => format!("ear exited with status {}", s.code().unwrap_or(-1)),
                Err(e) => format!("Failed waiting for ear: {e}"),
            };
            send_locked(
                &out,
                json!({ "id": req_id, "type": "error", "message": err_msg }),
            );
        }
    });
}

pub fn run() -> Result<(), String> {
    let stdin = io::stdin();
    let mut reader = stdin.lock();
    let out = Arc::new(Mutex::new(io::stdout()));

    while let Some(msg) = read_native_message(&mut reader)
        .map_err(|e| format!("Native messaging read error: {e}"))?
    {
        let req_id = msg
            .get("id")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        let req_type = msg.get("type").and_then(|v| v.as_str()).unwrap_or("");

        match req_type {
            "ping" => {
                send_locked(&out, handle_ping(&req_id));
            }
            "check" => {
                let target = msg
                    .get("videoId")
                    .or_else(|| msg.get("url"))
                    .and_then(|v| v.as_str())
                    .unwrap_or("");
                let lib = native_library_dir();
                send_locked(&out, handle_check(&req_id, target, lib.as_ref()));
            }
            "parse" => {
                let target = msg
                    .get("url")
                    .or_else(|| msg.get("videoId"))
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .to_string();
                if target.is_empty() {
                    send_locked(
                        &out,
                        json!({ "id": req_id, "type": "error", "message": "Missing url or videoId" }),
                    );
                } else {
                    spawn_cli_stream(
                        Arc::clone(&out),
                        req_id,
                        vec!["parse".into(), target, "--json".into()],
                    );
                }
            }
            "download" => {
                let target = msg
                    .get("videoId")
                    .or_else(|| msg.get("url"))
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .to_string();
                let quality = msg
                    .get("quality")
                    .and_then(|v| v.as_str())
                    .filter(|s| !s.is_empty())
                    .unwrap_or("720p")
                    .to_string();
                let caption_track = msg
                    .get("captionTrack")
                    .and_then(|v| v.as_str())
                    .filter(|s| !s.is_empty())
                    .map(|s| s.to_string());
                let force = msg
                    .get("force")
                    .and_then(|v| v.as_bool())
                    .unwrap_or(false);

                if target.is_empty() {
                    send_locked(
                        &out,
                        json!({ "id": req_id, "type": "error", "message": "Missing videoId or url" }),
                    );
                } else {
                    let mut sub_args = vec![
                        "download".into(),
                        target,
                        "--json".into(),
                        "-q".into(),
                        quality,
                        "--source".into(),
                        "extension".into(),
                    ];
                    if force {
                        sub_args.push("--force".into());
                    }
                    if let Some(track) = caption_track {
                        sub_args.push("--caption-track".into());
                        sub_args.push(track);
                    }
                    if let Some(lib) = native_library_dir() {
                        sub_args.push("--library-dir".into());
                        sub_args.push(lib.to_string_lossy().to_string());
                    }
                    spawn_cli_stream(Arc::clone(&out), req_id, sub_args);
                }
            }
            other => {
                send_locked(
                    &out,
                    json!({ "id": req_id, "type": "error", "message": format!("Unknown request type: {other}") }),
                );
            }
        }
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[test]
    fn framing_round_trip() {
        let input = json!({ "id": "req-1", "type": "ping" });
        let mut buf = Vec::new();
        write_native_message(&mut buf, &input).unwrap();
        assert_eq!(buf.len(), 4 + serde_json::to_vec(&input).unwrap().len());

        let mut cursor = Cursor::new(buf);
        let decoded = read_native_message(&mut cursor).unwrap().unwrap();
        assert_eq!(decoded, input);
        assert!(read_native_message(&mut cursor).unwrap().is_none());
    }

    #[test]
    fn rejects_oversized_frame() {
        let len = (MAX_NATIVE_MESSAGE_BYTES as u32 + 1).to_le_bytes();
        let mut cursor = Cursor::new(len.to_vec());
        let err = read_native_message(&mut cursor).unwrap_err();
        assert_eq!(err.kind(), io::ErrorKind::InvalidData);
    }

    #[test]
    fn dev_cli_isolates_library_under_dev() {
        let lib = PathBuf::from("/data/dev.yuler.ear/library");
        assert_eq!(dev_isolated(lib.clone(), false, true), PathBuf::from("/data/dev.yuler.ear/dev/library"));
        assert_eq!(dev_isolated(lib.clone(), false, false), lib);
        assert_eq!(dev_isolated(lib.clone(), true, true), lib);
    }

    #[test]
    fn ping_returns_pong_with_version() {
        let pong = handle_ping("abc");
        assert_eq!(pong["id"], "abc");
        assert_eq!(pong["type"], "pong");
        assert!(pong["version"].is_string());
    }

    #[test]
    fn check_reports_ready_only_when_media_exists() {
        use crate::commands::download::library_sync::{sync_entry_ready, ReadyEntryParams};
        use std::fs;

        let temp_dir = std::env::temp_dir().join(format!("ear_nh_check_{}", now_millis()));
        fs::create_dir_all(&temp_dir).unwrap();
        let media = temp_dir.join("dQw4w9WgXcQ.mp4");
        fs::write(&media, b"mp4data").unwrap();

        sync_entry_ready(ReadyEntryParams {
            library_dir: &temp_dir,
            video_id: "dQw4w9WgXcQ",
            title: "Demo",
            quality: "720p",
            thumbnail_url: None,
            source: Some("cli"),
            final_media_path: &media,
            captions_path: None,
            secondary_captions_path: None,
            secondary_subtitle_label: None,
            secondary_subtitle_is_auto: None,
            final_size: 7,
            is_audio: false,
            video_dimensions: Some((1280, 720)),
        });

        let ready = handle_check("r1", "dQw4w9WgXcQ", Some(&temp_dir));
        assert_eq!(ready["exists"], true);
        assert_eq!(ready["status"], "ready");
        assert_eq!(ready["quality"], "720p");

        // Removing the local file must allow re-download.
        fs::remove_file(&media).unwrap();
        let missing = handle_check("r2", "dQw4w9WgXcQ", Some(&temp_dir));
        assert_eq!(missing["exists"], false);
        assert_eq!(missing["status"], "none");

        let _ = fs::remove_dir_all(&temp_dir);
    }
}
