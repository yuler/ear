//! Group v2 operations on `MirrorState`: join, transitive HMAC verification, gossip sync, revocation, key reset, and endpoints.

use crate::commands::serve::auth::{verify_signed_request, AuthError, SignedRequestHeaders};
use crate::commands::serve::catalog::now_secs;
use crate::commands::serve::crypto::generate_hex_secret;
use crate::commands::serve::group::{
    is_device_revoked, merge_members, merge_revocations, sanitize_inventory, DeviceRole,
    GroupJoinPayload, GroupMember, GroupSyncRequest, RevokedDevice, MAX_MEMBER_ENDPOINTS,
};
use crate::commands::serve::lan::{build_server_endpoints, parse_manual_endpoint, DeviceEndpoint};
use crate::commands::serve::state::{MirrorState, PairError, PairedDevice};
use std::collections::HashMap;

impl MirrorState {
    pub fn rebuild_endpoints(&mut self) {
        self.endpoints = build_server_endpoints(
            &self.host,
            self.port,
            self.tailscale_ip.as_deref(),
            self.manual_endpoint.as_deref(),
        );
    }

    pub fn set_tailscale_ip(&mut self, ip: Option<String>) {
        self.tailscale_ip = ip.map(|s| s.trim().to_string()).filter(|s| !s.is_empty());
        self.rebuild_endpoints();
    }

    pub fn set_manual_endpoint(&mut self, url: Option<String>) {
        self.manual_endpoint = url
            .map(|s| s.trim().to_string())
            .filter(|s| parse_manual_endpoint(s).is_some());
        self.rebuild_endpoints();
        let _ = self.persist();
    }

    pub fn host_member(&self, now: u64, library_count: usize) -> GroupMember {
        GroupMember {
            id: self.server_id.clone(),
            name: self.server_name.clone(),
            role: self.role,
            endpoints: self.endpoints.clone(),
            joined_at: 0,
            last_seen_at: now,
            synced_count: library_count,
            total_count: library_count,
            background: false,
            online: true,
            inventory: Vec::new(),
            inventory_updated_at: None,
        }
    }

    pub fn group_members(&self, now: u64, library_count: usize) -> Vec<GroupMember> {
        self.devices
            .iter()
            .filter(|d| !is_device_revoked(&self.revocations, &d.id))
            .map(|d| d.to_group_member(now, library_count))
            .collect()
    }

    pub fn join_group(
        &mut self,
        code: &str,
        device_name: &str,
        device_id: Option<&str>,
        role: DeviceRole,
        endpoints: Vec<DeviceEndpoint>,
        library_count: usize,
    ) -> Result<GroupJoinPayload, PairError> {
        self.join_group_at(
            now_secs(),
            code,
            device_name,
            device_id,
            role,
            endpoints,
            library_count,
        )
    }

    #[allow(clippy::too_many_arguments)]
    pub fn join_group_at(
        &mut self,
        now: u64,
        code: &str,
        device_name: &str,
        device_id: Option<&str>,
        role: DeviceRole,
        endpoints: Vec<DeviceEndpoint>,
        library_count: usize,
    ) -> Result<GroupJoinPayload, PairError> {
        self.validate_pair_code_at(now, code)?;

        let id = match device_id
            .map(str::trim)
            .filter(|s| !s.is_empty() && s.len() <= 64 && *s != self.server_id)
        {
            Some(existing) => existing.to_owned(),
            None => format!(
                "dev-{}",
                generate_hex_secret(8).map_err(PairError::EntropyUnavailable)?
            ),
        };
        let clean_name = {
            let trimmed = device_name.trim();
            if trimmed.is_empty() {
                "iPhone".to_string()
            } else {
                trimmed.chars().take(64).collect()
            }
        };

        // Owner-approved fresh 4-digit pairing clears any stale revocation for this device.
        self.revocations.retain(|r| r.device_id != id);
        self.devices.retain(|d| d.id != id);

        let dev = PairedDevice::new_group_device(
            id.clone(),
            clean_name,
            role,
            endpoints.into_iter().take(MAX_MEMBER_ENDPOINTS).collect(),
            now,
            library_count,
        );
        self.devices.insert(0, dev);
        self.pair_failed_attempts = 0;
        self.pair_locked = false;
        self.code.clear();
        self.code_expires_at = 0;
        let _ = self.rotate_code_at(now);
        let _ = self.persist();

        Ok(GroupJoinPayload {
            group_id: self.group_id.clone(),
            group_name: self.group_name.clone(),
            group_secret: self.group_secret.clone(),
            key_version: self.group_key_version,
            device_id: id,
            host_device: self.host_member(now, library_count),
            members: self.group_members(now, library_count),
            revocations: self.revocations.clone(),
        })
    }

    pub fn verify_group_request(
        &mut self,
        headers: &HashMap<String, String>,
        method: &str,
        path: &str,
        body: &[u8],
    ) -> Result<SignedRequestHeaders, AuthError> {
        self.verify_group_request_at(headers, method, path, body, now_secs())
    }

    pub fn verify_group_request_at(
        &mut self,
        headers: &HashMap<String, String>,
        method: &str,
        path: &str,
        body: &[u8],
        now: u64,
    ) -> Result<SignedRequestHeaders, AuthError> {
        let parsed = verify_signed_request(
            headers,
            method,
            path,
            body,
            &self.group_id,
            &self.group_secret,
            |id| is_device_revoked(&self.revocations, id),
            &self.nonce_cache,
            now,
        )?;

        if parsed.device_id != self.server_id {
            if let Some(dev) = self.devices.iter_mut().find(|d| d.id == parsed.device_id) {
                dev.last_seen_at = now;
            } else {
                // Transitive trust: valid groupSecret signature from an unrevoked unseen device.
                self.devices.insert(
                    0,
                    PairedDevice::new_group_device(
                        parsed.device_id.clone(),
                        "Group Device".to_string(),
                        DeviceRole::Mobile,
                        Vec::new(),
                        now,
                        0,
                    ),
                );
                let _ = self.persist();
            }
        }

        Ok(parsed)
    }

    pub fn sync_group(
        &mut self,
        caller_id: &str,
        req: GroupSyncRequest,
        library_count: usize,
    ) -> (GroupMember, Vec<GroupMember>, Vec<RevokedDevice>) {
        self.sync_group_at(now_secs(), caller_id, req, library_count)
    }

    pub fn sync_group_at(
        &mut self,
        now: u64,
        caller_id: &str,
        req: GroupSyncRequest,
        library_count: usize,
    ) -> (GroupMember, Vec<GroupMember>, Vec<RevokedDevice>) {
        let filtered_revocations: Vec<RevokedDevice> = req
            .revocations
            .unwrap_or_default()
            .into_iter()
            .filter(|r| r.device_id != self.server_id)
            .collect();
        merge_revocations(&mut self.revocations, &filtered_revocations);
        self.devices
            .retain(|d| !is_device_revoked(&self.revocations, &d.id));

        if caller_id != self.server_id && !is_device_revoked(&self.revocations, caller_id) {
            if let Some(dev) = self.devices.iter_mut().find(|d| d.id == caller_id) {
                dev.last_seen_at = now;
                if let Some(name) = req
                    .device_name
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                {
                    dev.name = name.chars().take(64).collect();
                }
                if let Some(role) = req.role {
                    dev.role = role;
                }
                if let Some(endpoints) = req.endpoints {
                    dev.endpoints = endpoints.into_iter().take(MAX_MEMBER_ENDPOINTS).collect();
                }
                if let Some(synced) = req.synced_count {
                    dev.synced_count = synced;
                }
                if let Some(total) = req.total_count {
                    dev.total_count = total;
                }
                if let Some(bg) = req.background {
                    dev.background = bg;
                }
                if let Some(items) = req.items {
                    dev.inventory = sanitize_inventory(items);
                    dev.inventory_updated_at = Some(now);
                }
            }
        }

        let token_map: HashMap<String, String> = self
            .devices
            .iter()
            .map(|d| (d.id.clone(), d.token_sha256.clone()))
            .collect();
        let incoming_members = req.members.unwrap_or_default();
        let mut local_members = self.group_members(now, library_count);
        merge_members(
            &mut local_members,
            &incoming_members,
            &self.revocations,
            &self.server_id,
        );
        self.devices = local_members
            .iter()
            .map(|m| {
                let tok = token_map.get(&m.id).cloned().unwrap_or_default();
                PairedDevice::from_group_member(m, tok)
            })
            .collect();

        let _ = self.persist();
        (
            self.host_member(now, library_count),
            self.group_members(now, library_count),
            self.revocations.clone(),
        )
    }

    pub fn revoke_device(&mut self, target_id: &str, revoked_by: &str) -> bool {
        let target = target_id.trim();
        if target.is_empty() || target.len() > 64 || target == self.server_id {
            return false;
        }
        let now = now_secs();
        self.devices.retain(|d| d.id != target);
        let by: String = revoked_by.trim().chars().take(64).collect();
        if let Some(existing) = self.revocations.iter_mut().find(|r| r.device_id == target) {
            existing.version = existing.version.saturating_add(1);
            existing.revoked_at = now;
            if !by.is_empty() {
                existing.revoked_by = by;
            }
        } else {
            self.revocations.push(RevokedDevice {
                device_id: target.to_string(),
                revoked_at: now,
                revoked_by: by,
                version: 1,
            });
        }
        let _ = self.persist();
        true
    }

    pub fn reset_group_key(&mut self) -> Result<(), String> {
        self.group_secret = generate_hex_secret(32)?;
        self.group_key_version = self.group_key_version.saturating_add(1).max(1);
        self.devices.clear();
        self.revocations.clear();
        self.nonce_cache.clear();
        self.reopen_pairing()?;
        let _ = self.persist();
        Ok(())
    }
}
