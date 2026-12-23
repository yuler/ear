use crate::commands::captions::parse_json3_cues;
use crate::types::CaptionTrackInfo;
use crate::youtube::{http_get_text, read_caption_tracks, WATCH_UA};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

pub fn now_millis() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

pub fn get_default_downloads_dir() -> PathBuf {
    if let Ok(home) = std::env::var("HOME") {
        let p = PathBuf::from(&home).join("Downloads");
        if p.exists() {
            return p;
        }
    }
    PathBuf::from(".")
}

pub fn get_library_dir() -> Option<PathBuf> {
    resolve_library_dir_from(
        std::env::var("EAR_LIBRARY_DIR").ok().as_deref(),
        std::env::var("EAR_DATA_DIR").ok().as_deref(),
        std::env::var("HOME").ok().as_deref(),
        std::env::var("XDG_DATA_HOME").ok().as_deref(),
        std::env::var("APPDATA").ok().as_deref(),
    )
}

fn resolve_library_dir_from(
    ear_library_dir: Option<&str>,
    ear_data_dir: Option<&str>,
    home: Option<&str>,
    xdg_data_home: Option<&str>,
    app_data: Option<&str>,
) -> Option<PathBuf> {
    if let Some(dir) = ear_library_dir.filter(|d| !d.is_empty()) {
        return Some(PathBuf::from(dir));
    }

    if let Some(dir) = ear_data_dir.filter(|d| !d.is_empty()) {
        return Some(PathBuf::from(dir).join("library"));
    }

    if let Some(home) = home {
        #[cfg(target_os = "macos")]
        {
            let _ = (xdg_data_home, app_data);
            let mac_dir = PathBuf::from(home).join("Library/Application Support/dev.yuler.ear/library");
            return Some(mac_dir);
        }

        #[cfg(target_os = "windows")]
        {
            if let Some(app_data) = app_data {
                return Some(PathBuf::from(app_data).join("dev.yuler.ear").join("library"));
            }
        }

        #[cfg(not(target_os = "macos"))]
        {
            let _ = app_data;
            let xdg_data = xdg_data_home
                .filter(|d| !d.is_empty())
                .map(PathBuf::from)
                .unwrap_or_else(|| PathBuf::from(home).join(".local/share"));

            let primary = xdg_data.join("dev.yuler.ear").join("library");
            let fallback = xdg_data.join("ear").join("library");
            if primary.exists() || !fallback.exists() {
                return Some(primary);
            }
            return Some(fallback);
        }
    }
    None
}

#[derive(Serialize, Deserialize, Debug, Clone)]
#[serde(rename_all = "camelCase")]
pub struct LibraryEntrySync {
    pub video_id: String,
    pub url: String,
    pub title: String,
    pub thumbnail_url: Option<String>,
    pub site: String,
    pub state: String, // "downloading" | "paused" | "ready" | "error"
    pub captions_path: Option<String>,
    #[serde(default)]
    pub secondary_captions_path: Option<String>,
    pub video_path: Option<String>,
    pub audio_path: Option<String>,
    pub video_url: Option<String>,
    pub audio_url: Option<String>,
    pub audio_mime_type: Option<String>,
    pub duration_ms: Option<u64>,
    #[serde(default)]
    pub video_width: Option<u32>,
    #[serde(default)]
    pub video_height: Option<u32>,
    pub quality: Option<String>,
    pub subtitle_label: Option<String>,
    pub subtitle_is_auto: Option<bool>,
    #[serde(default)]
    pub secondary_subtitle_label: Option<String>,
    #[serde(default)]
    pub secondary_subtitle_is_auto: Option<bool>,
    pub size_bytes: Option<u64>,
    pub downloaded_bytes: Option<u64>,
    pub percent: Option<f64>,
    pub speed_bps: Option<u64>,
    pub eta_seconds: Option<u64>,
    pub note: Option<String>,
    #[serde(default)]
    pub source: Option<String>,
    pub created_at: u64,
    pub updated_at: u64,
}

impl LibraryEntrySync {
    pub fn entry_file(library_dir: &Path, video_id: &str) -> PathBuf {
        library_dir.join(format!("{video_id}.json"))
    }

    pub fn load_or_new(
        library_dir: &Path,
        video_id: &str,
        title: &str,
        quality: &str,
        thumbnail_url: Option<String>,
    ) -> Self {
        let path = Self::entry_file(library_dir, video_id);
        if path.exists() {
            if let Ok(content) = fs::read_to_string(&path) {
                if let Ok(entry) = serde_json::from_str::<LibraryEntrySync>(&content) {
                    return entry;
                }
            }
        }
        let now = now_millis();
        Self {
            video_id: video_id.to_string(),
            url: format!("https://www.youtube.com/watch?v={video_id}"),
            title: title.to_string(),
            thumbnail_url: thumbnail_url.or_else(|| {
                Some(format!("https://i.ytimg.com/vi/{video_id}/hqdefault.jpg"))
            }),
            site: "YouTube".to_string(),
            state: "downloading".to_string(),
            captions_path: None,
            secondary_captions_path: None,
            video_path: None,
            audio_path: None,
            video_url: None,
            audio_url: None,
            audio_mime_type: None,
            duration_ms: None,
            video_width: None,
            video_height: None,
            quality: Some(quality.to_string()),
            subtitle_label: None,
            subtitle_is_auto: None,
            secondary_subtitle_label: None,
            secondary_subtitle_is_auto: None,
            size_bytes: None,
            downloaded_bytes: Some(0),
            percent: Some(0.0),
            speed_bps: Some(0),
            eta_seconds: None,
            note: None,
            source: None,
            created_at: now,
            updated_at: now,
        }
    }

    pub fn save(&mut self, library_dir: &Path) -> Result<(), String> {
        self.updated_at = now_millis();
        let _ = fs::create_dir_all(library_dir);
        let path = Self::entry_file(library_dir, &self.video_id);
        let tmp = path.with_extension("json.tmp");
        let content = serde_json::to_string_pretty(self)
            .map_err(|e| format!("Failed to serialize library entry: {e}"))?;
        fs::write(&tmp, content)
            .map_err(|e| format!("Failed to write tmp entry: {e}"))?;
        fs::rename(&tmp, &path)
            .map_err(|e| format!("Failed to commit library entry: {e}"))?;
        Ok(())
    }
}

#[derive(Debug, Clone)]
pub struct ExistingReadyMedia {
    pub entry: LibraryEntrySync,
    pub media_path: PathBuf,
    pub size_bytes: u64,
}

pub fn load_entry(library_dir: &Path, video_id: &str) -> Option<LibraryEntrySync> {
    let path = LibraryEntrySync::entry_file(library_dir, video_id);
    let content = fs::read_to_string(&path).ok()?;
    serde_json::from_str::<LibraryEntrySync>(&content).ok()
}

pub fn find_existing_ready_media(
    library_dir: &Path,
    video_id: &str,
) -> Option<ExistingReadyMedia> {
    let entry = load_entry(library_dir, video_id)?;
    if entry.state != "ready" {
        return None;
    }
    let found = [entry.video_path.as_deref(), entry.audio_path.as_deref()]
        .into_iter()
        .flatten()
        .find_map(|candidate| {
            let trimmed = candidate.trim();
            if trimmed.is_empty() {
                return None;
            }
            let p = PathBuf::from(trimmed);
            let meta = fs::metadata(&p).ok()?;
            if meta.is_file() && meta.len() > 0 {
                Some((p, meta.len()))
            } else {
                None
            }
        });
    let (media_path, size_bytes) = found?;
    Some(ExistingReadyMedia {
        entry,
        media_path,
        size_bytes,
    })
}

pub fn append_to_archive(library_dir: &Path, video_id: &str, media_path: Option<&str>, captions_path: Option<&str>) {
    let archive_path = library_dir.join("archive.jsonl");
    let record = json!({
        "k": ["youtube", video_id],
        "p": media_path,
        "captions": captions_path
    });
    let line = format!("{}\n", record);

    if let Ok(mut file) = OpenOptions::new()
        .create(true)
        .append(true)
        .open(&archive_path)
    {
        let _ = file.write_all(line.as_bytes());
    }
}

pub fn sync_entry_progress(
    library_dir: &Path,
    video_id: &str,
    downloaded_bytes: u64,
    total_bytes: u64,
    percent: f64,
    speed_bps: u64,
    eta_seconds: Option<u64>,
) {
    let path = LibraryEntrySync::entry_file(library_dir, video_id);
    if let Some(mut entry) = fs::read_to_string(&path)
        .ok()
        .and_then(|c| serde_json::from_str::<LibraryEntrySync>(&c).ok())
    {
        entry.downloaded_bytes = Some(downloaded_bytes);
        if total_bytes > 0 {
            entry.size_bytes = Some(total_bytes);
        }
        entry.percent = Some(percent);
        entry.speed_bps = Some(speed_bps);
        entry.eta_seconds = eta_seconds;
        entry.state = "downloading".to_string();
        let _ = entry.save(library_dir);
    }
}

pub fn sync_entry_paused(library_dir: &Path, video_id: &str, note: &str) {
    let path = LibraryEntrySync::entry_file(library_dir, video_id);
    if let Some(mut entry) = fs::read_to_string(&path)
        .ok()
        .and_then(|c| serde_json::from_str::<LibraryEntrySync>(&c).ok())
    {
        entry.state = "paused".to_string();
        entry.note = Some(note.to_string());
        let _ = entry.save(library_dir);
    }
}

pub fn sync_entry_error(library_dir: &Path, video_id: &str, note: &str) {
    let path = LibraryEntrySync::entry_file(library_dir, video_id);
    if let Some(mut entry) = fs::read_to_string(&path)
        .ok()
        .and_then(|c| serde_json::from_str::<LibraryEntrySync>(&c).ok())
    {
        entry.state = "error".to_string();
        entry.note = Some(note.to_string());
        let _ = entry.save(library_dir);
    }
}

pub struct ReadyEntryParams<'a> {
    pub library_dir: &'a Path,
    pub video_id: &'a str,
    pub title: &'a str,
    pub quality: &'a str,
    pub thumbnail_url: Option<String>,
    pub source: Option<&'a str>,
    pub final_media_path: &'a Path,
    pub captions_path: Option<&'a str>,
    pub secondary_captions_path: Option<&'a str>,
    pub secondary_subtitle_label: Option<&'a str>,
    pub secondary_subtitle_is_auto: Option<bool>,
    pub final_size: u64,
    pub is_audio: bool,
    pub video_dimensions: Option<(u32, u32)>,
}

pub fn sync_entry_ready(params: ReadyEntryParams<'_>) {
    let mut entry = LibraryEntrySync::load_or_new(
        params.library_dir,
        params.video_id,
        params.title,
        params.quality,
        params.thumbnail_url,
    );
    if !params.title.is_empty() && (entry.title.is_empty() || entry.title == params.video_id) {
        entry.title = params.title.to_string();
    }
    entry.state = "ready".to_string();
    entry.size_bytes = Some(params.final_size);
    entry.downloaded_bytes = Some(params.final_size);
    entry.percent = Some(100.0);
    entry.speed_bps = Some(0);
    entry.eta_seconds = Some(0);
    entry.note = None;
    if let Some(src) = params.source {
        entry.source = Some(src.to_string());
    }
    if params.is_audio {
        entry.audio_path = Some(params.final_media_path.to_string_lossy().to_string());
    } else {
        entry.video_path = Some(params.final_media_path.to_string_lossy().to_string());
        if let Some((w, h)) = params.video_dimensions {
            entry.video_width = Some(w);
            entry.video_height = Some(h);
        }
    }
    if let Some(cp) = params.captions_path {
        entry.captions_path = Some(cp.to_string());
    }
    if let Some(scp) = params.secondary_captions_path {
        entry.secondary_captions_path = Some(scp.to_string());
    }
    if let Some(label) = params.secondary_subtitle_label {
        entry.secondary_subtitle_label = Some(label.to_string());
    }
    if let Some(is_auto) = params.secondary_subtitle_is_auto {
        entry.secondary_subtitle_is_auto = Some(is_auto);
    }
    let _ = entry.save(params.library_dir);

    let media_str = params.final_media_path.to_string_lossy();
    append_to_archive(
        params.library_dir,
        params.video_id,
        Some(&media_str),
        params.captions_path,
    );
}

pub fn select_best_caption_track(tracks: &[CaptionTrackInfo], title: &str) -> Option<CaptionTrackInfo> {
    if tracks.is_empty() {
        return None;
    }

    // Check if title has Japanese characters
    let is_japanese_title = title.chars().any(|c| {
        ('\u{3040}'..='\u{309F}').contains(&c) || ('\u{30A0}'..='\u{30FF}').contains(&c)
    });

    if is_japanese_title {
        // Prefer Japanese track
        if let Some(t) = tracks.iter().find(|t| t.language_code.starts_with("ja") && t.kind.is_none()) {
            return Some(t.clone());
        }
        if let Some(t) = tracks.iter().find(|t| t.language_code.starts_with("ja")) {
            return Some(t.clone());
        }
    }

    // Prefer English manual track (kind is None or not asr)
    if let Some(t) = tracks.iter().find(|t| t.language_code.starts_with("en") && t.kind.is_none()) {
        return Some(t.clone());
    }

    // Next prefer any English track
    if let Some(t) = tracks.iter().find(|t| t.language_code.starts_with("en")) {
        return Some(t.clone());
    }

    // Fallback to first track
    tracks.first().cloned()
}

pub fn caption_track_id(track: &CaptionTrackInfo) -> String {
    let suffix = if track.kind.as_deref() == Some("asr") {
        "asr"
    } else {
        "manual"
    };
    format!("{}:{suffix}", track.language_code)
}

/// Returns the track that matches `preferred_track_id`, or `None` when no preferred
/// track was requested or none of the available tracks matches it.
pub(crate) fn match_preferred_caption_track(
    tracks: &[CaptionTrackInfo],
    preferred_track_id: Option<&str>,
) -> Option<CaptionTrackInfo> {
    let pref = preferred_track_id.map(str::trim).filter(|s| !s.is_empty())?;
    let pref_lower = pref.to_ascii_lowercase();
    if let Some(t) = tracks
        .iter()
        .find(|t| caption_track_id(t).to_ascii_lowercase() == pref_lower)
    {
        return Some(t.clone());
    }
    if let Some(t) = tracks
        .iter()
        .find(|t| t.language_code.to_ascii_lowercase() == pref_lower && t.kind.is_none())
    {
        return Some(t.clone());
    }
    if let Some(t) = tracks
        .iter()
        .find(|t| t.language_code.to_ascii_lowercase() == pref_lower)
    {
        return Some(t.clone());
    }
    tracks
        .iter()
        .find(|t| t.language_code.to_ascii_lowercase().starts_with(&pref_lower))
        .cloned()
}

pub fn select_caption_track(
    tracks: &[CaptionTrackInfo],
    title: &str,
    preferred_track_id: Option<&str>,
) -> Option<CaptionTrackInfo> {
    if tracks.is_empty() {
        return None;
    }

    match_preferred_caption_track(tracks, preferred_track_id)
        .or_else(|| select_best_caption_track(tracks, title))
}

pub fn fetch_and_save_captions(
    video_id: &str,
    title: &str,
    library_dir: &Path,
    player: &Value,
    preferred_track_id: Option<&str>,
) -> Option<PathBuf> {
    let entry_folder = library_dir.join(video_id);
    let cap_file = entry_folder.join("captions.json");
    let has_existing_captions = fs::metadata(&cap_file).map(|m| m.len() > 0).unwrap_or(false);

    let tracks = read_caption_tracks(player);
    // Only a preferred track that actually matched may replace an existing captions file.
    // When the preferred track is missing (or none was requested), keep what is already saved.
    let preferred_track = match_preferred_caption_track(&tracks, preferred_track_id);
    if has_existing_captions && preferred_track.is_none() {
        return Some(cap_file);
    }

    let chosen_track = match preferred_track {
        Some(t) => t,
        None => select_best_caption_track(&tracks, title)?,
    };
    let base_url = &chosen_track.base_url;
    let track_url = if base_url.contains("fmt=json3") {
        base_url.clone()
    } else if base_url.contains('?') {
        format!("{base_url}&fmt=json3")
    } else {
        format!("{base_url}?fmt=json3")
    };

    let raw_json = http_get_text(&track_url, WATCH_UA).ok()?;
    let cues = parse_json3_cues(&raw_json).ok()?;
    if cues.is_empty() {
        return None;
    }

    let entry_folder = library_dir.join(video_id);
    let _ = fs::create_dir_all(&entry_folder);
    let cap_file = entry_folder.join("captions.json");

    let payload = json!({
        "videoId": video_id,
        "title": title,
        "track": {
            "name": chosen_track.name,
            "languageCode": chosen_track.language_code,
            "kind": chosen_track.kind,
            "vssId": chosen_track.vss_id
        },
        "cues": cues
    });

    if let Ok(formatted) = serde_json::to_string_pretty(&payload) {
        if fs::write(&cap_file, formatted).is_ok() {
            return Some(cap_file);
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_select_best_caption_track_english_manual() {
        let tracks = vec![
            CaptionTrackInfo {
                track_id: "en:asr".to_string(),
                language_code: "en".to_string(),
                name: "English (auto)".to_string(),
                kind: Some("asr".to_string()),
                base_url: "http://auto".to_string(),
                vss_id: Some("a.en".to_string()),
                is_auto: true,
                is_translatable: true,
            },
            CaptionTrackInfo {
                track_id: "en:manual".to_string(),
                language_code: "en".to_string(),
                name: "English".to_string(),
                kind: None,
                base_url: "http://manual".to_string(),
                vss_id: Some(".en".to_string()),
                is_auto: false,
                is_translatable: true,
            },
        ];
        let chosen = select_best_caption_track(&tracks, "English Video").unwrap();
        assert_eq!(chosen.base_url, "http://manual");
        assert!(chosen.kind.is_none());
    }

    #[test]
    fn test_select_best_caption_track_japanese() {
        let tracks = vec![
            CaptionTrackInfo {
                track_id: "en:manual".to_string(),
                language_code: "en".to_string(),
                name: "English".to_string(),
                kind: None,
                base_url: "http://en".to_string(),
                vss_id: None,
                is_auto: false,
                is_translatable: true,
            },
            CaptionTrackInfo {
                track_id: "ja:manual".to_string(),
                language_code: "ja".to_string(),
                name: "Japanese".to_string(),
                kind: None,
                base_url: "http://ja".to_string(),
                vss_id: None,
                is_auto: false,
                is_translatable: true,
            },
        ];
        // Japanese title
        let chosen = select_best_caption_track(&tracks, "日本語の練習").unwrap();
        assert_eq!(chosen.base_url, "http://ja");
    }

    #[test]
    fn test_resolve_library_dir_isolates_dev_ear_data_dir() {
        let dev_dir = resolve_library_dir_from(
            None,
            Some("/tmp/ear-prod/dev"),
            Some("/tmp/home"),
            None,
            None,
        )
        .unwrap();
        assert_eq!(dev_dir, PathBuf::from("/tmp/ear-prod/dev/library"));

        let prod_dir = resolve_library_dir_from(
            None,
            None,
            Some("/tmp/home"),
            Some("/tmp/xdg"),
            None,
        )
        .unwrap();
        assert_eq!(prod_dir, PathBuf::from("/tmp/xdg/dev.yuler.ear/library"));
    }

    #[test]
    fn test_fetch_and_save_captions_reuses_existing_file() {
        let temp_dir = std::env::temp_dir().join(format!("ear_test_lib_{}", now_millis()));
        let video_dir = temp_dir.join("test_vid_123");
        let _ = fs::create_dir_all(&video_dir);
        let cap_file = video_dir.join("captions.json");
        fs::write(&cap_file, r#"{"cues":[]}"#).unwrap();

        let dummy_player = json!({});
        let result = fetch_and_save_captions("test_vid_123", "Title", &temp_dir, &dummy_player, None);
        assert_eq!(result, Some(cap_file));

        let _ = fs::remove_dir_all(&temp_dir);
    }

    fn player_with_english_track() -> Value {
        json!({
            "captions": {
                "playerCaptionsTracklistRenderer": {
                    "captionTracks": [
                        {
                            "baseUrl": "https://example.com/manual-en",
                            "name": { "simpleText": "English" },
                            "languageCode": "en",
                            "vssId": ".en"
                        }
                    ]
                }
            }
        })
    }

    #[test]
    fn test_fetch_and_save_captions_keeps_existing_when_preferred_unmatched() {
        let temp_dir = std::env::temp_dir().join(format!("ear_test_lib_pref_{}", now_millis()));
        let video_dir = temp_dir.join("test_vid_pref");
        let _ = fs::create_dir_all(&video_dir);
        let cap_file = video_dir.join("captions.json");
        let original = r#"{"cues":[{"text":"keep"}]}"#;
        fs::write(&cap_file, original).unwrap();

        let player = player_with_english_track();
        let result = fetch_and_save_captions(
            "test_vid_pref",
            "Title",
            &temp_dir,
            &player,
            Some("ja:manual"),
        );
        assert_eq!(result, Some(cap_file.clone()));
        assert_eq!(fs::read_to_string(&cap_file).unwrap(), original);

        let _ = fs::remove_dir_all(&temp_dir);
    }

    #[test]
    fn test_match_preferred_caption_track_reports_actual_match() {
        let tracks = read_caption_tracks(&player_with_english_track());
        assert_eq!(tracks.len(), 1);
        assert!(match_preferred_caption_track(&tracks, Some("ja:manual")).is_none());
        assert!(match_preferred_caption_track(&tracks, None).is_none());
        let matched = match_preferred_caption_track(&tracks, Some("en:manual")).unwrap();
        assert_eq!(matched.base_url, "https://example.com/manual-en");
        // The fallback selector still picks a track when the preferred one is missing.
        assert!(select_caption_track(&tracks, "Title", Some("ja:manual")).is_some());
    }

    #[test]
    fn test_sync_entry_ready_creates_entry_when_missing() {
        let temp_dir = std::env::temp_dir().join(format!("ear_sync_ready_missing_{}", now_millis()));
        fs::create_dir_all(&temp_dir).unwrap();
        let media = temp_dir.join("1f-dOiTSUAI.mp4");
        fs::write(&media, b"mp4").unwrap();

        sync_entry_ready(ReadyEntryParams {
            library_dir: &temp_dir,
            video_id: "1f-dOiTSUAI",
            title: "Cozy Weekend Vlog",
            quality: "480p",
            thumbnail_url: None,
            source: Some("extension"),
            final_media_path: &media,
            captions_path: None,
            secondary_captions_path: None,
            secondary_subtitle_label: None,
            secondary_subtitle_is_auto: None,
            final_size: 12345,
            is_audio: false,
            video_dimensions: Some((854, 480)),
        });

        let saved_raw = fs::read_to_string(LibraryEntrySync::entry_file(&temp_dir, "1f-dOiTSUAI"))
            .expect("entry json must be created even if missing beforehand");
        let saved: LibraryEntrySync = serde_json::from_str(&saved_raw).unwrap();
        assert_eq!(saved.state, "ready");
        assert_eq!(saved.title, "Cozy Weekend Vlog");
        assert_eq!(saved.source.as_deref(), Some("extension"));
        assert_eq!(saved.video_width, Some(854));
        assert_eq!(saved.video_height, Some(480));
        assert_eq!(saved.size_bytes, Some(12345));

        let archive = fs::read_to_string(temp_dir.join("archive.jsonl")).unwrap();
        assert!(archive.contains("1f-dOiTSUAI"));

        let _ = fs::remove_dir_all(&temp_dir);
    }
}

