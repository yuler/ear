use crate::commands::extension::NATIVE_HOST_NAME;
use crate::commands::extension_bundle::installed_bundle_version;
use std::env;
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BrowserKind {
    Chromium,
    Firefox,
}

#[derive(Debug, Clone)]
pub struct BrowserTarget {
    pub id: &'static str,
    pub label: &'static str,
    pub kind: BrowserKind,
    pub manifest_dir: PathBuf,
    pub detect_dir: PathBuf,
    #[cfg(target_os = "windows")]
    pub reg_key: &'static str,
}

pub fn known_browser_targets() -> Result<Vec<BrowserTarget>, String> {
    #[cfg(target_os = "macos")]
    {
        let home = PathBuf::from(env::var("HOME").map_err(|_| "HOME is not set".to_string())?);
        let app_sup = home.join("Library/Application Support");
        let mk = |id: &'static str, label: &'static str, kind: BrowserKind, rel: &str| {
            let base = app_sup.join(rel);
            BrowserTarget {
                id,
                label,
                kind,
                manifest_dir: base.join("NativeMessagingHosts"),
                detect_dir: base,
            }
        };
        return Ok(vec![
            mk("chrome", "Google Chrome", BrowserKind::Chromium, "Google/Chrome"),
            mk("chromium", "Chromium", BrowserKind::Chromium, "Chromium"),
            mk("brave", "Brave", BrowserKind::Chromium, "BraveSoftware/Brave-Browser"),
            mk("edge", "Microsoft Edge", BrowserKind::Chromium, "Microsoft Edge"),
            mk("arc", "Arc", BrowserKind::Chromium, "Arc/User Data"),
            mk("vivaldi", "Vivaldi", BrowserKind::Chromium, "Vivaldi"),
            mk("firefox", "Firefox", BrowserKind::Firefox, "Mozilla"),
        ]);
    }

    #[cfg(target_os = "windows")]
    {
        let base = PathBuf::from(
            env::var("LOCALAPPDATA")
                .or_else(|_| env::var("APPDATA"))
                .map_err(|_| "LOCALAPPDATA/APPDATA is not set".to_string())?,
        );
        let manifest_dir = base.join("dev.yuler.ear").join("native-host");
        return Ok(vec![
            BrowserTarget {
                id: "chrome",
                label: "Google Chrome",
                kind: BrowserKind::Chromium,
                manifest_dir: manifest_dir.clone(),
                detect_dir: base.join("Google/Chrome/User Data"),
                reg_key: r"HKCU\Software\Google\Chrome\NativeMessagingHosts\dev.yuler.ear",
            },
            BrowserTarget {
                id: "edge",
                label: "Microsoft Edge",
                kind: BrowserKind::Chromium,
                manifest_dir: manifest_dir.clone(),
                detect_dir: base.join("Microsoft/Edge/User Data"),
                reg_key: r"HKCU\Software\Microsoft\Edge\NativeMessagingHosts\dev.yuler.ear",
            },
            BrowserTarget {
                id: "brave",
                label: "Brave",
                kind: BrowserKind::Chromium,
                manifest_dir: manifest_dir.clone(),
                detect_dir: base.join("BraveSoftware/Brave-Browser/User Data"),
                reg_key: r"HKCU\Software\BraveSoftware\Brave-Browser\NativeMessagingHosts\dev.yuler.ear",
            },
            BrowserTarget {
                id: "firefox",
                label: "Firefox",
                kind: BrowserKind::Firefox,
                manifest_dir,
                detect_dir: PathBuf::from(env::var("APPDATA").unwrap_or_default()).join("Mozilla/Firefox"),
                reg_key: r"HKCU\Software\Mozilla\NativeMessagingHosts\dev.yuler.ear",
            },
        ]);
    }

    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    {
        let home = PathBuf::from(env::var("HOME").map_err(|_| "HOME is not set".to_string())?);
        let cfg = env::var("XDG_CONFIG_HOME")
            .ok()
            .filter(|s| !s.is_empty())
            .map(PathBuf::from)
            .unwrap_or_else(|| home.join(".config"));
        let mk_cr = |id: &'static str, label: &'static str, rel: &str| {
            let base = cfg.join(rel);
            BrowserTarget {
                id,
                label,
                kind: BrowserKind::Chromium,
                manifest_dir: base.join("NativeMessagingHosts"),
                detect_dir: base,
            }
        };
        Ok(vec![
            mk_cr("chrome", "Google Chrome", "google-chrome"),
            mk_cr("chromium", "Chromium", "chromium"),
            mk_cr("brave", "Brave", "BraveSoftware/Brave-Browser"),
            mk_cr("edge", "Microsoft Edge", "microsoft-edge"),
            mk_cr("vivaldi", "Vivaldi", "vivaldi"),
            BrowserTarget {
                id: "firefox",
                label: "Firefox",
                kind: BrowserKind::Firefox,
                manifest_dir: home.join(".mozilla/native-messaging-hosts"),
                detect_dir: home.join(".mozilla"),
            },
        ])
    }
}

#[cfg(target_os = "windows")]
pub fn run_reg(args: &[&str]) -> bool {
    std::process::Command::new("reg")
        .args(args)
        .output()
        .map(|o| o.status.success())
        .unwrap_or(false)
}

/// On Windows every Chromium browser registers the same manifest file, so it may only be
/// deleted once no other Chromium registration still points at it.
#[cfg(target_os = "windows")]
pub fn manifest_used_by_other_browser(
    all: &[BrowserTarget],
    target: &BrowserTarget,
    manifest_path: &std::path::Path,
) -> bool {
    all.iter().any(|other| {
        other.id != target.id
            && manifest_file_for(other) == manifest_path
            && run_reg(&["query", other.reg_key])
    })
}

pub fn manifest_file_for(target: &BrowserTarget) -> PathBuf {
    #[cfg(target_os = "windows")]
    {
        let suffix = match target.kind {
            BrowserKind::Chromium => "chrome",
            BrowserKind::Firefox => "firefox",
        };
        return target
            .manifest_dir
            .join(format!("{NATIVE_HOST_NAME}.{suffix}.json"));
    }
    #[cfg(not(target_os = "windows"))]
    {
        target.manifest_dir.join(format!("{NATIVE_HOST_NAME}.json"))
    }
}

pub fn filter_targets(all: Vec<BrowserTarget>, filter: Option<&str>) -> Vec<BrowserTarget> {
    match filter {
        Some("all") => all,
        Some("chromium") => all
            .into_iter()
            .filter(|t| t.kind == BrowserKind::Chromium)
            .collect(),
        Some(name) => all.into_iter().filter(|t| t.id == name).collect(),
        None => {
            let detected: Vec<BrowserTarget> = all
                .iter()
                .filter(|t| t.detect_dir.exists())
                .cloned()
                .collect();
            if detected.is_empty() {
                all.into_iter()
                    .filter(|t| t.id == "chrome" || t.id == "firefox")
                    .collect()
            } else {
                detected
            }
        }
    }
}

pub fn wrapper_dir() -> Result<PathBuf, String> {
    #[cfg(target_os = "macos")]
    {
        let home = env::var("HOME").map_err(|_| "HOME is not set".to_string())?;
        return Ok(PathBuf::from(home)
            .join("Library/Application Support/dev.yuler.ear/native-host"));
    }
    #[cfg(target_os = "windows")]
    {
        let base = env::var("LOCALAPPDATA")
            .or_else(|_| env::var("APPDATA"))
            .map_err(|_| "LOCALAPPDATA/APPDATA is not set".to_string())?;
        return Ok(PathBuf::from(base).join("dev.yuler.ear").join("native-host"));
    }
    #[cfg(not(any(target_os = "macos", target_os = "windows")))]
    {
        let base = env::var("XDG_DATA_HOME").ok().filter(|s| !s.is_empty());
        let dir = match base {
            Some(xdg) => PathBuf::from(xdg),
            None => {
                let home = env::var("HOME").map_err(|_| "HOME is not set".to_string())?;
                PathBuf::from(home).join(".local/share")
            }
        };
        Ok(dir.join("ear/native-host"))
    }
}

pub fn write_wrapper_script(dir: &Path, ear_exe: &Path) -> Result<PathBuf, String> {
    fs::create_dir_all(dir).map_err(|e| format!("Failed to create native-host dir: {e}"))?;
    let exe_str = ear_exe.to_string_lossy();

    #[cfg(target_os = "windows")]
    {
        let script_path = dir.join("ear-native-host.cmd");
        let content = format!("@echo off\r\n\"{exe_str}\" native-host\r\n");
        fs::write(&script_path, content)
            .map_err(|e| format!("Failed to write wrapper script: {e}"))?;
        return Ok(script_path);
    }

    #[cfg(not(target_os = "windows"))]
    {
        use std::os::unix::fs::PermissionsExt;
        let script_path = dir.join("ear-native-host.sh");
        let escaped = exe_str.replace('\'', "'\\''");
        let content = format!("#!/bin/sh\nexec '{escaped}' native-host\n");
        fs::write(&script_path, content)
            .map_err(|e| format!("Failed to write wrapper script: {e}"))?;
        let mut perms = fs::metadata(&script_path)
            .map_err(|e| format!("Failed to read wrapper permissions: {e}"))?
            .permissions();
        perms.set_mode(0o755);
        fs::set_permissions(&script_path, perms)
            .map_err(|e| format!("Failed to chmod wrapper script: {e}"))?;
        Ok(script_path)
    }
}

pub fn upgrade_bundle_kinds(browser_filter: Option<&str>) -> Vec<&'static str> {
    match browser_filter {
        Some("all") => vec!["chrome", "firefox"],
        Some("firefox") => vec!["firefox"],
        Some(_) => vec!["chrome"],
        None => {
            let mut kinds = Vec::new();
            for kind in ["chrome", "firefox"] {
                if installed_bundle_version(kind).is_some() {
                    kinds.push(kind);
                }
            }
            kinds
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn upgrade_bundle_kinds_maps_browser_filters() {
        assert_eq!(upgrade_bundle_kinds(Some("all")), vec!["chrome", "firefox"]);
        assert_eq!(upgrade_bundle_kinds(Some("firefox")), vec!["firefox"]);
        assert_eq!(upgrade_bundle_kinds(Some("chrome")), vec!["chrome"]);
        assert_eq!(upgrade_bundle_kinds(Some("brave")), vec!["chrome"]);
    }
}
