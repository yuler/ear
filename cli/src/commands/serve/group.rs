//! Group roster, device roles, revocation tombstones, and monotonic gossip merge helpers.

use crate::commands::serve::lan::DeviceEndpoint;
use crate::commands::serve::util::is_safe_video_id;
use serde::{Deserialize, Serialize};

pub const MAX_DEVICE_INVENTORY_ITEMS: usize = 2000;
pub const MAX_MEMBER_ENDPOINTS: usize = 16;
pub const MAX_GROUP_MEMBERS: usize = 128;
pub const MAX_REVOCATIONS: usize = 1024;
pub const NOW_PLAYING_TTL_SECS: u64 = 90;

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "camelCase")]
pub enum DeviceRole {
    Hub,
    #[default]
    Mobile,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct DeviceInventoryItem {
    pub video_id: String,
    pub title: String,
    #[serde(default)]
    pub thumbnail_url: String,
    #[serde(default)]
    pub url: Option<String>,
    #[serde(default)]
    pub duration_ms: Option<u64>,
    #[serde(default)]
    pub has_captions: bool,
    #[serde(default)]
    pub has_secondary_captions: bool,
    #[serde(default)]
    pub subtitle_label: Option<String>,
    #[serde(default)]
    pub subtitle_is_auto: Option<bool>,
    #[serde(default)]
    pub secondary_subtitle_label: Option<String>,
    #[serde(default)]
    pub secondary_subtitle_is_auto: Option<bool>,
    #[serde(default)]
    pub captions_sha256: Option<String>,
    #[serde(default)]
    pub secondary_captions_sha256: Option<String>,
    #[serde(default)]
    pub updated_at: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct GroupMember {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub role: DeviceRole,
    #[serde(default)]
    pub endpoints: Vec<DeviceEndpoint>,
    #[serde(default)]
    pub joined_at: u64,
    #[serde(default)]
    pub last_seen_at: u64,
    #[serde(default)]
    pub synced_count: usize,
    #[serde(default)]
    pub total_count: usize,
    #[serde(default)]
    pub background: bool,
    #[serde(default)]
    pub online: bool,
    #[serde(default)]
    pub inventory: Vec<DeviceInventoryItem>,
    #[serde(default)]
    pub inventory_updated_at: Option<u64>,
}

fn default_revocation_version() -> u64 {
    1
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct RevokedDevice {
    pub device_id: String,
    pub revoked_at: u64,
    pub revoked_by: String,
    #[serde(default = "default_revocation_version")]
    pub version: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GroupJoinPayload {
    pub group_id: String,
    pub group_name: String,
    pub group_secret: String,
    pub key_version: u64,
    pub device_id: String,
    pub host_device: GroupMember,
    pub members: Vec<GroupMember>,
    pub revocations: Vec<RevokedDevice>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct NowPlayingPresence {
    #[serde(default)]
    pub device_id: String,
    #[serde(default)]
    pub device_name: String,
    #[serde(default)]
    pub role: DeviceRole,
    pub video_id: String,
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub position_sec: f64,
    #[serde(default)]
    pub duration_sec: Option<f64>,
    #[serde(default)]
    pub is_playing: bool,
    #[serde(default)]
    pub updated_at: u64,
}

fn deserialize_null_default<'de, D, T>(deserializer: D) -> Result<T, D::Error>
where
    T: Default + Deserialize<'de>,
    D: serde::Deserializer<'de>,
{
    Ok(Option::deserialize(deserializer)?.unwrap_or_default())
}

#[derive(Debug, Clone, Default, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GroupSyncRequest {
    #[serde(default)]
    pub device_name: Option<String>,
    #[serde(default)]
    pub role: Option<DeviceRole>,
    #[serde(default)]
    pub endpoints: Option<Vec<DeviceEndpoint>>,
    #[serde(default)]
    pub synced_count: Option<usize>,
    #[serde(default)]
    pub total_count: Option<usize>,
    #[serde(default)]
    pub background: Option<bool>,
    #[serde(default, alias = "inventory")]
    pub items: Option<Vec<DeviceInventoryItem>>,
    #[serde(default)]
    pub members: Option<Vec<GroupMember>>,
    #[serde(default)]
    pub revocations: Option<Vec<RevokedDevice>>,
    #[serde(default)]
    pub now_playing: Option<NowPlayingPresence>,
    #[serde(default, deserialize_with = "deserialize_null_default")]
    pub clear_now_playing: bool,
}

pub fn sanitize_inventory(items: Vec<DeviceInventoryItem>) -> Vec<DeviceInventoryItem> {
    let mut clean: Vec<DeviceInventoryItem> = items
        .into_iter()
        .filter(|item| is_safe_video_id(&item.video_id))
        .take(MAX_DEVICE_INVENTORY_ITEMS)
        .collect();
    clean.sort_by(|a, b| b.updated_at.cmp(&a.updated_at));
    clean
}

pub fn is_device_revoked(revocations: &[RevokedDevice], device_id: &str) -> bool {
    revocations.iter().any(|r| r.device_id == device_id)
}

/// Monotonic gossip merge for revocation tombstones:
/// union by `device_id`, keeping max `version` and `revoked_at`.
pub fn merge_revocations(local: &mut Vec<RevokedDevice>, incoming: &[RevokedDevice]) -> bool {
    let mut changed = false;
    for inc in incoming {
        let id = inc.device_id.trim();
        if id.is_empty() || id.len() > 64 {
            continue;
        }
        if let Some(existing) = local.iter_mut().find(|r| r.device_id == id) {
            let incoming_newer = inc.version > existing.version
                || (inc.version == existing.version && inc.revoked_at > existing.revoked_at);
            if inc.version > existing.version {
                existing.version = inc.version;
                changed = true;
            }
            if inc.revoked_at > existing.revoked_at {
                existing.revoked_at = inc.revoked_at;
                changed = true;
            }
            if incoming_newer && !inc.revoked_by.trim().is_empty() {
                existing.revoked_by = inc.revoked_by.trim().chars().take(64).collect();
                changed = true;
            }
        } else if local.len() < MAX_REVOCATIONS {
            local.push(RevokedDevice {
                device_id: id.to_string(),
                revoked_at: inc.revoked_at,
                revoked_by: inc.revoked_by.trim().chars().take(64).collect(),
                version: inc.version.max(1),
            });
            changed = true;
        }
    }
    changed
}

/// Monotonic gossip merge for peer members:
/// excludes revoked devices and `self_id`, merges newer `last_seen_at`, non-empty `endpoints`,
/// and newer `inventory`.
pub fn merge_members(
    local: &mut Vec<GroupMember>,
    incoming: &[GroupMember],
    revocations: &[RevokedDevice],
    self_id: &str,
) -> bool {
    let before_len = local.len();
    local.retain(|m| m.id != self_id && !is_device_revoked(revocations, &m.id));
    let mut changed = local.len() != before_len;

    for inc in incoming {
        let id = inc.id.trim();
        if id.is_empty() || id.len() > 64 || id == self_id || is_device_revoked(revocations, id) {
            continue;
        }
        let clean_name: String = {
            let t = inc.name.trim();
            if t.is_empty() {
                "Group Device".to_string()
            } else {
                t.chars().take(64).collect()
            }
        };
        let clean_endpoints: Vec<DeviceEndpoint> = inc
            .endpoints
            .iter()
            .take(MAX_MEMBER_ENDPOINTS)
            .cloned()
            .collect();

        if let Some(existing) = local.iter_mut().find(|m| m.id == id) {
            if inc.joined_at > 0 && (existing.joined_at == 0 || inc.joined_at < existing.joined_at)
            {
                existing.joined_at = inc.joined_at;
                changed = true;
            }
            if inc.last_seen_at > existing.last_seen_at {
                existing.last_seen_at = inc.last_seen_at;
                if !inc.name.trim().is_empty() {
                    existing.name = clean_name;
                }
                existing.role = inc.role;
                if !clean_endpoints.is_empty() {
                    existing.endpoints = clean_endpoints;
                }
                existing.synced_count = inc.synced_count;
                existing.total_count = inc.total_count;
                existing.background = inc.background;
                changed = true;
            } else if existing.endpoints.is_empty() && !clean_endpoints.is_empty() {
                existing.endpoints = clean_endpoints;
                changed = true;
            }

            if inc.inventory_updated_at > existing.inventory_updated_at {
                existing.inventory = sanitize_inventory(inc.inventory.clone());
                existing.inventory_updated_at = inc.inventory_updated_at;
                changed = true;
            }
        } else if local.len() < MAX_GROUP_MEMBERS {
            local.push(GroupMember {
                id: id.to_string(),
                name: clean_name,
                role: inc.role,
                endpoints: clean_endpoints,
                joined_at: inc.joined_at,
                last_seen_at: inc.last_seen_at,
                synced_count: inc.synced_count,
                total_count: inc.total_count,
                background: inc.background,
                online: inc.online,
                inventory: sanitize_inventory(inc.inventory.clone()),
                inventory_updated_at: inc.inventory_updated_at,
            });
            changed = true;
        }
    }

    changed
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::commands::serve::lan::EndpointKind;

    fn sample_member(id: &str, name: &str, last_seen_at: u64) -> GroupMember {
        GroupMember {
            id: id.to_string(),
            name: name.to_string(),
            role: DeviceRole::Mobile,
            endpoints: Vec::new(),
            joined_at: 100,
            last_seen_at,
            synced_count: 1,
            total_count: 2,
            background: false,
            online: true,
            inventory: Vec::new(),
            inventory_updated_at: None,
        }
    }

    #[test]
    fn merge_revocations_is_monotonic_by_version_and_timestamp() {
        let mut local = vec![RevokedDevice {
            device_id: "dev-1".to_string(),
            revoked_at: 100,
            revoked_by: "hub-a".to_string(),
            version: 1,
        }];
        let incoming = vec![
            RevokedDevice {
                device_id: "dev-1".to_string(),
                revoked_at: 200,
                revoked_by: "hub-b".to_string(),
                version: 2,
            },
            RevokedDevice {
                device_id: "dev-2".to_string(),
                revoked_at: 150,
                revoked_by: "hub-b".to_string(),
                version: 1,
            },
        ];
        assert!(merge_revocations(&mut local, &incoming));
        assert_eq!(local.len(), 2);
        let d1 = local.iter().find(|r| r.device_id == "dev-1").unwrap();
        assert_eq!(d1.version, 2);
        assert_eq!(d1.revoked_at, 200);
        assert_eq!(d1.revoked_by, "hub-b");

        // Older incoming tombstone must not downgrade existing version
        let stale = vec![RevokedDevice {
            device_id: "dev-1".to_string(),
            revoked_at: 50,
            revoked_by: "old".to_string(),
            version: 1,
        }];
        assert!(!merge_revocations(&mut local, &stale));
        assert_eq!(local.iter().find(|r| r.device_id == "dev-1").unwrap().version, 2);
    }

    #[test]
    fn merge_members_filters_self_and_revoked_and_keeps_newer_state() {
        let mut local = vec![
            sample_member("dev-a", "Old iPhone", 100),
            sample_member("dev-revoked", "Stolen iPad", 120),
        ];
        let revocations = vec![RevokedDevice {
            device_id: "dev-revoked".to_string(),
            revoked_at: 130,
            revoked_by: "hub-self".to_string(),
            version: 1,
        }];
        let mut updated_a = sample_member("dev-a", "New iPhone", 200);
        updated_a.endpoints.push(DeviceEndpoint {
            kind: EndpointKind::Lan,
            scheme: "http".to_string(),
            host: "192.168.1.9".to_string(),
            port: 32783,
            label: None,
        });
        let incoming = vec![
            sample_member("hub-self", "Self Hub", 500),
            sample_member("dev-revoked", "Zombie iPad", 500),
            updated_a,
            sample_member("dev-b", "Peer Mac", 180),
        ];

        assert!(merge_members(&mut local, &incoming, &revocations, "hub-self"));
        assert_eq!(local.len(), 2);
        assert!(local.iter().all(|m| m.id != "hub-self" && m.id != "dev-revoked"));
        let dev_a = local.iter().find(|m| m.id == "dev-a").unwrap();
        assert_eq!(dev_a.name, "New iPhone");
        assert_eq!(dev_a.last_seen_at, 200);
        assert_eq!(dev_a.endpoints.len(), 1);
    }
}
