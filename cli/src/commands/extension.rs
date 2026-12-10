use crate::commands::extension_bundle::download_and_unpack_extension;
use crate::emit::emit_json;
use serde_json::{json, Value};
use std::env;
use std::fs;
use std::path::{Path, PathBuf};

pub const NATIVE_HOST_NAME: &str = "dev.yuler.ear";
pub const DEFAULT_CHROME_EXTENSION_ID: &str = "lffjnhinhgajghpabghgnjckiepbmgkn";
pub const FIREFOX_EXTENSION_ID: &str = "ear@yuler.dev";

pub fn resolved_chrome_extension_id() -> String {
    env::var("EAR_CHROME_EXTENSION_ID")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .or_else(|| option_env!("EAR_CHROME_EXTENSION_ID").filter(|s| !s.is_empty()).map(str::to_string))
        .unwrap_or_else(|| DEFAULT_CHROME_EXTENSION_ID.to_string())
}

pub fn resolved_firefox_extension_id() -> String {
    env::var("EAR_FIREFOX_ADDON_ID")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .or_else(|| option_env!("EAR_FIREFOX_ADDON_ID").filter(|s| !s.is_empty()).map(str::to_string))
        .unwrap_or_else(|| FIREFOX_EXTENSION_ID.to_string())
}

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

pub fn run(args: &[String]) -> Result<(), String> {
    let sub = args.first().map(|s| s.as_str()).unwrap_or("status");
    let mut browser_filter: Option<String> = None;
    let mut extension_id = resolved_chrome_extension_id();
    let mut version_tag: Option<String> = None;
    let mut host_only = false;
    let mut as_json = false;

    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--browser" | "-b" => {
                i += 1;
                if let Some(v) = args.get(i) {
                    browser_filter = Some(v.to_ascii_lowercase());
                }
            }
            "--extension-id" => {
                i += 1;
                if let Some(v) = args.get(i) {
                    if !v.trim().is_empty() {
                        extension_id = v.trim().to_string();
                    }
                }
            }
            "--version" => {
                i += 1;
                if let Some(v) = args.get(i) {
                    if !v.trim().is_empty() {
                        version_tag = Some(v.trim().to_string());
                    }
                }
            }
            "--host-only" | "--no-download" => host_only = true,
            "--json" => as_json = true,
            _ => {}
        }
        i += 1;
    }

    match sub {
        "install" => cmd_install(
            browser_filter.as_deref(),
            &extension_id,
            version_tag.as_deref(),
            host_only,
            as_json,
        ),
        "uninstall" | "remove" => cmd_uninstall(browser_filter.as_deref(), as_json),
        "status" => cmd_status(as_json),
        "-h" | "--help" | "help" => {
            println!("Usage: ear extension <install|uninstall|status> [--browser chrome|firefox|all] [--extension-id <id>] [--version <tag>] [--host-only] [--json]");
            Ok(())
        }
        _ => Err(format!(
            "Unknown extension subcommand: {sub}. Expected install, uninstall, or status."
        )),
    }
}

fn wrapper_dir() -> Result<PathBuf, String> {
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
        let content = format!("@echo off\r\n\"{exe_str}\" native-host %*\r\n");
        fs::write(&script_path, content)
            .map_err(|e| format!("Failed to write wrapper script: {e}"))?;
        return Ok(script_path);
    }

    #[cfg(not(target_os = "windows"))]
    {
        use std::os::unix::fs::PermissionsExt;
        let script_path = dir.join("ear-native-host.sh");
        let escaped = exe_str.replace('\'', "'\\''");
        let content = format!("#!/bin/sh\nexec '{escaped}' native-host \"$@\"\n");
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

pub fn build_manifest_json(kind: BrowserKind, wrapper_path: &Path, chrome_ext_id: &str) -> Value {
    let path_str = wrapper_path.to_string_lossy().to_string();
    match kind {
        BrowserKind::Chromium => json!({
            "name": NATIVE_HOST_NAME,
            "description": "Ear CLI native messaging host for YouTube downloads",
            "path": path_str,
            "type": "stdio",
            "allowed_origins": [format!("chrome-extension://{chrome_ext_id}/")]
        }),
        BrowserKind::Firefox => json!({
            "name": NATIVE_HOST_NAME,
            "description": "Ear CLI native messaging host for YouTube downloads",
            "path": path_str,
            "type": "stdio",
            "allowed_extensions": [resolved_firefox_extension_id()]
        }),
    }
}

fn known_browser_targets() -> Result<Vec<BrowserTarget>, String> {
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
fn run_reg(args: &[&str]) -> bool {
    std::process::Command::new("reg")
        .args(args)
        .output()
        .map(|o| o.status.success())
        .unwrap_or(false)
}

/// On Windows every Chromium browser registers the same manifest file, so it may only be
/// deleted once no other Chromium registration still points at it.
#[cfg(target_os = "windows")]
fn manifest_used_by_other_browser(
    all: &[BrowserTarget],
    target: &BrowserTarget,
    manifest_path: &Path,
) -> bool {
    all.iter().any(|other| {
        other.id != target.id
            && manifest_file_for(other) == manifest_path
            && run_reg(&["query", other.reg_key])
    })
}

fn manifest_file_for(target: &BrowserTarget) -> PathBuf {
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

fn filter_targets(all: Vec<BrowserTarget>, filter: Option<&str>) -> Vec<BrowserTarget> {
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

fn cmd_install(
    browser_filter: Option<&str>,
    extension_id: &str,
    version_tag: Option<&str>,
    host_only: bool,
    as_json: bool,
) -> Result<(), String> {
    let ear_exe = env::current_exe()
        .map_err(|e| format!("Failed to locate ear executable: {e}"))?;
    let wdir = wrapper_dir()?;
    let wrapper_path = write_wrapper_script(&wdir, &ear_exe)?;
    let targets = filter_targets(known_browser_targets()?, browser_filter);

    if targets.is_empty() {
        return Err("No matching browser target found. Try --browser all.".to_string());
    }

    let mut installed = Vec::new();
    for target in &targets {
        fs::create_dir_all(&target.manifest_dir)
            .map_err(|e| format!("Failed to create {}: {e}", target.manifest_dir.display()))?;
        let manifest_path = manifest_file_for(target);
        let manifest = build_manifest_json(target.kind, &wrapper_path, extension_id);
        let text = serde_json::to_string_pretty(&manifest)
            .map_err(|e| format!("Failed to serialize manifest: {e}"))?;
        fs::write(&manifest_path, text)
            .map_err(|e| format!("Failed to write {}: {e}", manifest_path.display()))?;

        #[cfg(target_os = "windows")]
        {
            let manifest_arg = manifest_path.to_string_lossy().into_owned();
            let registered = run_reg(&[
                "add",
                target.reg_key,
                "/ve",
                "/t",
                "REG_SZ",
                "/d",
                &manifest_arg,
                "/f",
            ]);
            if !registered {
                continue;
            }
        }

        installed.push(json!({
            "browser": target.id,
            "label": target.label,
            "manifestPath": manifest_path.to_string_lossy(),
        }));
    }

    let mut downloaded_bundles = Vec::new();
    let mut download_warnings = Vec::new();
    if !host_only {
        let mut kinds: Vec<&str> = Vec::new();
        if targets.iter().any(|t| t.kind == BrowserKind::Chromium) {
            kinds.push("chrome");
        }
        if targets.iter().any(|t| t.kind == BrowserKind::Firefox) {
            kinds.push("firefox");
        }
        for kind in kinds {
            match download_and_unpack_extension(kind, version_tag) {
                Ok(res) => downloaded_bundles.push(res),
                Err(err) => {
                    if version_tag.is_some() {
                        return Err(err);
                    }
                    download_warnings.push(err);
                }
            }
        }
    }

    let bundles_json: Vec<Value> = downloaded_bundles
        .iter()
        .map(|b| {
            json!({
                "kind": b.kind,
                "version": b.tag,
                "dir": b.dest_dir.to_string_lossy(),
            })
        })
        .collect();

    if as_json {
        emit_json(json!({
            "v": 1,
            "type": "extension_install",
            "hostName": NATIVE_HOST_NAME,
            "extensionId": extension_id,
            "executable": ear_exe.to_string_lossy(),
            "wrapper": wrapper_path.to_string_lossy(),
            "installed": installed,
            "bundles": bundles_json,
            "warnings": download_warnings,
        }));
    } else {
        println!("Installed Ear Native Messaging Host ({NATIVE_HOST_NAME}):");
        println!("  CLI:     {}", ear_exe.display());
        println!("  Wrapper: {}", wrapper_path.display());
        println!("  Ext ID:  {extension_id}");
        for item in &installed {
            println!(
                "  ✓ {:<15} {}",
                item["label"].as_str().unwrap_or(""),
                item["manifestPath"].as_str().unwrap_or("")
            );
        }
        for b in &downloaded_bundles {
            println!("\nUnpacked Ear {} extension ({}):", b.kind, b.tag);
            println!("  Dir:     {}", b.dest_dir.display());
            if b.kind == "chrome" {
                println!("  Chrome:  Open chrome://extensions → Load unpacked (or Reload) → select Dir above");
            } else {
                println!("  Firefox: Open about:debugging#/runtime/this-firefox → Load Temporary Add-on → select manifest.json");
            }
        }
        for w in &download_warnings {
            eprintln!("! Skipped extension zip download: {w}");
        }
    }
    Ok(())
}

fn cmd_uninstall(browser_filter: Option<&str>, as_json: bool) -> Result<(), String> {
    let all_targets = known_browser_targets()?;
    #[cfg(target_os = "windows")]
    let targets = filter_targets(all_targets.clone(), browser_filter.or(Some("all")));
    #[cfg(not(target_os = "windows"))]
    let targets = filter_targets(all_targets, browser_filter.or(Some("all")));
    let mut removed = Vec::new();

    for target in &targets {
        let manifest_path = manifest_file_for(target);

        #[cfg(target_os = "windows")]
        {
            // The registry entry is what registers the host on Windows; if it cannot be
            // removed, this browser was not uninstalled.
            if !run_reg(&["delete", target.reg_key, "/f"]) {
                continue;
            }
            if manifest_path.exists()
                && !manifest_used_by_other_browser(&all_targets, target, &manifest_path)
            {
                fs::remove_file(&manifest_path)
                    .map_err(|e| format!("Failed to remove {}: {e}", manifest_path.display()))?;
            }
            removed.push(json!({
                "browser": target.id,
                "label": target.label,
                "manifestPath": manifest_path.to_string_lossy(),
            }));
        }

        #[cfg(not(target_os = "windows"))]
        {
            if manifest_path.exists() {
                fs::remove_file(&manifest_path)
                    .map_err(|e| format!("Failed to remove {}: {e}", manifest_path.display()))?;
                removed.push(json!({
                    "browser": target.id,
                    "label": target.label,
                    "manifestPath": manifest_path.to_string_lossy(),
                }));
            }
        }
    }

    if as_json {
        emit_json(json!({
            "v": 1,
            "type": "extension_uninstall",
            "removed": removed,
        }));
    } else if removed.is_empty() {
        println!("No Ear Native Messaging Host manifests were installed.");
    } else {
        println!("Removed Ear Native Messaging Host manifests:");
        for item in &removed {
            println!(
                "  ✓ {:<15} {}",
                item["label"].as_str().unwrap_or(""),
                item["manifestPath"].as_str().unwrap_or("")
            );
        }
    }
    Ok(())
}

fn cmd_status(as_json: bool) -> Result<(), String> {
    let ear_exe = env::current_exe().ok();
    let targets = known_browser_targets()?;
    let mut rows = Vec::new();

    for target in &targets {
        let manifest_path = manifest_file_for(target);
        rows.push(json!({
            "browser": target.id,
            "label": target.label,
            "detected": target.detect_dir.exists(),
            "installed": manifest_path.exists(),
            "manifestPath": manifest_path.to_string_lossy(),
        }));
    }

    let is_dev = crate::is_dev_build();
    let ext_id = resolved_chrome_extension_id();
    if as_json {
        emit_json(json!({
            "v": 1,
            "type": "extension_status",
            "hostName": NATIVE_HOST_NAME,
            "extensionId": ext_id,
            "isDev": is_dev,
            "executable": ear_exe.as_ref().map(|p| p.to_string_lossy().to_string()),
            "browsers": rows,
        }));
    } else {
        let dev_tag = if is_dev { " [DEV]" } else { "" };
        println!("Ear Native Messaging Host ({NATIVE_HOST_NAME}){dev_tag}");
        if let Some(exe) = ear_exe {
            println!("  CLI: {}", exe.display());
        }
        for row in &rows {
            let mark = if row["installed"].as_bool().unwrap_or(false) {
                "✓ installed"
            } else if row["detected"].as_bool().unwrap_or(false) {
                "· detected (not installed)"
            } else {
                "- not detected"
            };
            println!("  {:<15} {mark}", row["label"].as_str().unwrap_or(""));
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn builds_chromium_and_firefox_manifests() {
        let wrapper = PathBuf::from("/tmp/ear-native-host.sh");
        let chrome = build_manifest_json(BrowserKind::Chromium, &wrapper, DEFAULT_CHROME_EXTENSION_ID);
        assert_eq!(chrome["name"], NATIVE_HOST_NAME);
        assert_eq!(chrome["type"], "stdio");
        assert_eq!(
            chrome["allowed_origins"][0],
            format!("chrome-extension://{DEFAULT_CHROME_EXTENSION_ID}/")
        );
        assert!(chrome.get("allowed_extensions").is_none());

        let ff = build_manifest_json(BrowserKind::Firefox, &wrapper, DEFAULT_CHROME_EXTENSION_ID);
        assert_eq!(ff["allowed_extensions"][0], FIREFOX_EXTENSION_ID);
        assert!(ff.get("allowed_origins").is_none());
    }

    #[test]
    fn writes_executable_wrapper_script() {
        let tmp = env::temp_dir().join(format!("ear-ext-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&tmp);
        let script = write_wrapper_script(&tmp, Path::new("/usr/local/bin/ear")).unwrap();
        assert!(script.exists());
        let content = fs::read_to_string(&script).unwrap();
        assert!(content.contains("native-host"));
        assert!(content.contains("/usr/local/bin/ear"));
        let _ = fs::remove_dir_all(&tmp);
    }
}
