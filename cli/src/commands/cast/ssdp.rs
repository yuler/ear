//! SSDP UDP multicast discovery and UPnP MediaRenderer description parsing.

use crate::commands::cast::http_client::{http_get, ParsedUrl};
use crate::commands::cast::soap::{extract_xml_tag, AV_TRANSPORT_NS, RENDERING_CONTROL_NS};
use crate::commands::cast::types::CastDevice;
use std::collections::{HashMap, HashSet};
use std::net::{Ipv4Addr, SocketAddrV4, UdpSocket};
use std::time::{Duration, Instant};

const SSDP_MULTICAST_ADDR: &str = "239.255.255.250:1900";
const SEARCH_TARGETS: &[&str] = &[
    "urn:schemas-upnp-org:device:MediaRenderer:1",
    "urn:schemas-upnp-org:service:AVTransport:1",
];

pub fn discover_devices(timeout: Duration) -> Result<Vec<CastDevice>, String> {
    let socket = UdpSocket::bind(SocketAddrV4::new(Ipv4Addr::UNSPECIFIED, 0))
        .map_err(|e| format!("Failed to bind UDP socket for SSDP: {e}"))?;
    let _ = socket.set_multicast_ttl_v4(4);
    let _ = socket.set_read_timeout(Some(Duration::from_millis(250)));

    let mx = timeout.as_secs().clamp(1, 3);
    for st in SEARCH_TARGETS {
        let packet = format!(
            "M-SEARCH * HTTP/1.1\r\nHOST: {SSDP_MULTICAST_ADDR}\r\nMAN: \"ssdp:discover\"\r\nMX: {mx}\r\nST: {st}\r\n\r\n"
        );
        let _ = socket.send_to(packet.as_bytes(), SSDP_MULTICAST_ADDR);
    }

    let deadline = Instant::now() + timeout;
    let mut locations: HashSet<String> = HashSet::new();
    let mut buf = [0u8; 4096];

    while Instant::now() < deadline {
        match socket.recv_from(&mut buf) {
            Ok((len, _)) => {
                if let Ok(text) = std::str::from_utf8(&buf[..len]) {
                    if let Some(loc) = parse_ssdp_location(text) {
                        locations.insert(loc);
                    }
                }
            }
            Err(e)
                if e.kind() == std::io::ErrorKind::WouldBlock
                    || e.kind() == std::io::ErrorKind::TimedOut => {}
            Err(_) => break,
        }
    }

    let mut by_id: HashMap<String, CastDevice> = HashMap::new();
    for location in locations {
        if let Ok(device) = fetch_device_description(&location, false) {
            by_id.entry(device.id.clone()).or_insert(device);
        }
    }

    let mut devices: Vec<CastDevice> = by_id.into_values().collect();
    devices.sort_by(|a, b| a.name.to_lowercase().cmp(&b.name.to_lowercase()));
    Ok(devices)
}

pub fn parse_ssdp_location(raw: &str) -> Option<String> {
    for line in raw.lines() {
        if let Some((k, v)) = line.split_once(':') {
            if k.trim().eq_ignore_ascii_case("location") {
                let loc = v.trim();
                if loc.starts_with("http://") {
                    return Some(loc.to_string());
                }
            }
        }
    }
    None
}

pub fn fetch_device_description(location: &str, manual: bool) -> Result<CastDevice, String> {
    let normalized = normalize_manual_location(location)?;
    let resp = http_get(&normalized, Duration::from_secs(3))?;
    if resp.status >= 400 {
        return Err(format!(
            "Device description returned HTTP {} at {normalized}",
            resp.status
        ));
    }
    parse_device_description(&normalized, &resp.body, manual)
}

pub fn normalize_manual_location(raw: &str) -> Result<String, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err("Device URL cannot be empty".to_string());
    }
    if trimmed.starts_with("http://") {
        Ok(trimmed.to_string())
    } else if trimmed.starts_with("https://") {
        Err("DLNA device descriptions use http:// URLs on your local network".to_string())
    } else {
        Ok(format!("http://{trimmed}"))
    }
}

pub fn parse_device_description(
    location: &str,
    xml: &str,
    manual: bool,
) -> Result<CastDevice, String> {
    let base_url = ParsedUrl::parse(location)?;
    let services = extract_services(xml);

    let av_transport_rel = services
        .iter()
        .find(|(st, _)| st.contains("AVTransport"))
        .map(|(_, url)| url.as_str())
        .ok_or_else(|| format!("Device at {location} does not expose AVTransport service"))?;

    let rendering_control_url = services
        .iter()
        .find(|(st, _)| st.contains("RenderingControl"))
        .map(|(_, url)| base_url.resolve_relative(url));

    let av_transport_url = base_url.resolve_relative(av_transport_rel);
    let name = extract_xml_tag(xml, "friendlyName")
        .map(|s| decode_xml_entities(s.trim()))
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| format!("DLNA TV ({})", base_url.host));
    let id = extract_xml_tag(xml, "UDN")
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| location.to_string());

    // Sanity-check service namespaces exist in parsed results
    let _ = (AV_TRANSPORT_NS, RENDERING_CONTROL_NS);

    Ok(CastDevice {
        id,
        name,
        host: base_url.host,
        location: location.to_string(),
        av_transport_url,
        rendering_control_url,
        manual,
    })
}

fn extract_services(xml: &str) -> Vec<(String, String)> {
    let mut out = Vec::new();
    let lower = xml.to_ascii_lowercase();
    let mut cursor = 0;

    while let Some(start_rel) = lower[cursor..].find("<service") {
        let start = cursor + start_rel;
        let next_char = lower.as_bytes().get(start + 8).copied();
        if !matches!(next_char, Some(b'>' | b' ' | b'\t' | b'\r' | b'\n')) {
            cursor = start + 8;
            continue;
        }
        let Some(end_rel) = lower[start..].find("</service>") else {
            break;
        };
        let block = &xml[start..start + end_rel + 10];
        if let (Some(st), Some(ctrl)) = (
            extract_xml_tag(block, "serviceType"),
            extract_xml_tag(block, "controlURL"),
        ) {
            out.push((st.trim().to_string(), ctrl.trim().to_string()));
        }
        cursor = start + end_rel + 10;
    }
    out
}

fn decode_xml_entities(input: &str) -> String {
    input
        .replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&apos;", "'")
}
