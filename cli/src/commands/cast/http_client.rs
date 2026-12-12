//! Minimal HTTP/1.1 client over `std::net::TcpStream` for local LAN UPnP/DLNA.

use std::io::{BufRead, BufReader, Read, Write};
use std::net::{TcpStream, ToSocketAddrs};
use std::time::Duration;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ParsedUrl {
    pub host: String,
    pub port: u16,
    pub path: String,
}

impl ParsedUrl {
    pub fn parse(raw: &str) -> Result<Self, String> {
        let trimmed = raw.trim();
        let rest = trimmed
            .strip_prefix("http://")
            .ok_or_else(|| format!("Only http:// URLs are supported for DLNA: {trimmed}"))?;
        let (authority, path) = match rest.find('/') {
            Some(idx) => (&rest[..idx], &rest[idx..]),
            None => (rest, "/"),
        };
        if authority.is_empty() {
            return Err(format!("Missing host in URL: {trimmed}"));
        }
        let (host, port) = if let Some(stripped) = authority.strip_prefix('[') {
            let end = stripped
                .find(']')
                .ok_or_else(|| format!("Invalid IPv6 host in URL: {trimmed}"))?;
            let host = stripped[..end].to_string();
            let after = &stripped[end + 1..];
            let port = if let Some(p) = after.strip_prefix(':') {
                p.parse::<u16>()
                    .map_err(|_| format!("Invalid port in URL: {trimmed}"))?
            } else {
                80
            };
            (host, port)
        } else if let Some((h, p)) = authority.rsplit_once(':') {
            let port = p
                .parse::<u16>()
                .map_err(|_| format!("Invalid port in URL: {trimmed}"))?;
            (h.to_string(), port)
        } else {
            (authority.to_string(), 80)
        };
        Ok(Self {
            host,
            port,
            path: path.to_string(),
        })
    }

    pub fn authority(&self) -> String {
        if self.port == 80 {
            self.host.clone()
        } else {
            format!("{}:{}", self.host, self.port)
        }
    }

    pub fn resolve_relative(&self, rel: &str) -> String {
        let rel = rel.trim();
        if rel.starts_with("http://") || rel.starts_with("https://") {
            return rel.to_string();
        }
        if rel.starts_with('/') {
            return format!("http://{}{}", self.authority(), rel);
        }
        let base_dir = match self.path.rfind('/') {
            Some(idx) => &self.path[..=idx],
            None => "/",
        };
        format!("http://{}{}{}", self.authority(), base_dir, rel)
    }
}

#[derive(Debug)]
pub struct HttpResponse {
    pub status: u16,
    pub body: String,
}

pub fn http_get(url: &str, timeout: Duration) -> Result<HttpResponse, String> {
    let parsed = ParsedUrl::parse(url)?;
    let req = format!(
        "GET {} HTTP/1.1\r\nHost: {}\r\nUser-Agent: Ear-DLNA/1.0\r\nAccept: */*\r\nConnection: close\r\n\r\n",
        parsed.path,
        parsed.authority()
    );
    send_request(&parsed, req.as_bytes(), timeout)
}

pub fn http_post_soap(
    url: &str,
    soap_action: &str,
    body: &str,
    timeout: Duration,
) -> Result<HttpResponse, String> {
    let parsed = ParsedUrl::parse(url)?;
    let req = format!(
        "POST {} HTTP/1.1\r\nHost: {}\r\nUser-Agent: Ear-DLNA/1.0\r\nContent-Type: text/xml; charset=\"utf-8\"\r\nSOAPACTION: \"{}\"\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
        parsed.path,
        parsed.authority(),
        soap_action,
        body.len(),
        body
    );
    send_request(&parsed, req.as_bytes(), timeout)
}

fn send_request(
    parsed: &ParsedUrl,
    raw_request: &[u8],
    timeout: Duration,
) -> Result<HttpResponse, String> {
    let addr = (parsed.host.as_str(), parsed.port)
        .to_socket_addrs()
        .map_err(|e| format!("Failed to resolve {}:{} ({e})", parsed.host, parsed.port))?
        .next()
        .ok_or_else(|| format!("No address for {}:{}", parsed.host, parsed.port))?;

    let mut stream = TcpStream::connect_timeout(&addr, timeout)
        .map_err(|e| format!("Failed to connect to {}:{} ({e})", parsed.host, parsed.port))?;
    let _ = stream.set_read_timeout(Some(timeout));
    let _ = stream.set_write_timeout(Some(timeout));
    stream
        .write_all(raw_request)
        .map_err(|e| format!("Failed to write HTTP request: {e}"))?;
    stream.flush().ok();

    let mut reader = BufReader::new(stream);
    let mut status_line = String::new();
    reader
        .read_line(&mut status_line)
        .map_err(|e| format!("Failed to read HTTP status line: {e}"))?;
    let status = status_line
        .split_whitespace()
        .nth(1)
        .and_then(|s| s.parse::<u16>().ok())
        .ok_or_else(|| format!("Invalid HTTP response status: {}", status_line.trim()))?;

    let mut content_length: Option<usize> = None;
    let mut chunked = false;
    loop {
        let mut line = String::new();
        let n = reader
            .read_line(&mut line)
            .map_err(|e| format!("Failed to read HTTP headers: {e}"))?;
        if n == 0 || line == "\r\n" || line == "\n" {
            break;
        }
        if let Some((k, v)) = line.split_once(':') {
            let key = k.trim().to_ascii_lowercase();
            let val = v.trim();
            if key == "content-length" {
                content_length = val.parse::<usize>().ok();
            } else if key == "transfer-encoding" && val.to_ascii_lowercase().contains("chunked") {
                chunked = true;
            }
        }
    }

    let body_bytes = if chunked {
        read_chunked_body(&mut reader)?
    } else if let Some(len) = content_length {
        let capped = len.min(2 * 1024 * 1024);
        let mut buf = vec![0u8; capped];
        reader
            .read_exact(&mut buf)
            .map_err(|e| format!("Failed to read HTTP body: {e}"))?;
        buf
    } else {
        let mut buf = Vec::new();
        let mut limited = reader.take(2 * 1024 * 1024);
        let _ = limited.read_to_end(&mut buf);
        buf
    };

    Ok(HttpResponse {
        status,
        body: String::from_utf8_lossy(&body_bytes).into_owned(),
    })
}

fn read_chunked_body<R: BufRead>(reader: &mut R) -> Result<Vec<u8>, String> {
    let mut out = Vec::new();
    loop {
        let mut size_line = String::new();
        let n = reader
            .read_line(&mut size_line)
            .map_err(|e| format!("Failed to read chunk size: {e}"))?;
        if n == 0 {
            break;
        }
        let hex = size_line.split(';').next().unwrap_or("").trim();
        let chunk_len = usize::from_str_radix(hex, 16)
            .map_err(|_| format!("Invalid chunk length: {hex}"))?;
        if chunk_len == 0 {
            break;
        }
        if out.len() + chunk_len > 2 * 1024 * 1024 {
            return Err("UPnP response body exceeded 2 MB limit".to_string());
        }
        let mut buf = vec![0u8; chunk_len];
        reader
            .read_exact(&mut buf)
            .map_err(|e| format!("Failed to read chunk data: {e}"))?;
        out.extend_from_slice(&buf);
        let mut crlf = String::new();
        let _ = reader.read_line(&mut crlf);
    }
    Ok(out)
}
