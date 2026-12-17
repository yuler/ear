pub mod cache;
pub mod cli;
pub mod commands;
pub mod discover;
pub mod emit;
pub mod translate;
pub mod types;
pub mod youtube;
pub mod youtube_clients;

use serde_json::{json, Value};

/// Integer protocol version checked by Ear Desktop for CLI compatibility.
pub const CLI_PROTOCOL: u32 = 1;

pub fn normalize_channel(raw: Option<&str>) -> &'static str {
    match raw.map(str::trim) {
        Some("standalone") => "standalone",
        Some("bundled") => "bundled",
        _ => "dev",
    }
}

pub fn cli_channel() -> &'static str {
    normalize_channel(option_env!("EAR_CLI_CHANNEL"))
}

pub fn cli_version() -> &'static str {
    env!("CARGO_PKG_VERSION")
}

pub fn format_version_line(version: &str, channel: &str, protocol: u32) -> String {
    format!("ear {version} ({channel}; protocol {protocol})")
}

pub fn version_line() -> String {
    format_version_line(cli_version(), cli_channel(), CLI_PROTOCOL)
}

pub fn version_json() -> Value {
    json!({
        "version": cli_version(),
        "channel": cli_channel(),
        "protocol": CLI_PROTOCOL,
    })
}

pub fn is_dev_build() -> bool {
    cfg!(debug_assertions) || env!("CARGO_PKG_VERSION") == "0.0.0"
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalize_channel_handles_known_and_fallback_values() {
        assert_eq!(normalize_channel(Some("standalone")), "standalone");
        assert_eq!(normalize_channel(Some("bundled")), "bundled");
        assert_eq!(normalize_channel(Some("  standalone  ")), "standalone");
        assert_eq!(normalize_channel(Some("dev")), "dev");
        assert_eq!(normalize_channel(Some("unknown")), "dev");
        assert_eq!(normalize_channel(Some("")), "dev");
        assert_eq!(normalize_channel(None), "dev");
    }

    #[test]
    fn format_version_line_matches_contract() {
        assert_eq!(
            format_version_line("0.3.0", "standalone", 1),
            "ear 0.3.0 (standalone; protocol 1)"
        );
        assert_eq!(
            format_version_line("0.1.0", "bundled", 2),
            "ear 0.1.0 (bundled; protocol 2)"
        );
    }

    #[test]
    fn version_json_contains_version_channel_protocol() {
        let v = version_json();
        assert_eq!(v["version"], cli_version());
        assert_eq!(v["channel"], cli_channel());
        assert_eq!(v["protocol"], CLI_PROTOCOL);
    }
}
