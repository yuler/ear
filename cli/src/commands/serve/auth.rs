//! HMAC-SHA256 request authentication and anti-replay nonce tracking for Group v2 API.

use crate::commands::serve::crypto::{constant_time_eq, hmac_sha256_hex, sha256_bytes};
use std::collections::HashMap;
use std::sync::Mutex;

pub const MAX_TIMESTAMP_SKEW_SECS: u64 = 300;
pub const NONCE_TTL_SECS: u64 = 300;
pub const MAX_NONCE_ENTRIES: usize = 4096;

pub const HEADER_GROUP_ID: &str = "x-ear-group-id";
pub const HEADER_DEVICE_ID: &str = "x-ear-device-id";
pub const HEADER_TIMESTAMP: &str = "x-ear-timestamp";
pub const HEADER_NONCE: &str = "x-ear-nonce";
pub const HEADER_SIGNATURE: &str = "x-ear-signature";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AuthError {
    MissingHeaders,
    InvalidTimestamp,
    ReplayDetected,
    GroupMismatch,
    DeviceRevoked,
    InvalidSignature,
}

impl AuthError {
    pub fn error_code(self) -> &'static str {
        match self {
            AuthError::MissingHeaders => "missing_headers",
            AuthError::InvalidTimestamp => "invalid_timestamp",
            AuthError::ReplayDetected => "replay_detected",
            AuthError::GroupMismatch => "group_mismatch",
            AuthError::DeviceRevoked => "revoked",
            AuthError::InvalidSignature => "invalid_signature",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SignedRequestHeaders {
    pub group_id: String,
    pub device_id: String,
    pub timestamp: u64,
    pub nonce: String,
    pub signature: String,
}

impl SignedRequestHeaders {
    /// Extract signed request headers from lowercased HTTP header map.
    pub fn from_headers(headers: &HashMap<String, String>) -> Result<Self, AuthError> {
        let get_non_empty = |key: &str, max_len: usize| -> Result<String, AuthError> {
            let val = headers
                .get(key)
                .map(|s| s.trim())
                .filter(|s| !s.is_empty() && s.len() <= max_len)
                .ok_or(AuthError::MissingHeaders)?;
            Ok(val.to_string())
        };

        let group_id = get_non_empty(HEADER_GROUP_ID, 128)?;
        let device_id = get_non_empty(HEADER_DEVICE_ID, 64)?;
        let ts_raw = get_non_empty(HEADER_TIMESTAMP, 32)?;
        let nonce = get_non_empty(HEADER_NONCE, 128)?;
        let signature = get_non_empty(HEADER_SIGNATURE, 128)?;

        let timestamp = ts_raw
            .parse::<u64>()
            .map_err(|_| AuthError::InvalidTimestamp)?;

        Ok(Self {
            group_id,
            device_id,
            timestamp,
            nonce,
            signature,
        })
    }
}

/// Bounded in-memory anti-replay cache tracking `(device_id, nonce) -> timestamp`.
#[derive(Debug, Default)]
pub struct NonceCache {
    entries: Mutex<HashMap<(String, String), u64>>,
}

impl NonceCache {
    pub fn new() -> Self {
        Self {
            entries: Mutex::new(HashMap::new()),
        }
    }

    pub fn clear(&self) {
        if let Ok(mut map) = self.entries.lock() {
            map.clear();
        }
    }

    /// Reject if `(device_id, nonce)` was already seen within the replay window;
    /// otherwise record it, pruning expired entries and capping total size.
    pub fn check_and_record(
        &self,
        device_id: &str,
        nonce: &str,
        timestamp: u64,
        now: u64,
    ) -> Result<(), AuthError> {
        let mut map = self.entries.lock().unwrap();
        map.retain(|_, ts| now.saturating_sub(*ts) <= NONCE_TTL_SECS);

        let key = (device_id.to_string(), nonce.to_string());
        if map.contains_key(&key) {
            return Err(AuthError::ReplayDetected);
        }

        if map.len() >= MAX_NONCE_ENTRIES {
            // Evict the oldest 10% of entries so cache stays bounded under heavy traffic.
            let evict_count = (MAX_NONCE_ENTRIES / 10).max(1);
            let mut by_ts: Vec<((String, String), u64)> =
                map.iter().map(|(k, v)| (k.clone(), *v)).collect();
            by_ts.sort_by_key(|(_, ts)| *ts);
            for (old_key, _) in by_ts.into_iter().take(evict_count) {
                map.remove(&old_key);
            }
        }

        map.insert(key, timestamp);
        Ok(())
    }
}

/// Build the canonical HMAC signing string:
/// `"{METHOD}\n{PATH_WITHOUT_QUERY}\n{TIMESTAMP}\n{NONCE}\n{DEVICE_ID}\n{BODY_SHA256_HEX}"`
pub fn canonical_signing_string(
    method: &str,
    path: &str,
    timestamp: u64,
    nonce: &str,
    device_id: &str,
    body: &[u8],
) -> String {
    let method_upper = method.to_ascii_uppercase();
    let clean_path = path.split('?').next().unwrap_or(path);
    let body_sha256 = sha256_bytes(body);
    format!("{method_upper}\n{clean_path}\n{timestamp}\n{nonce}\n{device_id}\n{body_sha256}")
}

/// Compute lowercase hex HMAC-SHA256 signature for an Ear Group v2 request.
pub fn sign_request(
    group_secret: &str,
    method: &str,
    path: &str,
    timestamp: u64,
    nonce: &str,
    device_id: &str,
    body: &[u8],
) -> String {
    let canonical = canonical_signing_string(method, path, timestamp, nonce, device_id, body);
    hmac_sha256_hex(group_secret.as_bytes(), canonical.as_bytes())
}

/// Verify HMAC-SHA256 headers, group membership, revocation, timestamp skew, and nonce replay.
#[allow(clippy::too_many_arguments)]
pub fn verify_signed_request<F>(
    headers: &HashMap<String, String>,
    method: &str,
    path: &str,
    body: &[u8],
    expected_group_id: &str,
    group_secret: &str,
    is_revoked: F,
    nonce_cache: &NonceCache,
    now: u64,
) -> Result<SignedRequestHeaders, AuthError>
where
    F: FnOnce(&str) -> bool,
{
    verify_signed_request_with_replay(
        headers,
        method,
        path,
        body,
        expected_group_id,
        group_secret,
        is_revoked,
        nonce_cache,
        now,
        true,
    )
}

/// Verify HMAC-SHA256 headers, group membership, revocation, and timestamp skew,
/// optionally skipping single-use nonce anti-replay (needed for read-only HTTP Range
/// media streams where AVURLAsset reuses static `AVURLAssetHTTPHeaderFieldsKey` headers).
#[allow(clippy::too_many_arguments)]
pub fn verify_signed_request_with_replay<F>(
    headers: &HashMap<String, String>,
    method: &str,
    path: &str,
    body: &[u8],
    expected_group_id: &str,
    group_secret: &str,
    is_revoked: F,
    nonce_cache: &NonceCache,
    now: u64,
    check_replay: bool,
) -> Result<SignedRequestHeaders, AuthError>
where
    F: FnOnce(&str) -> bool,
{
    let parsed = SignedRequestHeaders::from_headers(headers)?;

    if !constant_time_eq(parsed.group_id.as_bytes(), expected_group_id.as_bytes()) {
        return Err(AuthError::GroupMismatch);
    }

    if now.abs_diff(parsed.timestamp) > MAX_TIMESTAMP_SKEW_SECS {
        return Err(AuthError::InvalidTimestamp);
    }

    if is_revoked(&parsed.device_id) {
        return Err(AuthError::DeviceRevoked);
    }

    let expected_sig = sign_request(
        group_secret,
        method,
        path,
        parsed.timestamp,
        &parsed.nonce,
        &parsed.device_id,
        body,
    );
    let provided_sig = parsed.signature.to_ascii_lowercase();
    if !constant_time_eq(provided_sig.as_bytes(), expected_sig.as_bytes()) {
        return Err(AuthError::InvalidSignature);
    }

    if check_replay {
        nonce_cache.check_and_record(&parsed.device_id, &parsed.nonce, parsed.timestamp, now)?;
    }
    Ok(parsed)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn signed_headers(
        secret: &str,
        group_id: &str,
        device_id: &str,
        method: &str,
        path: &str,
        body: &[u8],
        ts: u64,
        nonce: &str,
    ) -> HashMap<String, String> {
        let sig = sign_request(secret, method, path, ts, nonce, device_id, body);
        let mut map = HashMap::new();
        map.insert(HEADER_GROUP_ID.to_string(), group_id.to_string());
        map.insert(HEADER_DEVICE_ID.to_string(), device_id.to_string());
        map.insert(HEADER_TIMESTAMP.to_string(), ts.to_string());
        map.insert(HEADER_NONCE.to_string(), nonce.to_string());
        map.insert(HEADER_SIGNATURE.to_string(), sig);
        map
    }

    #[test]
    fn verifies_valid_signed_request_and_ignores_query_string() {
        let cache = NonceCache::new();
        let headers = signed_headers(
            "secret-abc",
            "grp-1",
            "dev-1",
            "get",
            "/v2/library?foo=1",
            b"",
            1_700_000_000,
            "nonce-1",
        );
        let res = verify_signed_request(
            &headers,
            "GET",
            "/v2/library?bar=2",
            b"",
            "grp-1",
            "secret-abc",
            |_| false,
            &cache,
            1_700_000_010,
        );
        assert!(res.is_ok());
    }

    #[test]
    fn rejects_replay_skew_mismatch_revoked_and_bad_signature() {
        let cache = NonceCache::new();
        let now = 1_700_000_000u64;
        let headers = signed_headers(
            "secret-abc",
            "grp-1",
            "dev-1",
            "POST",
            "/v2/group/sync",
            br#"{"ok":true}"#,
            now,
            "nonce-a",
        );

        // Missing headers
        assert_eq!(
            verify_signed_request(
                &HashMap::new(),
                "POST",
                "/v2/group/sync",
                br#"{"ok":true}"#,
                "grp-1",
                "secret-abc",
                |_| false,
                &cache,
                now,
            ),
            Err(AuthError::MissingHeaders)
        );

        // Group mismatch
        assert_eq!(
            verify_signed_request(
                &headers,
                "POST",
                "/v2/group/sync",
                br#"{"ok":true}"#,
                "grp-other",
                "secret-abc",
                |_| false,
                &cache,
                now,
            ),
            Err(AuthError::GroupMismatch)
        );

        // Timestamp skew > 300s
        assert_eq!(
            verify_signed_request(
                &headers,
                "POST",
                "/v2/group/sync",
                br#"{"ok":true}"#,
                "grp-1",
                "secret-abc",
                |_| false,
                &cache,
                now + 301,
            ),
            Err(AuthError::InvalidTimestamp)
        );

        // Revoked device
        assert_eq!(
            verify_signed_request(
                &headers,
                "POST",
                "/v2/group/sync",
                br#"{"ok":true}"#,
                "grp-1",
                "secret-abc",
                |id| id == "dev-1",
                &cache,
                now,
            ),
            Err(AuthError::DeviceRevoked)
        );

        // Invalid signature (body tampered)
        assert_eq!(
            verify_signed_request(
                &headers,
                "POST",
                "/v2/group/sync",
                br#"{"ok":false}"#,
                "grp-1",
                "secret-abc",
                |_| false,
                &cache,
                now,
            ),
            Err(AuthError::InvalidSignature)
        );

        // First valid attempt succeeds; immediate replay is rejected
        assert!(verify_signed_request(
            &headers,
            "POST",
            "/v2/group/sync",
            br#"{"ok":true}"#,
            "grp-1",
            "secret-abc",
            |_| false,
            &cache,
            now,
        )
        .is_ok());

        assert_eq!(
            verify_signed_request(
                &headers,
                "POST",
                "/v2/group/sync",
                br#"{"ok":true}"#,
                "grp-1",
                "secret-abc",
                |_| false,
                &cache,
                now + 5,
            ),
            Err(AuthError::ReplayDetected)
        );
    }
}
