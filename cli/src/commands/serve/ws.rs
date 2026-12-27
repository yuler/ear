//! Minimal pure-stdlib RFC 6455 WebSocket handshake and framing (FIPS 180-4 SHA-1 + Base64).

use std::io::{self, Read, Write};
use std::net::TcpStream;

pub const WS_GUID: &str = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
pub const MAX_WS_PAYLOAD_BYTES: usize = 64 * 1024;

pub const OPCODE_CONTINUATION: u8 = 0x0;
pub const OPCODE_TEXT: u8 = 0x1;
pub const OPCODE_CLOSE: u8 = 0x8;
pub const OPCODE_PING: u8 = 0x9;
pub const OPCODE_PONG: u8 = 0xA;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum WsFrame {
    Text(String),
    Ping(Vec<u8>),
    Pong(Vec<u8>),
    Close,
}

#[derive(Debug)]
pub enum WsReadError {
    Eof,
    Timeout,
    PayloadTooLarge,
    InvalidUtf8,
    Protocol,
    Io(io::Error),
}

// ---------------------------------------------------------------------------
// FIPS 180-4 SHA-1 (used exclusively for RFC 6455 Sec-WebSocket-Accept)
// ---------------------------------------------------------------------------

pub fn sha1_raw(data: &[u8]) -> [u8; 20] {
    let mut h0: u32 = 0x6745_2301;
    let mut h1: u32 = 0xEFCD_AB89;
    let mut h2: u32 = 0x98BA_DCFE;
    let mut h3: u32 = 0x1032_5476;
    let mut h4: u32 = 0xC3D2_E1F0;

    let bit_len = (data.len() as u64).wrapping_mul(8);
    let mut msg = Vec::with_capacity(data.len() + 72);
    msg.extend_from_slice(data);
    msg.push(0x80);
    while (msg.len() % 64) != 56 {
        msg.push(0);
    }
    msg.extend_from_slice(&bit_len.to_be_bytes());

    for chunk in msg.chunks_exact(64) {
        let mut w = [0u32; 80];
        for i in 0..16 {
            w[i] = u32::from_be_bytes([
                chunk[i * 4],
                chunk[i * 4 + 1],
                chunk[i * 4 + 2],
                chunk[i * 4 + 3],
            ]);
        }
        for i in 16..80 {
            w[i] = (w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16]).rotate_left(1);
        }

        let mut a = h0;
        let mut b = h1;
        let mut c = h2;
        let mut d = h3;
        let mut e = h4;

        for (i, &word) in w.iter().enumerate() {
            let (f, k) = match i {
                0..=19 => ((b & c) | ((!b) & d), 0x5A82_7999u32),
                20..=39 => (b ^ c ^ d, 0x6ED9_EBA1u32),
                40..=59 => ((b & c) | (b & d) | (c & d), 0x8F1B_BCDC_u32),
                _ => (b ^ c ^ d, 0xCA62_C1D6u32),
            };
            let temp = a
                .rotate_left(5)
                .wrapping_add(f)
                .wrapping_add(e)
                .wrapping_add(k)
                .wrapping_add(word);
            e = d;
            d = c;
            c = b.rotate_left(30);
            b = a;
            a = temp;
        }

        h0 = h0.wrapping_add(a);
        h1 = h1.wrapping_add(b);
        h2 = h2.wrapping_add(c);
        h3 = h3.wrapping_add(d);
        h4 = h4.wrapping_add(e);
    }

    let mut out = [0u8; 20];
    out[0..4].copy_from_slice(&h0.to_be_bytes());
    out[4..8].copy_from_slice(&h1.to_be_bytes());
    out[8..12].copy_from_slice(&h2.to_be_bytes());
    out[12..16].copy_from_slice(&h3.to_be_bytes());
    out[16..20].copy_from_slice(&h4.to_be_bytes());
    out
}

// ---------------------------------------------------------------------------
// RFC 4648 standard Base64 encoder
// ---------------------------------------------------------------------------

pub fn base64_encode(input: &[u8]) -> String {
    const ALPHA: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(((input.len() + 2) / 3) * 4);
    for chunk in input.chunks(3) {
        match chunk.len() {
            3 => {
                let b0 = chunk[0];
                let b1 = chunk[1];
                let b2 = chunk[2];
                out.push(ALPHA[(b0 >> 2) as usize] as char);
                out.push(ALPHA[(((b0 & 0x03) << 4) | (b1 >> 4)) as usize] as char);
                out.push(ALPHA[(((b1 & 0x0f) << 2) | (b2 >> 6)) as usize] as char);
                out.push(ALPHA[(b2 & 0x3f) as usize] as char);
            }
            2 => {
                let b0 = chunk[0];
                let b1 = chunk[1];
                out.push(ALPHA[(b0 >> 2) as usize] as char);
                out.push(ALPHA[(((b0 & 0x03) << 4) | (b1 >> 4)) as usize] as char);
                out.push(ALPHA[((b1 & 0x0f) << 2) as usize] as char);
                out.push('=');
            }
            1 => {
                let b0 = chunk[0];
                out.push(ALPHA[(b0 >> 2) as usize] as char);
                out.push(ALPHA[((b0 & 0x03) << 4) as usize] as char);
                out.push('=');
                out.push('=');
            }
            _ => {}
        }
    }
    out
}

/// Compute RFC 6455 §1.3 `Sec-WebSocket-Accept` value from a client's `Sec-WebSocket-Key`.
pub fn compute_accept_key(sec_websocket_key: &str) -> String {
    let mut combined = String::with_capacity(sec_websocket_key.len() + WS_GUID.len());
    combined.push_str(sec_websocket_key.trim());
    combined.push_str(WS_GUID);
    base64_encode(&sha1_raw(combined.as_bytes()))
}

pub fn write_handshake_response(stream: &mut TcpStream, accept_key: &str) -> io::Result<()> {
    let resp = format!(
        "HTTP/1.1 101 Switching Protocols\r\n\
         Upgrade: websocket\r\n\
         Connection: Upgrade\r\n\
         Sec-WebSocket-Accept: {accept_key}\r\n\r\n"
    );
    stream.write_all(resp.as_bytes())?;
    stream.flush()
}

// ---------------------------------------------------------------------------
// RFC 6455 frame reader & writer
// ---------------------------------------------------------------------------

fn map_read_err(err: io::Error) -> WsReadError {
    match err.kind() {
        io::ErrorKind::UnexpectedEof
        | io::ErrorKind::ConnectionReset
        | io::ErrorKind::ConnectionAborted
        | io::ErrorKind::BrokenPipe => WsReadError::Eof,
        io::ErrorKind::WouldBlock | io::ErrorKind::TimedOut => WsReadError::Timeout,
        _ => WsReadError::Io(err),
    }
}

fn read_single_raw_frame<R: Read>(reader: &mut R) -> Result<(bool, u8, Vec<u8>), WsReadError> {
    let mut header = [0u8; 2];
    reader.read_exact(&mut header).map_err(map_read_err)?;

    let fin = (header[0] & 0x80) != 0;
    let rsv = header[0] & 0x70;
    if rsv != 0 {
        return Err(WsReadError::Protocol);
    }
    let opcode = header[0] & 0x0f;
    let masked = (header[1] & 0x80) != 0;
    let len7 = (header[1] & 0x7f) as usize;

    let payload_len = match len7 {
        0..=125 => len7,
        126 => {
            let mut ext = [0u8; 2];
            reader.read_exact(&mut ext).map_err(map_read_err)?;
            u16::from_be_bytes(ext) as usize
        }
        127 => {
            let mut ext = [0u8; 8];
            reader.read_exact(&mut ext).map_err(map_read_err)?;
            let len64 = u64::from_be_bytes(ext);
            if len64 > MAX_WS_PAYLOAD_BYTES as u64 {
                return Err(WsReadError::PayloadTooLarge);
            }
            len64 as usize
        }
        _ => return Err(WsReadError::Protocol),
    };

    if payload_len > MAX_WS_PAYLOAD_BYTES {
        return Err(WsReadError::PayloadTooLarge);
    }

    let mask_key = if masked {
        let mut key = [0u8; 4];
        reader.read_exact(&mut key).map_err(map_read_err)?;
        Some(key)
    } else {
        None
    };

    let mut payload = vec![0u8; payload_len];
    if payload_len > 0 {
        reader.read_exact(&mut payload).map_err(map_read_err)?;
    }

    if let Some(key) = mask_key {
        for (i, byte) in payload.iter_mut().enumerate() {
            *byte ^= key[i % 4];
        }
    }

    Ok((fin, opcode, payload))
}

pub fn read_frame<R: Read>(reader: &mut R) -> Result<WsFrame, WsReadError> {
    let (fin, opcode, mut payload) = read_single_raw_frame(reader)?;
    match opcode {
        OPCODE_CLOSE => Ok(WsFrame::Close),
        OPCODE_PING => Ok(WsFrame::Ping(payload)),
        OPCODE_PONG => Ok(WsFrame::Pong(payload)),
        OPCODE_TEXT => {
            let mut is_fin = fin;
            while !is_fin {
                let (next_fin, next_op, chunk) = read_single_raw_frame(reader)?;
                if next_op != OPCODE_CONTINUATION {
                    return Err(WsReadError::Protocol);
                }
                if payload.len().saturating_add(chunk.len()) > MAX_WS_PAYLOAD_BYTES {
                    return Err(WsReadError::PayloadTooLarge);
                }
                payload.extend_from_slice(&chunk);
                is_fin = next_fin;
            }
            let text = String::from_utf8(payload).map_err(|_| WsReadError::InvalidUtf8)?;
            Ok(WsFrame::Text(text))
        }
        _ => Err(WsReadError::Protocol),
    }
}

fn write_unmasked_frame<W: Write>(writer: &mut W, opcode: u8, payload: &[u8]) -> io::Result<()> {
    let mut frame = Vec::with_capacity(10 + payload.len());
    frame.push(0x80 | (opcode & 0x0f));
    if payload.len() < 126 {
        frame.push(payload.len() as u8);
    } else if payload.len() <= u16::MAX as usize {
        frame.push(126);
        frame.extend_from_slice(&(payload.len() as u16).to_be_bytes());
    } else {
        frame.push(127);
        frame.extend_from_slice(&(payload.len() as u64).to_be_bytes());
    }
    frame.extend_from_slice(payload);
    writer.write_all(&frame)?;
    writer.flush()
}

pub fn write_text_frame<W: Write>(writer: &mut W, text: &str) -> io::Result<()> {
    write_unmasked_frame(writer, OPCODE_TEXT, text.as_bytes())
}

pub fn write_pong_frame<W: Write>(writer: &mut W, payload: &[u8]) -> io::Result<()> {
    write_unmasked_frame(writer, OPCODE_PONG, payload)
}

pub fn write_close_frame<W: Write>(writer: &mut W) -> io::Result<()> {
    write_unmasked_frame(writer, OPCODE_CLOSE, &[])
}

/// Write a client-masked frame (RFC 6455 §5.3), used by tests and client helpers.
pub fn write_masked_frame<W: Write>(
    writer: &mut W,
    opcode: u8,
    payload: &[u8],
    mask_key: [u8; 4],
) -> io::Result<()> {
    let mut frame = Vec::with_capacity(14 + payload.len());
    frame.push(0x80 | (opcode & 0x0f));
    if payload.len() < 126 {
        frame.push(0x80 | (payload.len() as u8));
    } else if payload.len() <= u16::MAX as usize {
        frame.push(0x80 | 126);
        frame.extend_from_slice(&(payload.len() as u16).to_be_bytes());
    } else {
        frame.push(0x80 | 127);
        frame.extend_from_slice(&(payload.len() as u64).to_be_bytes());
    }
    frame.extend_from_slice(&mask_key);
    for (i, &b) in payload.iter().enumerate() {
        frame.push(b ^ mask_key[i % 4]);
    }
    writer.write_all(&frame)?;
    writer.flush()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[test]
    fn rfc6455_section_1_3_accept_key_vector() {
        assert_eq!(
            compute_accept_key("dGhlIHNhbXBsZSBub25jZQ=="),
            "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="
        );
    }

    #[test]
    fn masked_text_frame_round_trip_small_and_16bit() {
        let small = "hello remote control";
        let mut buf = Vec::new();
        write_masked_frame(&mut buf, OPCODE_TEXT, small.as_bytes(), [0x37, 0xfa, 0x21, 0x3d])
            .unwrap();
        let mut cur = Cursor::new(buf);
        assert_eq!(read_frame(&mut cur).unwrap(), WsFrame::Text(small.to_string()));

        // 16-bit extended length (>125 bytes)
        let medium = "x".repeat(300);
        let mut buf2 = Vec::new();
        write_masked_frame(&mut buf2, OPCODE_TEXT, medium.as_bytes(), [0xde, 0xad, 0xbe, 0xef])
            .unwrap();
        let mut cur2 = Cursor::new(buf2);
        assert_eq!(read_frame(&mut cur2).unwrap(), WsFrame::Text(medium));
    }

    #[test]
    fn control_frames_and_oversized_rejection() {
        let mut buf = Vec::new();
        write_masked_frame(&mut buf, OPCODE_PING, b"ping-1", [1, 2, 3, 4]).unwrap();
        write_pong_frame(&mut buf, b"pong-1").unwrap();
        write_close_frame(&mut buf).unwrap();
        let mut cur = Cursor::new(buf);
        assert_eq!(read_frame(&mut cur).unwrap(), WsFrame::Ping(b"ping-1".to_vec()));
        assert_eq!(read_frame(&mut cur).unwrap(), WsFrame::Pong(b"pong-1".to_vec()));
        assert_eq!(read_frame(&mut cur).unwrap(), WsFrame::Close);

        // Payload exceeding 64 KiB must be rejected.
        let mut big = Vec::new();
        big.push(0x80 | OPCODE_TEXT);
        big.push(127);
        big.extend_from_slice(&((MAX_WS_PAYLOAD_BYTES as u64) + 1).to_be_bytes());
        let mut cur_big = Cursor::new(big);
        assert!(matches!(
            read_frame(&mut cur_big),
            Err(WsReadError::PayloadTooLarge)
        ));
    }
}
