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
