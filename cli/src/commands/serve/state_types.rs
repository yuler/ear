//! Persisted and public state data types for `MirrorState`.

use crate::commands::serve::group::{
    DeviceInventoryItem, DeviceRole, GroupMember, NowPlayingPresence, RevokedDevice,
};
use crate::commands::serve::lan::DeviceEndpoint;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PairError {
    Locked,
    CodeExpired,
    InvalidCode { attempts_remaining: u32 },
    EntropyUnavailable(String),
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PairedDevice {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub role: DeviceRole,
    #[serde(default)]
    pub endpoints: Vec<DeviceEndpoint>,
    #[serde(default)]
    pub token_sha256: String,
    /// Legacy plaintext token accepted only during one-time migration on load; never written back.
    #[serde(default, skip_serializing)]
    pub(crate) token: Option<String>,
    pub paired_at: u64,
    pub last_seen_at: u64,
    pub synced_count: usize,
    pub total_count: usize,
    pub background: bool,
    #[serde(default)]
    pub inventory: Vec<DeviceInventoryItem>,
    #[serde(default)]
    pub inventory_updated_at: Option<u64>,
}

impl PairedDevice {
    pub(crate) fn new_group_device(
        id: String,
        name: String,
        role: DeviceRole,
        endpoints: Vec<DeviceEndpoint>,
        now: u64,
        total_count: usize,
    ) -> Self {
        Self {
            id,
            name,
            role,
            endpoints,
            token_sha256: String::new(),
            token: None,
            paired_at: now,
            last_seen_at: now,
            synced_count: 0,
            total_count,
            background: false,
            inventory: Vec::new(),
            inventory_updated_at: None,
        }
    }

    pub fn to_group_member(&self, now: u64, library_count: usize) -> GroupMember {
        GroupMember {
            id: self.id.clone(),
            name: self.name.clone(),
            role: self.role,
            endpoints: self.endpoints.clone(),
            joined_at: self.paired_at,
            last_seen_at: self.last_seen_at,
            synced_count: self.synced_count,
            total_count: if self.total_count > 0 {
                self.total_count
            } else {
                library_count
            },
            background: self.background,
            online: now.saturating_sub(self.last_seen_at) <= 60,
            inventory: self.inventory.clone(),
            inventory_updated_at: self.inventory_updated_at,
        }
    }

    pub fn from_group_member(m: &GroupMember, token_sha256: String) -> Self {
        Self {
            id: m.id.clone(),
            name: m.name.clone(),
            role: m.role,
            endpoints: m.endpoints.clone(),
            token_sha256,
            token: None,
            paired_at: m.joined_at,
            last_seen_at: m.last_seen_at,
            synced_count: m.synced_count,
            total_count: m.total_count,
            background: m.background,
            inventory: m.inventory.clone(),
            inventory_updated_at: m.inventory_updated_at,
        }
    }
}

#[derive(Debug, Clone)]
pub struct PairIssuedDevice {
    pub device: PairedDevice,
    pub token: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PublicDevice {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub role: DeviceRole,
    #[serde(default)]
    pub endpoints: Vec<DeviceEndpoint>,
    pub paired_at: u64,
    pub last_seen_at: u64,
    pub synced_count: usize,
    pub total_count: usize,
    pub background: bool,
    pub online: bool,
    #[serde(default)]
    pub inventory: Vec<DeviceInventoryItem>,
    #[serde(default)]
    pub inventory_updated_at: Option<u64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PersistedMirrorState {
    pub server_id: String,
    pub server_name: String,
    #[serde(default)]
    pub group_id: String,
    #[serde(default)]
    pub group_name: String,
    #[serde(default)]
    pub group_secret: String,
    #[serde(default)]
    pub group_key_version: u64,
    #[serde(default)]
    pub role: DeviceRole,
    #[serde(default)]
    pub endpoints: Vec<DeviceEndpoint>,
    #[serde(default)]
    pub manual_endpoint: Option<String>,
    #[serde(default)]
    pub revocations: Vec<RevokedDevice>,
    #[serde(default)]
    pub devices: Vec<PairedDevice>,
    /// Last port that actually bound. `0` on files written before the window existed.
    #[serde(default)]
    pub port: u16,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ServerSnapshot {
    pub server_id: String,
    pub server_name: String,
    pub short_name: String,
    pub group_id: String,
    pub group_name: String,
    pub group_key_version: u64,
    pub role: DeviceRole,
    pub host: String,
    pub port: u16,
    pub endpoints: Vec<DeviceEndpoint>,
    pub manual_endpoint: Option<String>,
    pub code: String,
    pub code_expires_at: u64,
    pub pair_url: String,
    pub pair_locked: bool,
    pub pair_locked_until: Option<u64>,
    pub pair_attempts_remaining: u32,
    pub library_count: usize,
    pub devices: Vec<PublicDevice>,
    pub revoked_device_ids: Vec<String>,
    pub active_sessions: Vec<NowPlayingPresence>,
}
