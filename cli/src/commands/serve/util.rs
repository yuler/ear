//! Shared filesystem, media MIME, naming, and encoding helpers for `ear serve`.

use crate::commands::ffmpeg_dep::resolve_ffmpeg;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

pub fn is_safe_video_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 64
        && id != "index"
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

pub fn poster_mime_for_path(path: &Path) -> &'static str {
    match path
        .extension()
        .and_then(|e| e.to_str())
        .map(|s| s.to_ascii_lowercase())
        .as_deref()
    {
        Some("png") => "image/png",
        Some("webp") => "image/webp",
        _ => "image/jpeg",
    }
}

pub fn extract_poster_frame(video_path: &Path, out_path: &Path) -> bool {
    let Some(ffmpeg) = resolve_ffmpeg() else {
        return false;
    };
    for seek in ["1", "0"] {
        let status = std::process::Command::new(&ffmpeg)
            .args(["-y", "-loglevel", "error", "-ss", seek, "-i"])
            .arg(video_path)
            .args(["-frames:v", "1", "-q:v", "3"])
            .arg(out_path)
            .status();
        if let Ok(st) = status {
            if st.success()
                && fs::metadata(out_path)
                    .map(|m| m.len() > 0)
                    .unwrap_or(false)
            {
                return true;
            }
        }
    }
    let _ = fs::remove_file(out_path);
    false
}

pub fn mime_for_ext(ext: &str) -> &'static str {
    match ext {
        "mp4" | "m4v" => "video/mp4",
        "webm" => "video/webm",
        "mkv" => "video/x-matroska",
        "m4a" => "audio/mp4",
        "mp3" => "audio/mpeg",
        "opus" | "ogg" => "audio/ogg",
        _ => "application/octet-stream",
    }
}

pub fn default_computer_name() -> String {
    for key in ["EAR_COMPUTER_NAME", "COMPUTERNAME", "HOSTNAME"] {
        if let Ok(val) = std::env::var(key) {
            let trimmed = val.trim();
            if !trimmed.is_empty() {
                return trimmed.to_string();
            }
        }
    }
    if let Ok(raw) = fs::read_to_string("/etc/hostname") {
        let trimmed = raw.trim();
        if !trimmed.is_empty() {
            return trimmed.to_string();
        }
    }
    "Ear Desktop".to_string()
}

pub fn derive_short_name(name: &str) -> String {
    let trimmed = name.trim();
    if trimmed.is_empty() {
        return "Desktop".to_string();
    }
    trimmed
        .split_whitespace()
        .next()
        .unwrap_or(trimmed)
        .chars()
        .take(12)
        .collect()
}

pub fn default_library_dir() -> PathBuf {
    if let Ok(dir) = std::env::var("EAR_DATA_DIR") {
        if !dir.trim().is_empty() {
            return PathBuf::from(dir).join("library");
        }
    }
    let home = std::env::var("HOME")
        .or_else(|_| std::env::var("USERPROFILE"))
        .unwrap_or_else(|_| ".".to_string());
    #[cfg(target_os = "macos")]
    {
        Path::new(&home)
            .join("Library")
            .join("Application Support")
            .join("dev.yuler.ear")
            .join("library")
    }
    #[cfg(not(target_os = "macos"))]
    {
        Path::new(&home)
            .join(".local")
            .join("share")
            .join("dev.yuler.ear")
            .join("library")
    }
}

pub fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}

pub fn url_encode(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for b in input.bytes() {
        if b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b'~') {
            out.push(b as char);
        } else {
            out.push_str(&format!("%{b:02X}"));
        }
    }
    out
}
