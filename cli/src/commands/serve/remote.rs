//! Real-time Group remote playback control types and thread-safe WebSocket broker.

use crate::commands::serve::catalog::now_secs;
use crate::commands::serve::group::{DeviceRole, NowPlayingPresence};
use crate::commands::serve::util::is_safe_video_id;
use serde::{Deserialize, Serialize};
use serde_json::json;
use std::collections::HashMap;
use std::sync::{mpsc, Arc, Mutex};

pub type HubEventCallback = Arc<dyn Fn(serde_json::Value) + Send + Sync>;

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum RemoteAction {
    Play,
    Pause,
    TogglePlay,
    Seek,
    NextSentence,
    PrevSentence,
    SetRate,
    #[serde(rename = "toggleABLoop")]
    ToggleABLoop,
    OpenVideo,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct RemoteControlCommand {
    pub command_id: String,
    #[serde(default)]
    pub from_device_id: String,
    #[serde(default)]
    pub from_device_name: String,
    pub target_device_id: String,
    pub action: RemoteAction,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub position_sec: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub rate: Option<f64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub video_id: Option<String>,
    #[serde(default)]
    pub sent_at: u64,
}

fn default_playback_rate() -> f64 {
    1.0
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct RemotePlaybackState {
    #[serde(default)]
    pub device_id: String,
    #[serde(default)]
    pub device_name: String,
    #[serde(default)]
    pub role: DeviceRole,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub video_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub title: Option<String>,
    #[serde(default)]
    pub is_playing: bool,
    #[serde(default)]
    pub position_sec: f64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub duration_sec: Option<f64>,
    #[serde(default = "default_playback_rate")]
    pub rate: f64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sentence_index: Option<usize>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub total_sentences: Option<usize>,
    #[serde(default)]
    pub ab_loop_active: bool,
    #[serde(default)]
    pub updated_at: u64,
}

impl RemotePlaybackState {
    pub fn to_now_playing_presence(&self) -> Option<NowPlayingPresence> {
        let video_id = self
            .video_id
            .as_deref()
            .map(str::trim)
            .filter(|id| is_safe_video_id(id))?;
        Some(NowPlayingPresence {
            device_id: self.device_id.clone(),
            device_name: self.device_name.clone(),
            role: self.role,
            video_id: video_id.to_string(),
            title: self.title.clone().unwrap_or_default(),
            position_sec: if self.position_sec.is_finite() && self.position_sec >= 0.0 {
                self.position_sec
            } else {
                0.0
            },
            duration_sec: self.duration_sec.filter(|d| d.is_finite() && *d >= 0.0),
            is_playing: self.is_playing,
            updated_at: if self.updated_at > 0 {
                self.updated_at
            } else {
                now_secs()
            },
        })
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum RemoteEnvelope {
    Command(RemoteControlCommand),
    State {
        state: RemotePlaybackState,
    },
    StateSnapshot {
        states: Vec<RemotePlaybackState>,
    },
    #[serde(rename_all = "camelCase")]
    Ack {
        command_id: String,
        target_device_id: String,
        delivered: bool,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        reason: Option<String>,
    },
    Error {
        message: String,
    },
}

struct PeerConnection {
    conn_id: u64,
    tx: mpsc::Sender<String>,
}

#[derive(Default)]
struct BrokerInner {
    next_conn_id: u64,
    peers: HashMap<String, Vec<PeerConnection>>,
    states: HashMap<String, RemotePlaybackState>,
}

pub struct RemoteBroker {
    inner: Mutex<BrokerInner>,
    on_hub_event: Option<HubEventCallback>,
}

fn sorted_states(map: &HashMap<String, RemotePlaybackState>) -> Vec<RemotePlaybackState> {
    let mut out: Vec<RemotePlaybackState> = map.values().cloned().collect();
    out.sort_by(|a, b| {
        b.updated_at
            .cmp(&a.updated_at)
            .then_with(|| a.device_id.cmp(&b.device_id))
    });
    out
}

impl RemoteBroker {
    pub fn new(on_hub_event: Option<HubEventCallback>) -> Self {
        Self {
            inner: Mutex::new(BrokerInner::default()),
            on_hub_event,
        }
    }

    pub fn noop() -> Self {
        Self::new(None)
    }

    pub fn register_client(
        &self,
        device_id: &str,
    ) -> (u64, mpsc::Receiver<String>, Vec<RemotePlaybackState>) {
        let mut guard = self.inner.lock().unwrap();
        guard.next_conn_id = guard.next_conn_id.saturating_add(1);
        let conn_id = guard.next_conn_id;
        let (tx, rx) = mpsc::channel();
        guard
            .peers
            .entry(device_id.to_string())
            .or_default()
            .push(PeerConnection { conn_id, tx });
        let snapshot = sorted_states(&guard.states);
        (conn_id, rx, snapshot)
    }

    pub fn unregister_client(&self, device_id: &str, conn_id: u64) {
        let mut guard = self.inner.lock().unwrap();
        let remove_entry = if let Some(list) = guard.peers.get_mut(device_id) {
            list.retain(|conn| conn.conn_id != conn_id);
            list.is_empty()
        } else {
            false
        };
        if remove_entry {
            guard.peers.remove(device_id);
        }
    }

    pub fn route_command(
        &self,
        cmd: RemoteControlCommand,
        hub_device_id: &str,
    ) -> (bool, Option<String>) {
        if cmd.target_device_id == hub_device_id {
            if let Some(cb) = &self.on_hub_event {
                cb(json!({
                    "v": 1,
                    "type": "remote_command",
                    "command": cmd,
                }));
            }
            return (true, None);
        }

        let target_id = cmd.target_device_id.clone();
        let Ok(payload) = serde_json::to_string(&RemoteEnvelope::Command(cmd)) else {
            return (false, Some("serialize_error".to_string()));
        };

        let mut guard = self.inner.lock().unwrap();
        let mut delivered = false;
        let remove_entry = if let Some(list) = guard.peers.get_mut(&target_id) {
            list.retain(|conn| {
                if conn.tx.send(payload.clone()).is_ok() {
                    delivered = true;
                    true
                } else {
                    false
                }
            });
            list.is_empty()
        } else {
            false
        };
        if remove_entry {
            guard.peers.remove(&target_id);
        }

        if delivered {
            (true, None)
        } else {
            (false, Some("target_offline".to_string()))
        }
    }

    pub fn update_state(&self, mut state: RemotePlaybackState) {
        if !state.position_sec.is_finite() || state.position_sec < 0.0 {
            state.position_sec = 0.0;
        }
        if !state.rate.is_finite() || state.rate <= 0.0 {
            state.rate = 1.0;
        }
        if let Some(dur) = state.duration_sec {
            if !dur.is_finite() || dur < 0.0 {
                state.duration_sec = None;
            }
        }
        if state.updated_at == 0 {
            state.updated_at = now_secs();
        }

        let sender_id = state.device_id.clone();
        let broadcast_json = serde_json::to_string(&RemoteEnvelope::State {
            state: state.clone(),
        })
        .ok();

        let all_states = {
            let mut guard = self.inner.lock().unwrap();
            guard.states.insert(sender_id.clone(), state);
            if let Some(msg) = broadcast_json {
                guard.peers.retain(|peer_id, conns| {
                    if peer_id == &sender_id {
                        return !conns.is_empty();
                    }
                    conns.retain(|conn| conn.tx.send(msg.clone()).is_ok());
                    !conns.is_empty()
                });
            }
            sorted_states(&guard.states)
        };

        if let Some(cb) = &self.on_hub_event {
            cb(json!({
                "v": 1,
                "type": "remote_states",
                "states": all_states,
            }));
        }
    }

    pub fn clear_state(&self, device_id: &str) {
        let all_states = {
            let mut guard = self.inner.lock().unwrap();
            if guard.states.remove(device_id).is_none() {
                return;
            }
            let snapshot = sorted_states(&guard.states);
            if let Ok(msg) = serde_json::to_string(&RemoteEnvelope::StateSnapshot {
                states: snapshot.clone(),
            }) {
                guard.peers.retain(|peer_id, conns| {
                    if peer_id == device_id {
                        return !conns.is_empty();
                    }
                    conns.retain(|conn| conn.tx.send(msg.clone()).is_ok());
                    !conns.is_empty()
                });
            }
            snapshot
        };

        if let Some(cb) = &self.on_hub_event {
            cb(json!({
                "v": 1,
                "type": "remote_states",
                "states": all_states,
            }));
        }
    }

    /// Immediately drops all WebSocket senders for a revoked/removed device and clears its state
    /// so it stops receiving future playback state broadcasts.
    pub fn disconnect_device(&self, device_id: &str) {
        {
            let mut guard = self.inner.lock().unwrap();
            guard.peers.remove(device_id);
        }
        self.clear_state(device_id);
    }

    /// Immediately drops all connected WebSocket peers and clears remote peer states
    /// (preserving only `keep_device_id`, e.g. the local hub after a group key reset).
    pub fn disconnect_all(&self, keep_device_id: Option<&str>) {
        let all_states = {
            let mut guard = self.inner.lock().unwrap();
            guard.peers.clear();
            if let Some(keep) = keep_device_id {
                guard.states.retain(|id, _| id == keep);
            } else {
                guard.states.clear();
            }
            sorted_states(&guard.states)
        };
        if let Some(cb) = &self.on_hub_event {
            cb(json!({
                "v": 1,
                "type": "remote_states",
                "states": all_states,
            }));
        }
    }

    pub fn states_snapshot(&self) -> Vec<RemotePlaybackState> {
        let guard = self.inner.lock().unwrap();
        sorted_states(&guard.states)
    }
}
