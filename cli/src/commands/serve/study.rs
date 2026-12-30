//! Unified study state CRDT merge and atomic per-video persistence (`<dataDir>/study/<videoId>.json`).

use crate::commands::serve::util::is_safe_video_id;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Mutex;

pub const MAX_SYNC_STATES_PER_REQUEST: usize = 500;

static STUDY_TMP_COUNTER: AtomicU64 = AtomicU64::new(0);

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct StudyProgressRecord {
    #[serde(default)]
    pub position_sec: f64,
    #[serde(default)]
    pub duration_sec: Option<f64>,
    #[serde(default)]
    pub sentence_index: Option<usize>,
    #[serde(default)]
    pub total_sentences: Option<usize>,
    #[serde(default)]
    pub updated_at: u64,
    #[serde(default)]
    pub device_id: String,
    #[serde(default)]
    pub device_name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct CompletedRecord {
    pub value: bool,
    pub updated_at: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct BoolPresenceRecord {
    pub present: bool,
    pub updated_at: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct NoteRecord {
    #[serde(default)]
    pub text: String,
    #[serde(default)]
    pub deleted: bool,
    pub updated_at: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct SyncedStudyState {
    pub video_id: String,
    #[serde(default)]
    pub progress: Option<StudyProgressRecord>,
    #[serde(default)]
    pub completed: Option<CompletedRecord>,
    #[serde(default)]
    pub bookmarks: BTreeMap<String, BoolPresenceRecord>,
    #[serde(default)]
    pub starred_words: BTreeMap<String, BoolPresenceRecord>,
    #[serde(default)]
    pub notes: BTreeMap<String, NoteRecord>,
    #[serde(default)]
    pub updated_at: u64,
}

pub fn effective_updated_at(state: &SyncedStudyState) -> u64 {
    let mut max_ts = state.updated_at;
    if let Some(p) = &state.progress {
        max_ts = max_ts.max(p.updated_at);
    }
    if let Some(c) = &state.completed {
        max_ts = max_ts.max(c.updated_at);
    }
    for r in state.bookmarks.values() {
        max_ts = max_ts.max(r.updated_at);
    }
    for r in state.starred_words.values() {
        max_ts = max_ts.max(r.updated_at);
    }
    for r in state.notes.values() {
        max_ts = max_ts.max(r.updated_at);
    }
    max_ts
}

fn merge_progress(
    local: Option<&StudyProgressRecord>,
    incoming: Option<&StudyProgressRecord>,
) -> Option<StudyProgressRecord> {
    match (local, incoming) {
        (None, None) => None,
        (Some(a), None) => Some(a.clone()),
        (None, Some(b)) => Some(b.clone()),
        (Some(a), Some(b)) => {
            if b.updated_at > a.updated_at
                || (b.updated_at == a.updated_at && b.device_id > a.device_id)
            {
                Some(b.clone())
            } else {
                Some(a.clone())
            }
        }
    }
}

fn merge_completed(
    local: Option<&CompletedRecord>,
    incoming: Option<&CompletedRecord>,
) -> Option<CompletedRecord> {
    match (local, incoming) {
        (None, None) => None,
        (Some(a), None) => Some(a.clone()),
        (None, Some(b)) => Some(b.clone()),
        (Some(a), Some(b)) => {
            if b.updated_at > a.updated_at || (b.updated_at == a.updated_at && b.value && !a.value)
            {
                Some(b.clone())
            } else {
                Some(a.clone())
            }
        }
    }
}

fn merge_bool_map(
    local: &BTreeMap<String, BoolPresenceRecord>,
    incoming: &BTreeMap<String, BoolPresenceRecord>,
) -> BTreeMap<String, BoolPresenceRecord> {
    let mut out = local.clone();
    for (key, inc) in incoming {
        match out.get_mut(key) {
            Some(cur) => {
                if inc.updated_at > cur.updated_at
                    || (inc.updated_at == cur.updated_at && inc.present && !cur.present)
                {
                    *cur = inc.clone();
                }
            }
            None => {
                out.insert(key.clone(), inc.clone());
            }
        }
    }
    out
}

fn merge_notes(
    local: &BTreeMap<String, NoteRecord>,
    incoming: &BTreeMap<String, NoteRecord>,
) -> BTreeMap<String, NoteRecord> {
    let mut out = local.clone();
    for (key, inc) in incoming {
        match out.get_mut(key) {
            Some(cur) => {
                let incoming_wins = if inc.updated_at != cur.updated_at {
                    inc.updated_at > cur.updated_at
                } else if inc.deleted != cur.deleted {
                    !inc.deleted
                } else {
                    inc.text > cur.text
                };
                if incoming_wins {
                    *cur = inc.clone();
                }
            }
            None => {
                out.insert(key.clone(), inc.clone());
            }
        }
    }
    out
}

/// Deterministic field-level CRDT merge for `SyncedStudyState`.
pub fn merge_study_state(
    local: &SyncedStudyState,
    incoming: &SyncedStudyState,
) -> SyncedStudyState {
    let mut merged = SyncedStudyState {
        video_id: local.video_id.clone(),
        progress: merge_progress(local.progress.as_ref(), incoming.progress.as_ref()),
        completed: merge_completed(local.completed.as_ref(), incoming.completed.as_ref()),
        bookmarks: merge_bool_map(&local.bookmarks, &incoming.bookmarks),
        starred_words: merge_bool_map(&local.starred_words, &incoming.starred_words),
        notes: merge_notes(&local.notes, &incoming.notes),
        updated_at: local.updated_at.max(incoming.updated_at),
    };
    merged.updated_at = effective_updated_at(&merged);
    merged
}

pub struct StudyStore {
    study_dir: PathBuf,
    io_lock: Mutex<()>,
}

impl StudyStore {
    pub fn new(study_dir: PathBuf) -> Self {
        Self {
            study_dir,
            io_lock: Mutex::new(()),
        }
    }

    pub fn study_dir(&self) -> &Path {
        &self.study_dir
    }

    fn file_path(&self, video_id: &str) -> PathBuf {
        self.study_dir.join(format!("{video_id}.json"))
    }

    fn read_one_locked(&self, video_id: &str) -> Option<SyncedStudyState> {
        if !is_safe_video_id(video_id) {
            return None;
        }
        let path = self.file_path(video_id);
        let raw = fs::read_to_string(path).ok()?;
        let mut parsed = serde_json::from_str::<SyncedStudyState>(&raw).ok()?;
        if parsed.video_id != video_id {
            if !is_safe_video_id(&parsed.video_id) {
                return None;
            }
            parsed.video_id = video_id.to_string();
        }
        parsed.updated_at = effective_updated_at(&parsed);
        Some(parsed)
    }

    fn write_one_locked(&self, state: &SyncedStudyState) -> Result<(), String> {
        if !is_safe_video_id(&state.video_id) {
            return Err("invalid_video_id".to_string());
        }
        fs::create_dir_all(&self.study_dir).map_err(|e| format!("create study dir: {e}"))?;
        let body = serde_json::to_string_pretty(state)
            .map_err(|e| format!("serialize study state: {e}"))?;

        let seq = STUDY_TMP_COUNTER.fetch_add(1, Ordering::Relaxed);
        let tmp_name = format!(
            ".{}.json.tmp.{}.{}",
            state.video_id,
            std::process::id(),
            seq
        );
        let tmp_path = self.study_dir.join(tmp_name);
        let target_path = self.file_path(&state.video_id);

        let mut opts = OpenOptions::new();
        opts.create(true).write(true).truncate(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            opts.mode(0o600);
        }
        let mut file = opts
            .open(&tmp_path)
            .map_err(|e| format!("open temp study state: {e}"))?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            let _ = file.set_permissions(fs::Permissions::from_mode(0o600));
        }
        file.write_all(body.as_bytes())
            .map_err(|e| format!("write temp study state: {e}"))?;
        let _ = file.sync_all();
        drop(file);

        fs::rename(&tmp_path, &target_path).map_err(|e| {
            let _ = fs::remove_file(&tmp_path);
            format!("rename study state: {e}")
        })
    }

    fn merge_and_save_locked(
        &self,
        mut incoming: SyncedStudyState,
    ) -> Result<SyncedStudyState, String> {
        if !is_safe_video_id(&incoming.video_id) {
            return Err("invalid_video_id".to_string());
        }
        incoming.updated_at = effective_updated_at(&incoming);
        let merged = match self.read_one_locked(&incoming.video_id) {
            Some(existing) => merge_study_state(&existing, &incoming),
            None => incoming,
        };
        self.write_one_locked(&merged)?;
        Ok(merged)
    }

    pub fn load_one(&self, video_id: &str) -> Option<SyncedStudyState> {
        if !is_safe_video_id(video_id) {
            return None;
        }
        let _guard = self.io_lock.lock().unwrap();
        self.read_one_locked(video_id)
    }

    pub fn load_since(&self, since: Option<u64>) -> Vec<SyncedStudyState> {
        let _guard = self.io_lock.lock().unwrap();
        let Ok(entries) = fs::read_dir(&self.study_dir) else {
            return Vec::new();
        };
        let threshold = since.unwrap_or(0);
        let mut states = Vec::new();
        for entry in entries.flatten() {
            let path = entry.path();
            if !path.is_file() {
                continue;
            }
            let Some(file_name) = path.file_name().and_then(|n| n.to_str()) else {
                continue;
            };
            if file_name.starts_with('.') {
                continue;
            }
            let Some(video_id) = file_name.strip_suffix(".json") else {
                continue;
            };
            if !is_safe_video_id(video_id) {
                continue;
            }
            let Some(state) = self.read_one_locked(video_id) else {
                continue;
            };
            if threshold == 0 || state.updated_at > threshold {
                states.push(state);
            }
        }
        states.sort_by(|a, b| {
            b.updated_at
                .cmp(&a.updated_at)
                .then_with(|| a.video_id.cmp(&b.video_id))
        });
        states
    }

    pub fn merge_and_save(
        &self,
        incoming: SyncedStudyState,
    ) -> Result<SyncedStudyState, String> {
        if !is_safe_video_id(&incoming.video_id) {
            return Err("invalid_video_id".to_string());
        }
        let _guard = self.io_lock.lock().unwrap();
        self.merge_and_save_locked(incoming)
    }

    pub fn merge_batch(&self, incoming: Vec<SyncedStudyState>) -> Vec<SyncedStudyState> {
        let _guard = self.io_lock.lock().unwrap();
        let mut results = Vec::new();
        for item in incoming.into_iter().take(MAX_SYNC_STATES_PER_REQUEST) {
            if let Ok(merged) = self.merge_and_save_locked(item) {
                results.push(merged);
            }
        }
        results
    }
}
