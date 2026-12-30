//! Low-level HTTP/1.1 request parsing, response writing, byte-range streaming, and media asset serving.

use crate::commands::serve::catalog::{poster_mime_for_path, MediaCatalog};
use serde_json::json;
use std::collections::HashMap;
use std::fs::File;
use std::io::{Read, Seek, SeekFrom, Write};
use std::net::TcpStream;
use std::sync::Arc;
use std::time::{Duration, Instant};

const MAX_HEADER_BYTES: usize = 32 * 1024;
const MAX_BODY_BYTES: usize = 2 * 1024 * 1024;
const HEADER_READ_DEADLINE: Duration = Duration::from_secs(10);
const BODY_READ_DEADLINE: Duration = Duration::from_secs(15);

pub(crate) struct HttpRequest {
    pub method: String,
    pub path: String,
    pub headers: HashMap<String, String>,
    pub body: Vec<u8>,
}

pub(crate) enum HttpReadError {
    Eof,
    BadRequest,
    HeaderTooLarge,
    BodyTooLarge,
    Timeout,
}

pub fn write_service_unavailable(stream: &mut TcpStream) {
    let _ = stream.set_write_timeout(Some(Duration::from_secs(5)));
    let _ = write_json(
        stream,
        503,
        "Service Unavailable",
        &json!({ "error": "too_many_connections" }),
    );
}

pub(crate) fn serve_video_asset(
    stream: &mut TcpStream,
    req: &HttpRequest,
    video_id: &str,
    kind: &str,
    catalog: &Arc<MediaCatalog>,
) {
    match kind {
        "captions" => {
            let Some(p) = catalog.resolve_captions(video_id) else {
                let _ = write_json(stream, 404, "Not Found", &json!({ "error": "no_captions" }));
                return;
            };
            let Ok(bytes) = std::fs::read(p) else {
                let _ = write_json(
                    stream,
                    500,
                    "Internal Server Error",
                    &json!({ "error": "read_failed" }),
                );
                return;
            };
            let _ = write_bytes(stream, 200, "OK", "application/json; charset=utf-8", &bytes);
        }
        "secondary-captions" => {
            let Some(p) = catalog.resolve_secondary_captions(video_id) else {
                let _ = write_json(
                    stream,
                    404,
                    "Not Found",
                    &json!({ "error": "no_secondary_captions" }),
                );
                return;
            };
            let Ok(bytes) = std::fs::read(p) else {
                let _ = write_json(
                    stream,
                    500,
                    "Internal Server Error",
                    &json!({ "error": "read_failed" }),
                );
                return;
            };
            let _ = write_bytes(stream, 200, "OK", "application/json; charset=utf-8", &bytes);
        }
        "poster" => {
            let Some(p) = catalog.resolve_poster(video_id) else {
                let _ = write_json(stream, 404, "Not Found", &json!({ "error": "no_poster" }));
                return;
            };
            let Ok(bytes) = std::fs::read(&p) else {
                let _ = write_json(
                    stream,
                    500,
                    "Internal Server Error",
                    &json!({ "error": "read_failed" }),
                );
                return;
            };
            let _ = write_bytes(stream, 200, "OK", poster_mime_for_path(&p), &bytes);
        }
        "media" => {
            let Some(m) = catalog.resolve_media(video_id) else {
                let _ = write_json(stream, 404, "Not Found", &json!({ "error": "no_media" }));
                return;
            };
            let etag = format!("\"sha256:{}\"", m.content_sha256);
            if let Some(if_match) = req.headers.get("if-match").map(String::as_str) {
                let matched = if_match
                    .split(',')
                    .map(str::trim)
                    .any(|tag| tag == "*" || tag == etag);
                if !matched {
                    let _ = write_json(
                        stream,
                        412,
                        "Precondition Failed",
                        &json!({ "error": "representation_changed" }),
                    );
                    return;
                }
            }
            let _ = stream_file_with_range(
                stream,
                &m.path,
                &m.mime_type,
                m.size_bytes,
                &etag,
                &m.content_sha256,
                req.headers.get("range").map(String::as_str),
            );
        }
        _ => {
            let _ = write_json(stream, 404, "Not Found", &json!({ "error": "not_found" }));
        }
    }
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

fn stream_file_with_range(
    stream: &mut TcpStream,
    path: &std::path::Path,
    mime: &str,
    total: u64,
    etag: &str,
    content_sha256: &str,
    range_header: Option<&str>,
) -> std::io::Result<()> {
    let mut file = File::open(path)?;
    let (status, reason, start, end) = match range_header {
        Some(hdr) => match parse_byte_range(hdr, total) {
            Some((s, e)) => (206, "Partial Content", s, e),
            None => {
                let resp = format!(
                    "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */{total}\r\nETag: {etag}\r\nX-Ear-Content-Sha256: {content_sha256}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                );
                stream.write_all(resp.as_bytes())?;
                return Ok(());
            }
        },
        None => (200, "OK", 0, total.saturating_sub(1)),
    };

    let len = if total == 0 { 0 } else { end - start + 1 };
    let mut head = format!(
        "HTTP/1.1 {status} {reason}\r\nContent-Type: {mime}\r\nAccept-Ranges: bytes\r\nETag: {etag}\r\nX-Ear-Content-Sha256: {content_sha256}\r\nContent-Length: {len}\r\nConnection: close\r\n"
    );
    if status == 206 {
        head.push_str(&format!("Content-Range: bytes {start}-{end}/{total}\r\n"));
    }
    head.push_str("\r\n");
    stream.write_all(head.as_bytes())?;

    if len == 0 {
        return Ok(());
    }
    file.seek(SeekFrom::Start(start))?;
    let mut remaining = len;
    let mut buf = [0u8; 64 * 1024];
    while remaining > 0 {
        let to_read = remaining.min(buf.len() as u64) as usize;
        let n = file.read(&mut buf[..to_read])?;
        if n == 0 {
            break;
        }
        stream.write_all(&buf[..n])?;
        remaining -= n as u64;
    }
    stream.flush()
}

fn find_header_end(buf: &[u8]) -> Option<(usize, usize)> {
    for i in 0..buf.len() {
        if i + 4 <= buf.len() && &buf[i..i + 4] == b"\r\n\r\n" {
            return Some((i, i + 4));
        }
        if i + 2 <= buf.len() && &buf[i..i + 2] == b"\n\n" {
            return Some((i, i + 2));
        }
    }
    None
}

pub(crate) fn read_request(stream: &mut TcpStream) -> Result<HttpRequest, HttpReadError> {
    let head_deadline = Instant::now() + HEADER_READ_DEADLINE;
    let mut raw = Vec::with_capacity(1024);
    let mut chunk = [0u8; 4096];

    let (head_end, body_start) = loop {
        if let Some(pos) = find_header_end(&raw) {
            break pos;
        }
        if raw.len() >= MAX_HEADER_BYTES {
            return Err(HttpReadError::HeaderTooLarge);
        }
        let now = Instant::now();
        if now >= head_deadline {
            return Err(HttpReadError::Timeout);
        }
        let _ = stream.set_read_timeout(Some(head_deadline.saturating_duration_since(now)));
        let max_to_read = (MAX_HEADER_BYTES + 4 - raw.len()).min(chunk.len());
        match stream.read(&mut chunk[..max_to_read]) {
            Ok(0) => {
                return if raw.is_empty() {
                    Err(HttpReadError::Eof)
                } else {
                    Err(HttpReadError::BadRequest)
                };
            }
            Ok(n) => raw.extend_from_slice(&chunk[..n]),
            Err(e)
                if matches!(
                    e.kind(),
                    std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut
                ) =>
            {
                return Err(HttpReadError::Timeout);
            }
            Err(_) => return Err(HttpReadError::Eof),
        }
    };

    if head_end > MAX_HEADER_BYTES {
        return Err(HttpReadError::HeaderTooLarge);
    }

    let head_str = std::str::from_utf8(&raw[..head_end]).map_err(|_| HttpReadError::BadRequest)?;
    let mut lines = head_str.split('\n');
    let request_line = lines
        .next()
        .ok_or(HttpReadError::BadRequest)?
        .trim_end_matches('\r');
    let mut parts = request_line.split_whitespace();
    let method = parts.next().ok_or(HttpReadError::BadRequest)?.to_string();
    let path = parts.next().ok_or(HttpReadError::BadRequest)?.to_string();
    if parts.next().is_none() {
        return Err(HttpReadError::BadRequest);
    }

    let mut headers = HashMap::new();
    for line in lines {
        let trimmed = line.trim_end_matches('\r');
        if trimmed.is_empty() {
            continue;
        }
        if let Some((k, v)) = trimmed.split_once(':') {
            headers.insert(k.trim().to_ascii_lowercase(), v.trim().to_string());
        }
    }

    let content_len = match headers.get("content-length") {
        Some(v) => v.parse::<usize>().map_err(|_| HttpReadError::BadRequest)?,
        None => 0,
    };
    if content_len > MAX_BODY_BYTES {
        return Err(HttpReadError::BodyTooLarge);
    }

    let mut body = Vec::with_capacity(content_len);
    let already = &raw[body_start..];
    let take_initial = already.len().min(content_len);
    body.extend_from_slice(&already[..take_initial]);

    let body_deadline = Instant::now() + BODY_READ_DEADLINE;
    while body.len() < content_len {
        let now = Instant::now();
        if now >= body_deadline {
            return Err(HttpReadError::Timeout);
        }
        let _ = stream.set_read_timeout(Some(body_deadline.saturating_duration_since(now)));
        let want = (content_len - body.len()).min(chunk.len());
        match stream.read(&mut chunk[..want]) {
            Ok(0) => return Err(HttpReadError::BadRequest),
            Ok(n) => body.extend_from_slice(&chunk[..n]),
            Err(e)
                if matches!(
                    e.kind(),
                    std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut
                ) =>
            {
                return Err(HttpReadError::Timeout);
            }
            Err(_) => return Err(HttpReadError::Eof),
        }
    }

    Ok(HttpRequest {
        method,
        path,
        headers,
        body,
    })
}

pub(crate) fn write_json(
    stream: &mut TcpStream,
    status: u16,
    reason: &str,
    value: &serde_json::Value,
) -> std::io::Result<()> {
    let bytes = serde_json::to_vec(value).unwrap_or_default();
    write_bytes(stream, status, reason, "application/json; charset=utf-8", &bytes)
}

pub(crate) fn write_bytes(
    stream: &mut TcpStream,
    status: u16,
    reason: &str,
    content_type: &str,
    bytes: &[u8],
) -> std::io::Result<()> {
    let mut buf = format!(
        "HTTP/1.1 {status} {reason}\r\nContent-Type: {content_type}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        bytes.len()
    )
    .into_bytes();
    buf.extend_from_slice(bytes);
    stream.write_all(&buf)?;
    stream.flush()
}
