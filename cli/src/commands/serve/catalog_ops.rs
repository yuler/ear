//! Catalog data types and safe video deletion operations for `MediaCatalog`.

use crate::commands::serve::util::is_safe_video_id;
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::{Path, PathBuf};

use super::catalog::MediaCatalog;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CatalogItem {
    pub video_id: String,
    pub title: String,
    pub thumbnail_url: String,
    pub url: Option<String>,
    pub site: Option<String>,
    pub duration_ms: Option<u64>,
    pub video_width: Option<u32>,
    pub video_height: Option<u32>,
    pub size_bytes: u64,
    pub content_sha256: String,
    pub quality: Option<String>,
    pub subtitle_label: Option<String>,
    pub subtitle_is_auto: Option<bool>,
    #[serde(default)]
    pub secondary_subtitle_label: Option<String>,
    #[serde(default)]
    pub secondary_subtitle_is_auto: Option<bool>,
    pub media_ext: String,
    pub mime_type: String,
    pub has_captions: bool,
    #[serde(default)]
    pub has_secondary_captions: bool,
    #[serde(default)]
    pub captions_sha256: Option<String>,
    #[serde(default)]
    pub secondary_captions_sha256: Option<String>,
    pub has_poster: bool,
    pub created_at: Option<u64>,
    pub updated_at: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct CaptionUpdateItem {
    pub video_id: String,
    #[serde(default)]
    pub subtitle_label: Option<String>,
    #[serde(default)]
    pub subtitle_is_auto: Option<bool>,
    #[serde(default)]
    pub secondary_subtitle_label: Option<String>,
    #[serde(default)]
    pub secondary_subtitle_is_auto: Option<bool>,
    pub has_captions: bool,
    pub has_secondary_captions: bool,
    #[serde(default)]
    pub captions_sha256: Option<String>,
    #[serde(default)]
    pub secondary_captions_sha256: Option<String>,
    pub updated_at: u64,
}

#[derive(Debug, Clone)]
pub struct ResolvedMedia {
    pub path: PathBuf,
    pub mime_type: String,
    pub ext: String,
    pub size_bytes: u64,
    pub content_sha256: String,
}

impl MediaCatalog {
    /// Explicitly delete a video's library entry and any associated files strictly inside `library_dir`.
    /// Never deletes any path outside `library_dir` (verified via canonical path prefix check).
    pub fn delete_video(&self, video_id: &str) -> Result<bool, String> {
        if !is_safe_video_id(video_id) {
            return Err("invalid_video_id".to_string());
        }
        let Ok(canon_lib) = fs::canonicalize(&self.library_dir) else {
            return Ok(false);
        };

        let meta_path = self.library_dir.join(format!("{video_id}.json"));
        let vid_dir = self.library_dir.join(video_id);
        let mut deleted_any = false;

        // Remove any media/caption/poster files referenced by metadata, ONLY if strictly inside library_dir.
        if let Ok(raw) = fs::read_to_string(&meta_path) {
            if let Ok(val) = serde_json::from_str::<serde_json::Value>(&raw) {
                for key in [
                    "videoPath",
                    "audioPath",
                    "captionsPath",
                    "secondaryCaptionsPath",
                    "posterPath",
                ] {
                    if let Some(p) = val.get(key).and_then(|v| v.as_str()) {
                        let pb = PathBuf::from(p);
                        if let Some(safe_path) = safe_inside_dir(&pb, &canon_lib) {
                            if safe_path.is_file() && fs::remove_file(&safe_path).is_ok() {
                                deleted_any = true;
                                if let Ok(mut cache) = self.digest_cache.lock() {
                                    cache.remove(&pb);
                                    cache.remove(&safe_path);
                                }
                            }
                        }
                    }
                }
            }
        }

        if let Some(safe_meta) = safe_inside_dir(&meta_path, &canon_lib) {
            if safe_meta.is_file() {
                fs::remove_file(&safe_meta)
                    .map_err(|e| format!("failed to delete video metadata: {e}"))?;
                deleted_any = true;
            }
        }

        if let Some(safe_dir) = safe_inside_dir(&vid_dir, &canon_lib) {
            if safe_dir.is_dir() {
                fs::remove_dir_all(&safe_dir)
                    .map_err(|e| format!("failed to delete video directory: {e}"))?;
                deleted_any = true;
            } else if safe_dir.is_file() {
                fs::remove_file(&safe_dir)
                    .map_err(|e| format!("failed to delete video file: {e}"))?;
                deleted_any = true;
            }
        }

        if deleted_any {
            if let Ok(mut cache) = self.digest_cache.lock() {
                cache.retain(|k, _| !k.starts_with(&vid_dir));
            }
        }

        Ok(deleted_any)
    }
}

fn safe_inside_dir(path: &Path, canon_root: &Path) -> Option<PathBuf> {
    let canon = fs::canonicalize(path).ok()?;
    if canon != canon_root && canon.starts_with(canon_root) {
        Some(canon)
    } else {
        None
    }
}
