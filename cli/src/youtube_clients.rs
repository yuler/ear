use crate::types::CaptionTrackInfo;
use crate::youtube::{extract_player_response, extract_visitor_data, http_get_text, read_caption_tracks, WATCH_UA};
use serde_json::{json, Value};
use std::process::Command;

pub const VISIONOS_UA: &str = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15";
pub const IOS_UA: &str = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)";
pub const ANDROID_UA: &str = "com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip";

fn post_innertube_player(
    body: &Value,
    user_agent: &str,
    client_id: &str,
    client_version: &str,
    visitor_data: Option<&str>,
) -> Option<Value> {
    let mut cmd = Command::new("curl");
    cmd.args([
        "-sS",
        "-L",
        "--fail",
        "--max-time",
        "20",
        "-X",
        "POST",
        "https://www.youtube.com/youtubei/v1/player",
        "-H",
        "Content-Type: application/json",
        "-H",
        &format!("User-Agent: {user_agent}"),
        "-H",
        "Origin: https://www.youtube.com",
        "-H",
        &format!("X-YouTube-Client-Name: {client_id}"),
        "-H",
        &format!("X-YouTube-Client-Version: {client_version}"),
    ]);
    if let Some(visitor) = visitor_data {
        let clean: String = visitor.chars().filter(|&c| c != '\r' && c != '\n').collect();
        if !clean.is_empty() {
            cmd.arg("-H").arg(format!("X-Goog-Visitor-Id: {clean}"));
        }
    }
    cmd.arg("-d").arg(body.to_string());

    let out = cmd.output().ok()?;
    if !out.status.success() {
        return None;
    }
    let val: Value = serde_json::from_slice(&out.stdout).ok()?;
    let status = val
        .get("playabilityStatus")
        .and_then(|s| s.get("status"))
        .and_then(|s| s.as_str());
    if let Some(st) = status {
        if st != "OK" {
            return None;
        }
    }
    Some(val)
}

pub(crate) fn fetch_visionos_player(video_id: &str, visitor_data: Option<&str>) -> Option<Value> {
    let body = json!({
        "context": {
            "client": {
                "clientName": "VISIONOS",
                "clientVersion": "1.02",
                "deviceMake": "Apple",
                "deviceModel": "RealityDevice17,1",
                "userAgent": VISIONOS_UA,
                "osName": "visionOS",
                "osVersion": "26.5.23O471",
                "hl": "en",
                "timeZone": "UTC",
                "utcOffsetMinutes": 0
            }
        },
        "videoId": video_id,
        "playbackContext": {
            "contentPlaybackContext": {
                "html5Preference": "HTML5_PREF_WANTS"
            }
        },
        "contentCheckOk": true,
        "racyCheckOk": true
    });
    post_innertube_player(&body, VISIONOS_UA, "101", "1.02", visitor_data)
}

pub(crate) fn fetch_ios_player(video_id: &str, visitor_data: Option<&str>) -> Option<Value> {
    let body = json!({
        "context": {
            "client": {
                "clientName": "IOS",
                "clientVersion": "20.10.4",
                "deviceMake": "Apple",
                "deviceModel": "iPhone16,2",
                "userAgent": IOS_UA,
                "osName": "iPhone",
                "osVersion": "18.3.2.22D82",
                "hl": "en",
                "timeZone": "UTC",
                "utcOffsetMinutes": 0
            }
        },
        "videoId": video_id,
        "contentCheckOk": true,
        "racyCheckOk": true
    });
    post_innertube_player(&body, IOS_UA, "5", "20.10.4", visitor_data)
}

pub(crate) fn fetch_android_player(video_id: &str, visitor_data: Option<&str>) -> Option<Value> {
    let body = json!({
        "context": {
            "client": {
                "clientName": "ANDROID",
                "clientVersion": "20.10.38",
                "androidSdkVersion": 34,
                "userAgent": ANDROID_UA,
                "osName": "Android",
                "osVersion": "14",
                "hl": "en",
                "timeZone": "UTC",
                "utcOffsetMinutes": 0
            }
        },
        "videoId": video_id,
        "contentCheckOk": true,
        "racyCheckOk": true
    });
    post_innertube_player(&body, ANDROID_UA, "3", "20.10.38", visitor_data)
}

pub(crate) fn player_has_direct_streams(player: &Value) -> bool {
    let Some(streaming) = player.get("streamingData") else {
        return false;
    };
    let has_url = |key: &str| {
        streaming
            .get(key)
            .and_then(|v| v.as_array())
            .map(|arr| {
                arr.iter()
                    .any(|f| f.get("url").and_then(|u| u.as_str()).is_some_and(|u| !u.is_empty()))
            })
            .unwrap_or(false)
    };
    has_url("adaptiveFormats") || has_url("formats")
}

/// Aggregated player responses across YouTube clients (`VISIONOS` -> `watch` HTML -> `IOS` -> `ANDROID`).
pub(crate) struct PlayerBundle {
    pub vision: Option<Value>,
    pub watch: Option<Value>,
    pub fallback: Option<Value>,
}

impl PlayerBundle {
    pub fn fetch(video_id: &str) -> Self {
        let watch_url = format!("https://www.youtube.com/watch?v={video_id}");
        let mut visitor_data: Option<String> = None;
        let mut watch: Option<Value> = None;

        if let Ok(html) = http_get_text(&watch_url, WATCH_UA) {
            visitor_data = extract_visitor_data(&html);
            watch = extract_player_response(&html);
        }

        let vision = fetch_visionos_player(video_id, visitor_data.as_deref());
        let has_streams = vision.as_ref().is_some_and(player_has_direct_streams)
            || watch.as_ref().is_some_and(player_has_direct_streams);
        let has_captions = vision.as_ref().is_some_and(|p| !read_caption_tracks(p).is_empty())
            || watch.as_ref().is_some_and(|p| !read_caption_tracks(p).is_empty());

        let mut fallback: Option<Value> = None;
        if !has_streams || !has_captions {
            let ios = fetch_ios_player(video_id, visitor_data.as_deref());
            let ios_complete = ios.as_ref().is_some_and(|p| {
                (has_streams || player_has_direct_streams(p))
                    && (has_captions || !read_caption_tracks(p).is_empty())
            });
            if ios_complete {
                fallback = ios;
            } else {
                let android = fetch_android_player(video_id, visitor_data.as_deref());
                fallback = match (ios, android) {
                    (Some(i), Some(a)) => {
                        let a_better = (!player_has_direct_streams(&i) && player_has_direct_streams(&a))
                            || (read_caption_tracks(&i).is_empty() && !read_caption_tracks(&a).is_empty());
                        if a_better { Some(a) } else { Some(i) }
                    }
                    (Some(i), None) => Some(i),
                    (None, Some(a)) => Some(a),
                    (None, None) => None,
                };
            }
        }

        Self {
            vision,
            watch,
            fallback,
        }
    }

    pub fn has_any(&self) -> bool {
        self.vision.is_some() || self.watch.is_some() || self.fallback.is_some()
    }

    pub fn video_details(&self) -> Option<&Value> {
        self.vision
            .as_ref()
            .and_then(|p| p.get("videoDetails"))
            .or_else(|| self.fallback.as_ref().and_then(|p| p.get("videoDetails")))
            .or_else(|| self.watch.as_ref().and_then(|p| p.get("videoDetails")))
    }

    pub fn streaming_player(&self) -> Option<&Value> {
        for candidate in [&self.vision, &self.fallback, &self.watch] {
            if let Some(p) = candidate {
                if player_has_direct_streams(p) {
                    return Some(p);
                }
            }
        }
        self.vision
            .as_ref()
            .or(self.fallback.as_ref())
            .or(self.watch.as_ref())
    }

    pub fn caption_tracks(&self) -> Vec<CaptionTrackInfo> {
        for candidate in [&self.vision, &self.watch, &self.fallback] {
            if let Some(p) = candidate {
                let tracks = read_caption_tracks(p);
                if !tracks.is_empty() {
                    return tracks;
                }
            }
        }
        Vec::new()
    }

    pub fn caption_player(&self) -> Option<&Value> {
        for candidate in [&self.vision, &self.watch, &self.fallback] {
            if let Some(p) = candidate {
                if !read_caption_tracks(p).is_empty() {
                    return Some(p);
                }
            }
        }
        self.streaming_player()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bundle_falls_back_for_streams_and_captions() {
        let vision = json!({
            "videoDetails": { "title": "Sample" },
            "streamingData": { "adaptiveFormats": [{ "url": "https://cdn.example/v.mp4" }] }
        });
        let fallback = json!({
            "captions": {
                "playerCaptionsTracklistRenderer": {
                    "captionTracks": [{
                        "baseUrl": "https://www.youtube.com/api/timedtext?v=abc",
                        "languageCode": "en",
                        "name": { "simpleText": "English" }
                    }]
                }
            }
        });
        let bundle = PlayerBundle {
            vision: Some(vision),
            watch: None,
            fallback: Some(fallback),
        };
        assert!(bundle.has_any());
        assert!(bundle.streaming_player().is_some());
        let tracks = bundle.caption_tracks();
        assert_eq!(tracks.len(), 1);
        assert_eq!(tracks[0].language_code, "en");
    }
}
