use crate::commands::cast::http_client::{http_get, ParsedUrl};
use crate::commands::cast::media_server::{parse_byte_range, CastMediaServer};
use crate::commands::cast::soap::{
    build_didl_metadata, extract_xml_tag, format_upnp_time, parse_upnp_time,
};
use crate::commands::cast::ssdp::{
    normalize_manual_location, parse_device_description, parse_ssdp_location,
};
use std::io::{Read, Write};
use std::net::TcpStream;
use std::time::Duration;

#[test]
fn test_url_parse_and_resolve_relative() {
    let base = ParsedUrl::parse("http://192.168.1.50:49152/upnp/desc.xml").unwrap();
    assert_eq!(base.host, "192.168.1.50");
    assert_eq!(base.port, 49152);
    assert_eq!(
        base.resolve_relative("/AVTransport/control"),
        "http://192.168.1.50:49152/AVTransport/control"
    );
    assert_eq!(
        base.resolve_relative("control/avt"),
        "http://192.168.1.50:49152/upnp/control/avt"
    );
    assert_eq!(
        base.resolve_relative("http://192.168.1.50:8080/x"),
        "http://192.168.1.50:8080/x"
    );
}

#[test]
fn test_parse_ssdp_and_device_description() {
    let ssdp_packet = "HTTP/1.1 200 OK\r\nST: urn:schemas-upnp-org:device:MediaRenderer:1\r\nLOCATION: http://192.168.1.88:1400/xml/device.xml\r\nUSN: uuid:tv-123\r\n\r\n";
    assert_eq!(
        parse_ssdp_location(ssdp_packet).as_deref(),
        Some("http://192.168.1.88:1400/xml/device.xml")
    );

    let xml = r#"<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <friendlyName>Living Room Mi TV &amp; Sound</friendlyName>
    <UDN>uuid:mi-tv-001</UDN>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>/upnp/control/AVTransport1</controlURL>
      </service>
      <service>
        <serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType>
        <controlURL>control/RenderingControl1</controlURL>
      </service>
    </serviceList>
  </device>
</root>"#;

    let dev = parse_device_description("http://192.168.1.88:1400/xml/device.xml", xml, false)
        .expect("valid description");
    assert_eq!(dev.id, "uuid:mi-tv-001");
    assert_eq!(dev.name, "Living Room Mi TV & Sound");
    assert_eq!(dev.host, "192.168.1.88");
    assert_eq!(
        dev.av_transport_url,
        "http://192.168.1.88:1400/upnp/control/AVTransport1"
    );
    assert_eq!(
        dev.rendering_control_url.as_deref(),
        Some("http://192.168.1.88:1400/xml/control/RenderingControl1")
    );
}

#[test]
fn test_manual_location_normalization() {
    assert_eq!(
        normalize_manual_location("192.168.1.20:49152/desc.xml").unwrap(),
        "http://192.168.1.20:49152/desc.xml"
    );
    assert!(normalize_manual_location("https://192.168.1.20/desc.xml").is_err());
    assert!(normalize_manual_location("   ").is_err());
}

#[test]
fn test_upnp_time_and_didl_metadata() {
    assert_eq!(format_upnp_time(3665.9), "01:01:05");
    assert_eq!(parse_upnp_time("01:01:05"), Some(3665.0));
    assert_eq!(parse_upnp_time("NOT_IMPLEMENTED"), None);

    let didl = build_didl_metadata(
        "A <Test> & Video",
        "http://192.168.1.10:5000/cast/abc/video.mp4",
        Some("http://192.168.1.10:5000/cast/abc/subtitles.srt"),
        Some(1024),
    );
    assert!(didl.contains("A &lt;Test&gt; &amp; Video"));
    assert!(didl.contains("sec:CaptionInfoEx"));
    assert!(didl.contains("pv:subtitleFileUri="));
    assert!(didl.contains("subtitles.srt"));
    assert_eq!(
        extract_xml_tag(r#"<u:Resp><RelTime>00:02:10</RelTime></u:Resp>"#, "RelTime").as_deref(),
        Some("00:02:10")
    );
}

#[test]
fn test_parse_byte_range() {
    assert_eq!(parse_byte_range("bytes=0-9", 100), Some((0, 9)));
    assert_eq!(parse_byte_range("bytes=50-", 100), Some((50, 99)));
    assert_eq!(parse_byte_range("bytes=-10", 100), Some((90, 99)));
    assert_eq!(parse_byte_range("bytes=100-120", 100), None);
}

#[test]
fn test_ephemeral_media_server_range_srt_and_revocation() {
    let dir = std::env::temp_dir().join(format!("ear-cast-test-{}", std::process::id()));
    let _ = std::fs::create_dir_all(&dir);
    let video_file = dir.join("sample.mp4");
    let captions_file = dir.join("captions.json");
    std::fs::write(&video_file, b"0123456789ABCDEF").unwrap();
    std::fs::write(
        &captions_file,
        r#"{"cues":[{"startMs":1000,"endMs":3500,"text":"Hello TV"}]}"#,
    )
    .unwrap();

    let server = CastMediaServer::start("127.0.0.1".to_string()).expect("server starts");
    let (media_url, sub_url, size) = server
        .set_media(&video_file, Some(&captions_file))
        .expect("set media");
    assert_eq!(size, 16);
    let sub_url = sub_url.expect("subtitle url");

    // Full GET for subtitles
    let srt_resp = http_get(&sub_url, Duration::from_secs(2)).expect("fetch srt");
    assert_eq!(srt_resp.status, 200);
    assert!(srt_resp.body.contains("00:00:01,000 --> 00:00:03,500"));
    assert!(srt_resp.body.contains("Hello TV"));

    // Byte-Range GET for video
    let parsed = ParsedUrl::parse(&media_url).unwrap();
    let mut stream = TcpStream::connect((parsed.host.as_str(), parsed.port)).unwrap();
    let req = format!(
        "GET {} HTTP/1.1\r\nHost: {}\r\nRange: bytes=4-9\r\nConnection: close\r\n\r\n",
        parsed.path,
        parsed.authority()
    );
    stream.write_all(req.as_bytes()).unwrap();
    let mut raw = String::new();
    stream.read_to_string(&mut raw).unwrap();
    assert!(raw.starts_with("HTTP/1.1 206 Partial Content"));
    assert!(raw.contains("Content-Range: bytes 4-9/16"));
    assert!(raw.ends_with("456789"));

    // Stopping clears token immediately -> 404
    server.clear();
    let revoked = http_get(&media_url, Duration::from_secs(2)).expect("fetch revoked");
    assert_eq!(revoked.status, 404);

    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn test_media_server_streams_large_file_under_backpressure() {
    let dir = std::env::temp_dir().join(format!("ear-cast-large-{}", std::process::id()));
    let _ = std::fs::create_dir_all(&dir);
    let video_file = dir.join("large.mp4");

    // 4 MiB exceeds kernel TCP send+recv buffers on macOS/Linux, exercising
    // blocking backpressure and write-timeout retries while the session stays active.
    let payload: Vec<u8> = (0..(4 * 1024 * 1024)).map(|i| (i % 251) as u8).collect();
    std::fs::write(&video_file, &payload).unwrap();

    let server =
        CastMediaServer::start_with_write_timeout("127.0.0.1".to_string(), Duration::from_millis(100))
            .expect("server starts");
    let (media_url, _, size) = server.set_media(&video_file, None).expect("set media");
    assert_eq!(size as usize, payload.len());

    let parsed = ParsedUrl::parse(&media_url).unwrap();
    let mut stream = TcpStream::connect((parsed.host.as_str(), parsed.port)).unwrap();
    stream
        .set_read_timeout(Some(Duration::from_secs(5)))
        .unwrap();

    // Delay sending the request line to verify accepted sockets are blocking on read too.
    std::thread::sleep(Duration::from_millis(50));
    let req = format!(
        "GET {} HTTP/1.1\r\nHost: {}\r\nConnection: close\r\n\r\n",
        parsed.path,
        parsed.authority()
    );
    stream.write_all(req.as_bytes()).unwrap();

    // Simulate a paused TV that stops draining for longer than the server write timeout.
    let mut initial = [0u8; 4096];
    let first_n = stream.read(&mut initial).unwrap();
    assert!(first_n > 0);
    std::thread::sleep(Duration::from_millis(250));

    let mut raw = Vec::with_capacity(payload.len() + 512);
    raw.extend_from_slice(&initial[..first_n]);
    stream.read_to_end(&mut raw).unwrap();

    let header_end = raw
        .windows(4)
        .position(|w| w == b"\r\n\r\n")
        .expect("HTTP header separator");
    let headers = String::from_utf8_lossy(&raw[..header_end]);
    assert!(headers.starts_with("HTTP/1.1 200 OK"));
    let body = &raw[header_end + 4..];
    assert_eq!(body.len(), payload.len());
    assert_eq!(body, payload.as_slice());

    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn test_media_server_aborts_stalled_stream_when_cleared() {
    let dir = std::env::temp_dir().join(format!("ear-cast-abort-{}", std::process::id()));
    let _ = std::fs::create_dir_all(&dir);
    let video_file = dir.join("stalled.mp4");

    // 24 MiB exceeds loopback auto-tuned TCP buffers so the server is guaranteed to
    // remain mid-stream when `server.clear()` is called.
    let payload = vec![0xABu8; 24 * 1024 * 1024];
    std::fs::write(&video_file, &payload).unwrap();

    let server =
        CastMediaServer::start_with_write_timeout("127.0.0.1".to_string(), Duration::from_millis(100))
            .expect("server starts");
    let (media_url, _, _) = server.set_media(&video_file, None).expect("set media");

    let parsed = ParsedUrl::parse(&media_url).unwrap();
    let mut stream = TcpStream::connect((parsed.host.as_str(), parsed.port)).unwrap();
    stream
        .set_read_timeout(Some(Duration::from_secs(3)))
        .unwrap();
    let req = format!(
        "GET {} HTTP/1.1\r\nHost: {}\r\nConnection: close\r\n\r\n",
        parsed.path,
        parsed.authority()
    );
    stream.write_all(req.as_bytes()).unwrap();

    // Read just enough to confirm the response started, then pause until server.clear().
    let mut head = [0u8; 256];
    let n = stream.read(&mut head).unwrap();
    assert!(n > 0);
    std::thread::sleep(Duration::from_millis(150));
    server.clear();

    // Server should wake up on write timeout, see the cleared slot, and close the stream early.
    let mut rest = Vec::new();
    stream.read_to_end(&mut rest).unwrap();
    assert!(
        n + rest.len() < payload.len(),
        "expected stream to abort before sending full payload, got {} bytes",
        n + rest.len()
    );

    let _ = std::fs::remove_dir_all(&dir);
}
