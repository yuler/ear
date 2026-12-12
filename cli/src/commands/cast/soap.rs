//! UPnP AVTransport:1 and RenderingControl:1 SOAP builders and parsers.

use crate::commands::cast::http_client::http_post_soap;
use crate::commands::cast::types::CastTransportState;
use std::time::Duration;

pub const AV_TRANSPORT_NS: &str = "urn:schemas-upnp-org:service:AVTransport:1";
pub const RENDERING_CONTROL_NS: &str = "urn:schemas-upnp-org:service:RenderingControl:1";
const SOAP_TIMEOUT: Duration = Duration::from_secs(4);

#[derive(Clone, Debug, Default)]
pub struct PositionInfo {
    pub position_sec: f64,
    pub duration_sec: f64,
}

pub fn xml_escape(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&apos;"),
            _ => out.push(ch),
        }
    }
    out
}

pub fn build_didl_metadata(
    title: &str,
    media_url: &str,
    subtitle_url: Option<&str>,
    size_bytes: Option<u64>,
) -> String {
    let safe_title = xml_escape(title);
    let safe_media = xml_escape(media_url);
    let size_attr = size_bytes
        .map(|s| format!(r#" size="{s}""#))
        .unwrap_or_default();

    let (sub_attrs, sub_tags) = match subtitle_url {
        Some(sub) => {
            let safe_sub = xml_escape(sub);
            (
                format!(
                    r#" xmlns:sec="http://www.sec.co.kr/" xmlns:pv="http://www.pv.com/pvns/" pv:subtitleFileUri="{safe_sub}" pv:subtitleFileType="SRT""#
                ),
                format!(
                    r#"<res protocolInfo="http-get:*:text/srt:*">{safe_sub}</res><sec:CaptionInfoEx sec:type="srt">{safe_sub}</sec:CaptionInfoEx>"#
                ),
            )
        }
        None => (String::new(), String::new()),
    };

    format!(
        r#"<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/"{sub_attrs}><item id="0" parentID="-1" restricted="1"><dc:title>{safe_title}</dc:title><upnp:class>object.item.videoItem</upnp:class><res protocolInfo="http-get:*:video/mp4:DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000"{size_attr}>{safe_media}</res>{sub_tags}</item></DIDL-Lite>"#
    )
}

fn soap_envelope(service_ns: &str, action: &str, inner_xml: &str) -> String {
    format!(
        r#"<?xml version="1.0" encoding="utf-8"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:{action} xmlns:u="{service_ns}">{inner_xml}</u:{action}></s:Body></s:Envelope>"#
    )
}

fn call_soap(control_url: &str, service_ns: &str, action: &str, inner_xml: &str) -> Result<String, String> {
    let envelope = soap_envelope(service_ns, action, inner_xml);
    let soap_action = format!("{service_ns}#{action}");
    let resp = http_post_soap(control_url, &soap_action, &envelope, SOAP_TIMEOUT)?;
    if resp.status >= 400 {
        let detail = extract_xml_tag(&resp.body, "errorDescription")
            .or_else(|| extract_xml_tag(&resp.body, "faultstring"))
            .unwrap_or_else(|| format!("HTTP {}", resp.status));
        return Err(format!("DLNA {action} failed: {detail}"));
    }
    Ok(resp.body)
}

pub fn set_av_transport_uri(
    control_url: &str,
    media_url: &str,
    title: &str,
    subtitle_url: Option<&str>,
    size_bytes: Option<u64>,
) -> Result<(), String> {
    let didl = build_didl_metadata(title, media_url, subtitle_url, size_bytes);
    let inner = format!(
        "<InstanceID>0</InstanceID><CurrentURI>{}</CurrentURI><CurrentURIMetaData>{}</CurrentURIMetaData>",
        xml_escape(media_url),
        xml_escape(&didl)
    );
    call_soap(control_url, AV_TRANSPORT_NS, "SetAVTransportURI", &inner).map(|_| ())
}

pub fn play(control_url: &str) -> Result<(), String> {
    call_soap(
        control_url,
        AV_TRANSPORT_NS,
        "Play",
        "<InstanceID>0</InstanceID><Speed>1</Speed>",
    )
    .map(|_| ())
}

pub fn pause(control_url: &str) -> Result<(), String> {
    call_soap(control_url, AV_TRANSPORT_NS, "Pause", "<InstanceID>0</InstanceID>").map(|_| ())
}

pub fn stop(control_url: &str) -> Result<(), String> {
    call_soap(control_url, AV_TRANSPORT_NS, "Stop", "<InstanceID>0</InstanceID>").map(|_| ())
}

pub fn seek(control_url: &str, seconds: f64) -> Result<(), String> {
    let target = format_upnp_time(seconds);
    let inner = format!(
        "<InstanceID>0</InstanceID><Unit>REL_TIME</Unit><Target>{target}</Target>"
    );
    call_soap(control_url, AV_TRANSPORT_NS, "Seek", &inner).map(|_| ())
}

pub fn get_position_info(control_url: &str) -> Result<PositionInfo, String> {
    let body = call_soap(
        control_url,
        AV_TRANSPORT_NS,
        "GetPositionInfo",
        "<InstanceID>0</InstanceID>",
    )?;
    let position_sec = extract_xml_tag(&body, "RelTime")
        .and_then(|s| parse_upnp_time(&s))
        .unwrap_or(0.0);
    let duration_sec = extract_xml_tag(&body, "TrackDuration")
        .and_then(|s| parse_upnp_time(&s))
        .unwrap_or(0.0);
    Ok(PositionInfo {
        position_sec,
        duration_sec,
    })
}

pub fn get_transport_state(control_url: &str) -> Result<CastTransportState, String> {
    let body = call_soap(
        control_url,
        AV_TRANSPORT_NS,
        "GetTransportInfo",
        "<InstanceID>0</InstanceID>",
    )?;
    let state = match extract_xml_tag(&body, "CurrentTransportState")
        .unwrap_or_default()
        .trim()
        .to_ascii_uppercase()
        .as_str()
    {
        "PLAYING" => CastTransportState::Playing,
        "PAUSED_PLAYBACK" | "PAUSED_RECORDING" => CastTransportState::Paused,
        "TRANSITIONING" => CastTransportState::Transitioning,
        "STOPPED" | "NO_MEDIA_PRESENT" => CastTransportState::Stopped,
        _ => CastTransportState::Idle,
    };
    Ok(state)
}

pub fn get_volume(control_url: &str) -> Result<u8, String> {
    let body = call_soap(
        control_url,
        RENDERING_CONTROL_NS,
        "GetVolume",
        "<InstanceID>0</InstanceID><Channel>Master</Channel>",
    )?;
    let vol = extract_xml_tag(&body, "CurrentVolume")
        .and_then(|v| v.trim().parse::<u16>().ok())
        .unwrap_or(50)
        .min(100) as u8;
    Ok(vol)
}

pub fn set_volume(control_url: &str, level: u8) -> Result<(), String> {
    let clamped = level.min(100);
    let inner = format!(
        "<InstanceID>0</InstanceID><Channel>Master</Channel><DesiredVolume>{clamped}</DesiredVolume>"
    );
    call_soap(control_url, RENDERING_CONTROL_NS, "SetVolume", &inner).map(|_| ())
}

pub fn get_mute(control_url: &str) -> Result<bool, String> {
    let body = call_soap(
        control_url,
        RENDERING_CONTROL_NS,
        "GetMute",
        "<InstanceID>0</InstanceID><Channel>Master</Channel>",
    )?;
    let raw = extract_xml_tag(&body, "CurrentMute").unwrap_or_default();
    let trimmed = raw.trim();
    Ok(trimmed == "1" || trimmed.eq_ignore_ascii_case("true"))
}

pub fn set_mute(control_url: &str, muted: bool) -> Result<(), String> {
    let val = if muted { "1" } else { "0" };
    let inner = format!(
        "<InstanceID>0</InstanceID><Channel>Master</Channel><DesiredMute>{val}</DesiredMute>"
    );
    call_soap(control_url, RENDERING_CONTROL_NS, "SetMute", &inner).map(|_| ())
}

pub fn format_upnp_time(seconds: f64) -> String {
    let total = seconds.max(0.0).floor() as u64;
    let h = total / 3600;
    let m = (total % 3600) / 60;
    let s = total % 60;
    format!("{h:02}:{m:02}:{s:02}")
}

pub fn parse_upnp_time(raw: &str) -> Option<f64> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed.eq_ignore_ascii_case("NOT_IMPLEMENTED") {
        return None;
    }
    let parts: Vec<&str> = trimmed.split(':').collect();
    if parts.len() != 3 {
        return None;
    }
    let h: f64 = parts[0].parse().ok()?;
    let m: f64 = parts[1].parse().ok()?;
    let s: f64 = parts[2].parse().ok()?;
    Some(h * 3600.0 + m * 60.0 + s)
}

/// Extract text inside the first matching XML tag (namespace-prefix insensitive).
pub fn extract_xml_tag(xml: &str, tag: &str) -> Option<String> {
    let lower = xml.to_ascii_lowercase();
    let needle = tag.to_ascii_lowercase();
    let mut search_from = 0;

    while let Some(open_rel) = lower[search_from..].find('<') {
        let open = search_from + open_rel;
        let after = &lower[open + 1..];
        let tag_end_rel = after.find('>')?;
        let header = after[..tag_end_rel].trim();
        if !header.starts_with('/') && !header.starts_with('!') && !header.starts_with('?') {
            let name_token = header
                .split(|c: char| c.is_whitespace() || c == '/')
                .next()
                .unwrap_or("");
            let local_name = name_token.rsplit(':').next().unwrap_or(name_token);
            if local_name == needle && !header.ends_with('/') {
                let content_start = open + 1 + tag_end_rel + 1;
                let close_needle = format!("</{}", name_token);
                if let Some(close_rel) = lower[content_start..].find(&close_needle) {
                    return Some(xml[content_start..content_start + close_rel].to_string());
                }
            }
        }
        search_from = open + 1 + tag_end_rel + 1;
    }
    None
}
