//! Ephemeral LAN HTTP/1.1 media & subtitle server for DLNA casting.
//!
//! Only the single currently cast video and its generated SRT are reachable,
//! gated by a fresh random 32-hex-char session token that rotates on every cast
//! and clears immediately on stop.

use crate::commands::captions::cues_to_srt;
use crate::types::CaptionCue;
use serde::Deserialize;
use std::fs::File;
use std::io::{BufRead, BufReader, Read, Seek, SeekFrom, Write};
use std::net::{TcpListener, TcpStream};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

#[derive(Clone, Debug)]
pub struct CastMediaSlot {
    pub token: String,
    pub video_path: PathBuf,
    pub video_size: u64,
    pub srt_bytes: Option<Vec<u8>>,
}

pub struct CastMediaServer {
    pub host: String,
    pub port: u16,
    slot: Arc<Mutex<Option<CastMediaSlot>>>,
    running: Arc<AtomicBool>,
}

#[derive(Deserialize)]
struct RawCue {
    #[serde(alias = "startMs", alias = "start_ms")]
    start_ms: u64,
    #[serde(alias = "endMs", alias = "end_ms")]
    end_ms: u64,
    text: String,
}

#[derive(Deserialize)]
struct CaptionsWrapper {
    cues: Vec<RawCue>,
}

const DEFAULT_WRITE_TIMEOUT: Duration = Duration::from_secs(5);

impl CastMediaServer {
    pub fn start(host: String) -> Result<Self, String> {
        Self::start_with_write_timeout(host, DEFAULT_WRITE_TIMEOUT)
    }

    pub(crate) fn start_with_write_timeout(
        host: String,
        write_timeout: Duration,
    ) -> Result<Self, String> {
        let listener = TcpListener::bind("0.0.0.0:0")
            .map_err(|e| format!("Failed to bind cast media server: {e}"))?;
        let port = listener
            .local_addr()
            .map_err(|e| format!("Failed to read cast server port: {e}"))?
            .port();
        listener
            .set_nonblocking(true)
            .map_err(|e| format!("Failed to set nonblocking on cast server: {e}"))?;

        let slot: Arc<Mutex<Option<CastMediaSlot>>> = Arc::new(Mutex::new(None));
        let running = Arc::new(AtomicBool::new(true));

        let slot_bg = Arc::clone(&slot);
        let running_bg = Arc::clone(&running);
        thread::spawn(move || {
            while running_bg.load(Ordering::Acquire) {
                match listener.accept() {
                    Ok((stream, _)) => {
                        let slot_conn = Arc::clone(&slot_bg);
                        let running_conn = Arc::clone(&running_bg);
                        thread::spawn(move || {
                            if let Err(err) =
                                handle_client(stream, &slot_conn, &running_conn, write_timeout)
                            {
                                if !is_benign_disconnect(&err) {
                                    eprintln!("ear cast media server error: {err}");
                                }
                            }
                        });
                    }
                    Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(25));
                    }
                    Err(_) => break,
                }
            }
        });

        Ok(Self {
            host,
            port,
            slot,
            running,
        })
    }

    pub fn set_media(
        &self,
        video_path: &Path,
        captions_path: Option<&Path>,
    ) -> Result<(String, Option<String>, u64), String> {
        let meta = std::fs::metadata(video_path)
            .map_err(|e| format!("Video file not accessible ({}): {e}", video_path.display()))?;
        if !meta.is_file() {
            return Err(format!("Not a regular video file: {}", video_path.display()));
        }
        let video_size = meta.len();
        let srt_bytes = captions_path.and_then(load_captions_as_srt);
        let token = generate_token()?;

        let media_url = format!("http://{}:{}/cast/{token}/video.mp4", self.host, self.port);
        let subtitle_url = srt_bytes
            .as_ref()
            .map(|_| format!("http://{}:{}/cast/{token}/subtitles.srt", self.host, self.port));

        let mut guard = self.slot.lock().unwrap();
        *guard = Some(CastMediaSlot {
            token,
            video_path: video_path.to_path_buf(),
            video_size,
            srt_bytes,
        });

        Ok((media_url, subtitle_url, video_size))
    }

    pub fn clear(&self) {
        if let Ok(mut guard) = self.slot.lock() {
            *guard = None;
        }
    }
}

impl Drop for CastMediaServer {
    fn drop(&mut self) {
        self.running.store(false, Ordering::Release);
    }
}

fn generate_token() -> Result<String, String> {
    let mut bytes = [0u8; 16];
    getrandom::getrandom(&mut bytes).map_err(|e| format!("Failed to generate cast token: {e}"))?;
    let mut out = String::with_capacity(32);
    for b in bytes {
        out.push_str(&format!("{b:02x}"));
    }
    Ok(out)
}

pub fn load_captions_as_srt(path: &Path) -> Option<Vec<u8>> {
    let raw = std::fs::read_to_string(path).ok()?;
    let raw_cues: Vec<RawCue> = serde_json::from_str::<CaptionsWrapper>(&raw)
        .map(|w| w.cues)
        .or_else(|_| serde_json::from_str::<Vec<RawCue>>(&raw))
        .ok()?;
    if raw_cues.is_empty() {
        return None;
    }
    let cues: Vec<CaptionCue> = raw_cues
        .into_iter()
        .map(|c| CaptionCue {
            start_ms: c.start_ms,
            end_ms: c.end_ms,
            text: c.text,
        })
        .collect();
    Some(cues_to_srt(&cues).into_bytes())
}

fn is_benign_disconnect(err: &std::io::Error) -> bool {
    matches!(
        err.kind(),
        std::io::ErrorKind::BrokenPipe
            | std::io::ErrorKind::ConnectionReset
            | std::io::ErrorKind::ConnectionAborted
            | std::io::ErrorKind::UnexpectedEof
    )
}

fn is_session_active(
    slot_lock: &Arc<Mutex<Option<CastMediaSlot>>>,
    running: &Arc<AtomicBool>,
    token: &str,
) -> bool {
    if !running.load(Ordering::Acquire) {
        return false;
    }
    slot_lock
        .lock()
        .ok()
        .and_then(|g| g.as_ref().map(|s| s.token == token))
        .unwrap_or(false)
}

fn write_all_while_active(
    stream: &mut TcpStream,
    mut data: &[u8],
    slot_lock: &Arc<Mutex<Option<CastMediaSlot>>>,
    running: &Arc<AtomicBool>,
    token: &str,
) -> std::io::Result<bool> {
    while !data.is_empty() {
        match stream.write(data) {
            Ok(0) => {
                return Err(std::io::Error::new(
                    std::io::ErrorKind::WriteZero,
                    "failed to write whole buffer",
                ));
            }
            Ok(n) => {
                data = &data[n..];
            }
            Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
            Err(e)
                if e.kind() == std::io::ErrorKind::WouldBlock
                    || e.kind() == std::io::ErrorKind::TimedOut =>
            {
                if !is_session_active(slot_lock, running, token) {
                    return Ok(false);
                }
            }
            Err(e) => return Err(e),
        }
    }
    Ok(true)
}

fn handle_client(
    mut stream: TcpStream,
    slot_lock: &Arc<Mutex<Option<CastMediaSlot>>>,
    running: &Arc<AtomicBool>,
    write_timeout: Duration,
) -> std::io::Result<()> {
    // macOS/BSD accepted sockets inherit O_NONBLOCK from the non-blocking listener.
    // Switch back to blocking so streaming waits on TCP backpressure instead of
    // aborting with WouldBlock as soon as the kernel send buffer fills up.
    stream.set_nonblocking(false)?;
    let _ = stream.set_nodelay(true);
    let _ = stream.set_read_timeout(Some(Duration::from_secs(10)));
    let _ = stream.set_write_timeout(Some(write_timeout));

    let mut reader = BufReader::new(stream.try_clone()?);
    let mut request_line = String::new();
    if reader.read_line(&mut request_line)? == 0 {
        return Ok(());
    }
    let mut parts = request_line.split_whitespace();
    let method = parts.next().unwrap_or("");
    let raw_path = parts.next().unwrap_or("");
    let path = raw_path.split('?').next().unwrap_or(raw_path);

    let mut range_header: Option<String> = None;
    loop {
        let mut line = String::new();
        let n = reader.read_line(&mut line)?;
        if n == 0 || line == "\r\n" || line == "\n" {
            break;
        }
        if let Some((k, v)) = line.split_once(':') {
            if k.trim().eq_ignore_ascii_case("range") {
                range_header = Some(v.trim().to_string());
            }
        }
    }

    if method != "GET" && method != "HEAD" {
        return write_status(&mut stream, "405 Method Not Allowed", "Method Not Allowed");
    }

    let active = slot_lock.lock().ok().and_then(|g| g.clone());
    let Some(slot) = active else {
        return write_status(&mut stream, "404 Not Found", "No active cast session");
    };

    let video_route = format!("/cast/{}/video.mp4", slot.token);
    let srt_route = format!("/cast/{}/subtitles.srt", slot.token);

    if path == video_route {
        serve_video(
            &mut stream,
            &slot.video_path,
            slot.video_size,
            range_header.as_deref(),
            method == "HEAD",
            slot_lock,
            running,
            &slot.token,
        )
    } else if path == srt_route {
        if let Some(srt) = &slot.srt_bytes {
            serve_srt(&mut stream, srt, method == "HEAD")
        } else {
            write_status(&mut stream, "404 Not Found", "No subtitles")
        }
    } else {
        write_status(&mut stream, "404 Not Found", "Not Found")
    }
}

fn serve_srt(stream: &mut TcpStream, srt: &[u8], head_only: bool) -> std::io::Result<()> {
    let header = format!(
        "HTTP/1.1 200 OK\r\nContent-Type: text/srt; charset=utf-8\r\nContent-Length: {}\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n",
        srt.len()
    );
    stream.write_all(header.as_bytes())?;
    if !head_only {
        stream.write_all(srt)?;
    }
    stream.flush()
}

#[allow(clippy::too_many_arguments)]
fn serve_video(
    stream: &mut TcpStream,
    path: &Path,
    total_size: u64,
    range_header: Option<&str>,
    head_only: bool,
    slot_lock: &Arc<Mutex<Option<CastMediaSlot>>>,
    running: &Arc<AtomicBool>,
    token: &str,
) -> std::io::Result<()> {
    let mut file = File::open(path)?;
    let (status, start, end) = if let Some(rh) = range_header {
        match parse_byte_range(rh, total_size) {
            Some((s, e)) => ("206 Partial Content", s, e),
            None => {
                let resp = format!(
                    "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */{total_size}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                );
                stream.write_all(resp.as_bytes())?;
                return stream.flush();
            }
        }
    } else {
        ("200 OK", 0, total_size.saturating_sub(1))
    };

    let content_len = if total_size == 0 { 0 } else { end - start + 1 };
    let mut header = format!(
        "HTTP/1.1 {status}\r\nContent-Type: video/mp4\r\nAccept-Ranges: bytes\r\nContent-Length: {content_len}\r\ntransferMode.dlna.org: Streaming\r\ncontentFeatures.dlna.org: DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000\r\nConnection: close\r\n"
    );
    if status.starts_with("206") {
        header.push_str(&format!("Content-Range: bytes {start}-{end}/{total_size}\r\n"));
    }
    header.push_str("\r\n");
    if !write_all_while_active(stream, header.as_bytes(), slot_lock, running, token)? {
        return Ok(());
    }

    if head_only || content_len == 0 {
        return stream.flush();
    }

    file.seek(SeekFrom::Start(start))?;
    let mut remaining = content_len;
    let mut buf = [0u8; 64 * 1024];
    while remaining > 0 {
        if !is_session_active(slot_lock, running, token) {
            return Ok(());
        }
        let to_read = (remaining as usize).min(buf.len());
        let n = file.read(&mut buf[..to_read])?;
        if n == 0 {
            break;
        }
        if !write_all_while_active(stream, &buf[..n], slot_lock, running, token)? {
            return Ok(());
        }
        remaining -= n as u64;
    }
    stream.flush()
}

pub fn parse_byte_range(header: &str, total: u64) -> Option<(u64, u64)> {
    if total == 0 {
        return None;
    }
    let spec = header.trim().strip_prefix("bytes=")?;
    let first = spec.split(',').next()?.trim();
    let (start_s, end_s) = first.split_once('-')?;
    if start_s.is_empty() {
        let suffix: u64 = end_s.parse().ok()?;
        if suffix == 0 {
            return None;
        }
        let start = total.saturating_sub(suffix);
        return Some((start, total - 1));
    }
    let start: u64 = start_s.parse().ok()?;
    if start >= total {
        return None;
    }
    let end = if end_s.is_empty() {
        total - 1
    } else {
        end_s.parse::<u64>().ok()?.min(total - 1)
    };
    if end < start {
        return None;
    }
    Some((start, end))
}

fn write_status(stream: &mut TcpStream, status: &str, msg: &str) -> std::io::Result<()> {
    let resp = format!(
        "HTTP/1.1 {status}\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{msg}",
        msg.len()
    );
    stream.write_all(resp.as_bytes())?;
    stream.flush()
}
