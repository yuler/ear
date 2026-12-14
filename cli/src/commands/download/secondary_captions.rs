use crate::commands::captions::parse_json3_cues;
use crate::commands::download::library_sync::match_preferred_caption_track;
use crate::types::CaptionTrackInfo;
use crate::youtube::{build_translated_caption_url, http_get_text, read_caption_tracks, WATCH_UA};
use serde_json::{json, Value};
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ResolvedSecondaryTrack {
    pub fetch_url: String,
    pub language_code: String,
    pub name: String,
    pub kind: Option<String>,
    pub vss_id: Option<String>,
    pub is_auto: bool,
    pub is_translated: bool,
}

impl ResolvedSecondaryTrack {
    pub fn label(&self) -> String {
        if self.is_translated {
            format!("{} · CC", self.name)
        } else if self.is_auto {
            format!("{} · CC", self.name)
        } else {
            format!("{} · Manual", self.name)
        }
    }
}

fn display_name_for_lang(lang: &str) -> String {
    match lang.trim().to_ascii_lowercase().as_str() {
        "zh-hans" | "zh-cn" | "zh" => "简体中文".to_string(),
        "zh-hant" | "zh-tw" | "zh-hk" => "繁體中文".to_string(),
        "en" | "en-us" | "en-gb" => "English".to_string(),
        "ja" => "日本語".to_string(),
        "ko" => "한국어".to_string(),
        other => other.to_string(),
    }
}

/// Resolve a secondary subtitle specification into a concrete fetch URL and metadata.
///
/// Supported `spec` forms:
/// - `"tlang:<lang>"` — force YouTube machine translation using `tlang=<lang>` on a translatable track.
/// - `"<track_id>"` or `"<lang>"` — prefer matching manual/auto track first; if absent, fall back
///   to YouTube `tlang=<spec>` on a translatable track.
pub fn resolve_secondary_track_spec(
    tracks: &[CaptionTrackInfo],
    spec: &str,
) -> Option<ResolvedSecondaryTrack> {
    let trimmed = spec.trim();
    if trimmed.is_empty() || tracks.is_empty() {
        return None;
    }

    if let Some(tlang) = trimmed
        .strip_prefix("tlang:")
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        let source = tracks
            .iter()
            .find(|t| t.is_translatable && !t.is_auto)
            .or_else(|| tracks.iter().find(|t| t.is_translatable))
            .or_else(|| tracks.first())?;
        return Some(ResolvedSecondaryTrack {
            fetch_url: build_translated_caption_url(&source.base_url, tlang),
            language_code: tlang.to_string(),
            name: display_name_for_lang(tlang),
            kind: Some("asr".to_string()),
            vss_id: None,
            is_auto: true,
            is_translated: true,
        });
    }

    if let Some(matched) = match_preferred_caption_track(tracks, Some(trimmed)) {
        return Some(ResolvedSecondaryTrack {
            fetch_url: matched.base_url.clone(),
            language_code: matched.language_code.clone(),
            name: matched.name.clone(),
            kind: matched.kind.clone(),
            vss_id: matched.vss_id.clone(),
            is_auto: matched.is_auto,
            is_translated: false,
        });
    }

    // No native track for this language; fall back to YouTube machine translation if translatable.
    let lang_only = trimmed.split(':').next().unwrap_or(trimmed).trim();
    if lang_only.is_empty() {
        return None;
    }
    let source = tracks
        .iter()
        .find(|t| t.is_translatable && !t.is_auto)
        .or_else(|| tracks.iter().find(|t| t.is_translatable))?;
    Some(ResolvedSecondaryTrack {
        fetch_url: build_translated_caption_url(&source.base_url, lang_only),
        language_code: lang_only.to_string(),
        name: display_name_for_lang(lang_only),
        kind: Some("asr".to_string()),
        vss_id: None,
        is_auto: true,
        is_translated: true,
    })
}

pub struct SavedSecondaryCaptions {
    pub path: PathBuf,
    pub label: String,
    pub is_auto: bool,
}

pub fn fetch_and_save_secondary_captions(
    video_id: &str,
    title: &str,
    library_dir: &Path,
    player: &Value,
    secondary_spec: Option<&str>,
) -> Option<SavedSecondaryCaptions> {
    let spec = secondary_spec.map(str::trim).filter(|s| !s.is_empty())?;
    let tracks = read_caption_tracks(player);
    let chosen = resolve_secondary_track_spec(&tracks, spec)?;

    let track_url = if chosen.fetch_url.contains("fmt=json3") {
        chosen.fetch_url.clone()
    } else if chosen.fetch_url.contains('?') {
        format!("{}&fmt=json3", chosen.fetch_url)
    } else {
        format!("{}?fmt=json3", chosen.fetch_url)
    };

    let raw_json = http_get_text(&track_url, WATCH_UA).ok()?;
    let cues = parse_json3_cues(&raw_json).ok()?;
    if cues.is_empty() {
        return None;
    }

    let entry_folder = library_dir.join(video_id);
    let _ = fs::create_dir_all(&entry_folder);
    let cap_file = entry_folder.join("captions.secondary.json");

    let payload = json!({
        "videoId": video_id,
        "title": title,
        "track": {
            "name": chosen.name,
            "languageCode": chosen.language_code,
            "kind": chosen.kind,
            "vssId": chosen.vss_id,
            "isAuto": chosen.is_auto,
            "isTranslated": chosen.is_translated
        },
        "cues": cues
    });

    let formatted = serde_json::to_string_pretty(&payload).ok()?;
    fs::write(&cap_file, formatted).ok()?;

    Some(SavedSecondaryCaptions {
        path: cap_file,
        label: chosen.label(),
        is_auto: chosen.is_auto,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_tracks() -> Vec<CaptionTrackInfo> {
        vec![
            CaptionTrackInfo {
                track_id: ".en".to_string(),
                language_code: "en".to_string(),
                name: "English".to_string(),
                base_url: "https://www.youtube.com/api/timedtext?v=abc&lang=en".to_string(),
                kind: None,
                vss_id: Some(".en".to_string()),
                is_auto: false,
                is_translatable: true,
            },
            CaptionTrackInfo {
                track_id: ".ja".to_string(),
                language_code: "ja".to_string(),
                name: "日本語".to_string(),
                base_url: "https://www.youtube.com/api/timedtext?v=abc&lang=ja".to_string(),
                kind: None,
                vss_id: Some(".ja".to_string()),
                is_auto: false,
                is_translatable: false,
            },
        ]
    }

    #[test]
    fn resolves_native_manual_track_before_translation() {
        let tracks = sample_tracks();
        let resolved = resolve_secondary_track_spec(&tracks, "ja").expect("matches ja");
        assert!(!resolved.is_translated);
        assert!(!resolved.is_auto);
        assert_eq!(resolved.language_code, "ja");
        assert_eq!(
            resolved.fetch_url,
            "https://www.youtube.com/api/timedtext?v=abc&lang=ja"
        );
    }

    #[test]
    fn falls_back_to_tlang_when_language_missing() {
        let tracks = sample_tracks();
        let resolved = resolve_secondary_track_spec(&tracks, "zh-Hans").expect("falls back to tlang");
        assert!(resolved.is_translated);
        assert!(resolved.is_auto);
        assert_eq!(resolved.language_code, "zh-Hans");
        assert_eq!(
            resolved.fetch_url,
            "https://www.youtube.com/api/timedtext?v=abc&lang=en&tlang=zh-Hans"
        );
    }

    #[test]
    fn explicit_tlang_spec_forces_machine_translation() {
        let tracks = sample_tracks();
        let resolved = resolve_secondary_track_spec(&tracks, "tlang:zh-Hans").expect("explicit tlang");
        assert!(resolved.is_translated);
        assert!(resolved.is_auto);
        assert_eq!(
            resolved.fetch_url,
            "https://www.youtube.com/api/timedtext?v=abc&lang=en&tlang=zh-Hans"
        );
    }
}
