// Shared filesystem, MIME, and naming helpers live in ./util.rs.
// Catalog types and safe video deletion live in ./catalog_ops.rs.
pub use super::catalog_ops::{CaptionUpdateItem, CatalogItem, ResolvedMedia};
pub use super::lan::detect_lan_ip;
pub use super::util::{
    default_computer_name, default_library_dir, derive_short_name, is_safe_video_id, now_secs,
    poster_mime_for_path, url_encode,
};
use super::util::{extract_poster_frame, mime_for_ext};
use crate::commands::serve::crypto::sha256_file;
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::UNIX_EPOCH;

type DigestCacheEntry = (u64, u128, String);

pub struct MediaCatalog {
    pub library_dir: PathBuf,
    pub(crate) digest_cache: Mutex<HashMap<PathBuf, DigestCacheEntry>>,
}

impl MediaCatalog {
    pub fn new(library_dir: PathBuf) -> Self {
        Self {
            library_dir,
            digest_cache: Mutex::new(HashMap::new()),
        }
    }

    pub fn scan(&self) -> Vec<CatalogItem> {
        let Ok(entries) = fs::read_dir(&self.library_dir) else {
            return Vec::new();
        };
        let mut items = Vec::new();
        for entry in entries.flatten() {
            let path = entry.path();
            let Some(file_name) = path.file_name().and_then(|n| n.to_str()) else {
                continue;
            };
            if !file_name.ends_with(".json") || file_name == "index.json" {
                continue;
            }
            let Ok(raw) = fs::read_to_string(&path) else {
                continue;
            };
            let Ok(val) = serde_json::from_str::<serde_json::Value>(&raw) else {
                continue;
            };
            let Some(video_id) = val.get("videoId").and_then(|v| v.as_str()) else {
                continue;
            };
            if !is_safe_video_id(video_id) {
                continue;
            }
            let state = val.get("state").and_then(|v| v.as_str()).unwrap_or("");
            if matches!(state, "downloading" | "pending" | "paused" | "error") {
                continue;
            }
            let Some(media) = self.resolve_media_for_value(&val) else {
                continue;
            };
            let title = val
                .get("title")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .unwrap_or(video_id)
                .to_string();
            let thumbnail_url = val
                .get("thumbnailUrl")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(ToOwned::to_owned)
                .unwrap_or_else(|| format!("https://i.ytimg.com/vi/{video_id}/hqdefault.jpg"));
            let url = val
                .get("url")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(ToOwned::to_owned);
            let site = val
                .get("site")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(ToOwned::to_owned);
            let duration_ms = val.get("durationMs").and_then(|v| v.as_u64());
            let video_width = val
                .get("videoWidth")
                .and_then(|v| v.as_u64())
                .and_then(|n| u32::try_from(n).ok())
                .filter(|&n| n > 0);
            let video_height = val
                .get("videoHeight")
                .and_then(|v| v.as_u64())
                .and_then(|n| u32::try_from(n).ok())
                .filter(|&n| n > 0);
            let quality = val
                .get("quality")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(ToOwned::to_owned);
            let subtitle_label = val
                .get("subtitleLabel")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(ToOwned::to_owned);
            let subtitle_is_auto = val.get("subtitleIsAuto").and_then(|v| v.as_bool());
            let secondary_subtitle_label = val
                .get("secondarySubtitleLabel")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(ToOwned::to_owned);
            let secondary_subtitle_is_auto = val
                .get("secondarySubtitleIsAuto")
                .and_then(|v| v.as_bool());
            let created_at = val.get("createdAt").and_then(|v| v.as_u64());
            let updated_at = val
                .get("updatedAt")
                .and_then(|v| v.as_u64())
                .unwrap_or_else(|| now_secs() * 1000);
            let captions_path = self.resolve_captions_path(video_id, &val);
            let secondary_captions_path = self.resolve_secondary_captions_path(video_id, &val);
            let captions_sha256 = captions_path
                .as_deref()
                .and_then(|p| self.file_sha256(p));
            let secondary_captions_sha256 = secondary_captions_path
                .as_deref()
                .and_then(|p| self.file_sha256(p));
            let has_captions = captions_path.is_some();
            let has_secondary_captions = secondary_captions_path.is_some();
            let has_poster = self.resolve_poster_path(video_id, &val).is_some();

            items.push(CatalogItem {
                video_id: video_id.to_string(),
                title,
                thumbnail_url,
                url,
                site,
                duration_ms,
                video_width,
                video_height,
                size_bytes: media.size_bytes,
                content_sha256: media.content_sha256,
                quality,
                subtitle_label,
                subtitle_is_auto,
                secondary_subtitle_label,
                secondary_subtitle_is_auto,
                media_ext: media.ext,
                mime_type: media.mime_type,
                has_captions,
                has_secondary_captions,
                captions_sha256,
                secondary_captions_sha256,
                has_poster,
                created_at,
                updated_at,
            });
        }
        items.sort_by(|a, b| b.updated_at.cmp(&a.updated_at));
        items
    }

    pub fn resolve_media(&self, video_id: &str) -> Option<ResolvedMedia> {
        if !is_safe_video_id(video_id) {
            return None;
        }
        let meta_path = self.library_dir.join(format!("{video_id}.json"));
        let raw = fs::read_to_string(meta_path).ok()?;
        let val = serde_json::from_str::<serde_json::Value>(&raw).ok()?;
        self.resolve_media_for_value(&val)
    }

    pub fn staged_captions_dir(&self) -> PathBuf {
        self.library_dir
            .parent()
            .unwrap_or(&self.library_dir)
            .join("mirror-captions")
    }

    pub fn scan_caption_updates(&self) -> Vec<CaptionUpdateItem> {
        let root = self.staged_captions_dir();
        let Ok(entries) = fs::read_dir(&root) else {
            return Vec::new();
        };
        let mut updates = Vec::new();
        for entry in entries.flatten() {
            let dir = entry.path();
            if !dir.is_dir() {
                continue;
            }
            let Some(video_id) = dir.file_name().and_then(|n| n.to_str()) else {
                continue;
            };
            if !is_safe_video_id(video_id) {
                continue;
            }
            let cap_path = dir.join("captions.json");
            let sec_path = dir.join("captions.secondary.json");
            let has_captions = cap_path.is_file();
            let has_secondary_captions = sec_path.is_file();
            if !has_captions && !has_secondary_captions {
                continue;
            }
            let captions_sha256 = if has_captions {
                self.file_sha256(&cap_path)
            } else {
                None
            };
            let secondary_captions_sha256 = if has_secondary_captions {
                self.file_sha256(&sec_path)
            } else {
                None
            };
            let meta_val = fs::read_to_string(dir.join("meta.json"))
                .ok()
                .and_then(|raw| serde_json::from_str::<serde_json::Value>(&raw).ok())
                .unwrap_or(serde_json::Value::Null);
            let subtitle_label = meta_val
                .get("subtitleLabel")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(ToOwned::to_owned);
            let subtitle_is_auto = meta_val.get("subtitleIsAuto").and_then(|v| v.as_bool());
            let secondary_subtitle_label = meta_val
                .get("secondarySubtitleLabel")
                .and_then(|v| v.as_str())
                .filter(|s| !s.is_empty())
                .map(ToOwned::to_owned);
            let secondary_subtitle_is_auto = meta_val
                .get("secondarySubtitleIsAuto")
                .and_then(|v| v.as_bool());
            let updated_at = meta_val
                .get("updatedAt")
                .and_then(|v| v.as_u64())
                .unwrap_or_else(|| now_secs() * 1000);
            updates.push(CaptionUpdateItem {
                video_id: video_id.to_string(),
                subtitle_label,
                subtitle_is_auto,
                secondary_subtitle_label,
                secondary_subtitle_is_auto,
                has_captions,
                has_secondary_captions,
                captions_sha256,
                secondary_captions_sha256,
                updated_at,
            });
        }
        updates.sort_by(|a, b| b.updated_at.cmp(&a.updated_at));
        updates
    }

    pub fn resolve_captions(&self, video_id: &str) -> Option<PathBuf> {
        if !is_safe_video_id(video_id) {
            return None;
        }
        let meta_path = self.library_dir.join(format!("{video_id}.json"));
        let val = fs::read_to_string(meta_path)
            .ok()
            .and_then(|raw| serde_json::from_str::<serde_json::Value>(&raw).ok())
            .unwrap_or(serde_json::Value::Null);
        if let Some(p) = self.resolve_captions_path(video_id, &val) {
            return Some(p);
        }
        let staged = self
            .staged_captions_dir()
            .join(video_id)
            .join("captions.json");
        if staged.is_file() {
            return Some(staged);
        }
        None
    }

    pub fn resolve_secondary_captions(&self, video_id: &str) -> Option<PathBuf> {
        if !is_safe_video_id(video_id) {
            return None;
        }
        let meta_path = self.library_dir.join(format!("{video_id}.json"));
        let val = fs::read_to_string(meta_path)
            .ok()
            .and_then(|raw| serde_json::from_str::<serde_json::Value>(&raw).ok())
            .unwrap_or(serde_json::Value::Null);
        if let Some(p) = self.resolve_secondary_captions_path(video_id, &val) {
            return Some(p);
        }
        let staged = self
            .staged_captions_dir()
            .join(video_id)
            .join("captions.secondary.json");
        if staged.is_file() {
            return Some(staged);
        }
        None
    }

    pub fn resolve_poster(&self, video_id: &str) -> Option<PathBuf> {
        if !is_safe_video_id(video_id) {
            return None;
        }
        let meta_path = self.library_dir.join(format!("{video_id}.json"));
        let val = fs::read_to_string(&meta_path)
            .ok()
            .and_then(|raw| serde_json::from_str::<serde_json::Value>(&raw).ok())
            .unwrap_or(serde_json::Value::Null);
        if let Some(existing) = self.resolve_poster_path(video_id, &val) {
            return Some(existing);
        }
        // Fallback: lazily extract an early frame from the local video via ffmpeg.
        let media = self.resolve_media_for_value(&val)?;
        if !media.mime_type.starts_with("video/") {
            return None;
        }
        let dir = self.library_dir.join(video_id);
        let _ = fs::create_dir_all(&dir);
        let out_path = dir.join("poster.jpg");
        if extract_poster_frame(&media.path, &out_path) {
            return Some(out_path);
        }
        None
    }

    fn resolve_poster_path(&self, video_id: &str, val: &serde_json::Value) -> Option<PathBuf> {
        if let Some(p) = val.get("posterPath").and_then(|v| v.as_str()) {
            let pb = PathBuf::from(p);
            if pb.is_file() && fs::metadata(&pb).map(|m| m.len() > 0).unwrap_or(false) {
                return Some(pb);
            }
        }
        let dir = self.library_dir.join(video_id);
        for name in ["poster.jpg", "poster.jpeg", "poster.png", "poster.webp"] {
            let candidate = dir.join(name);
            if candidate.is_file()
                && fs::metadata(&candidate)
                    .map(|m| m.len() > 0)
                    .unwrap_or(false)
            {
                return Some(candidate);
            }
        }
        None
    }

    fn resolve_captions_path(&self, video_id: &str, val: &serde_json::Value) -> Option<PathBuf> {
        if let Some(p) = val.get("captionsPath").and_then(|v| v.as_str()) {
            let pb = PathBuf::from(p);
            if pb.is_file() {
                return Some(pb);
            }
        }
        let fallback = self.library_dir.join(video_id).join("captions.json");
        if fallback.is_file() {
            return Some(fallback);
        }
        None
    }

    fn resolve_secondary_captions_path(
        &self,
        video_id: &str,
        val: &serde_json::Value,
    ) -> Option<PathBuf> {
        if let Some(p) = val.get("secondaryCaptionsPath").and_then(|v| v.as_str()) {
            let pb = PathBuf::from(p);
            if pb.is_file() {
                return Some(pb);
            }
        }
        let fallback = self
            .library_dir
            .join(video_id)
            .join("captions.secondary.json");
        if fallback.is_file() {
            return Some(fallback);
        }
        None
    }

    fn file_sha256(&self, path: &Path) -> Option<String> {
        let meta = fs::metadata(path).ok()?;
        if !meta.is_file() {
            return None;
        }
        let modified_nanos = meta
            .modified()
            .ok()
            .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        self.cached_file_sha256(path, meta.len(), modified_nanos)
    }

    fn cached_file_sha256(&self, path: &Path, len: u64, modified_nanos: u128) -> Option<String> {
        if let Ok(cache) = self.digest_cache.lock() {
            if let Some((c_len, c_mod, digest)) = cache.get(path) {
                if *c_len == len && *c_mod == modified_nanos {
                    return Some(digest.clone());
                }
            }
        }
        let digest = sha256_file(path).ok()?;
        if let Ok(mut cache) = self.digest_cache.lock() {
            cache.insert(path.to_path_buf(), (len, modified_nanos, digest.clone()));
        }
        Some(digest)
    }

    fn resolve_media_for_value(&self, val: &serde_json::Value) -> Option<ResolvedMedia> {
        for key in ["videoPath", "audioPath"] {
            if let Some(p) = val.get(key).and_then(|v| v.as_str()) {
                let pb = PathBuf::from(p);
                if let Ok(meta) = fs::metadata(&pb) {
                    if meta.is_file() && meta.len() > 0 {
                        let modified_nanos = meta
                            .modified()
                            .ok()
                            .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                            .map(|d| d.as_nanos())
                            .unwrap_or(0);
                        let content_sha256 =
                            self.cached_file_sha256(&pb, meta.len(), modified_nanos)?;
                        let ext = pb
                            .extension()
                            .and_then(|e| e.to_str())
                            .unwrap_or(if key == "videoPath" { "mp4" } else { "m4a" })
                            .to_ascii_lowercase();
                        let mime_type = mime_for_ext(&ext).to_string();
                        return Some(ResolvedMedia {
                            path: pb,
                            mime_type,
                            ext,
                            size_bytes: meta.len(),
                            content_sha256,
                        });
                    }
                }
            }
        }
        None
    }
}


