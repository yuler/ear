// Browser target discovery & bundle-kind helpers live in ./extension_targets.rs
use crate::cli::ExtensionCommands;
use crate::commands::extension_bundle::{
    download_and_unpack_extension, extension_bundle_dir, installed_bundle_version,
    resolve_extension_target,
};
#[cfg(target_os = "windows")]
use crate::commands::extension_targets::{manifest_used_by_other_browser, run_reg};
pub use crate::commands::extension_targets::{BrowserKind, BrowserTarget, write_wrapper_script};
use crate::commands::extension_targets::{
    filter_targets, known_browser_targets, manifest_file_for, upgrade_bundle_kinds, wrapper_dir,
};
use crate::emit::emit_json;
use serde_json::{json, Value};
use std::env;
use std::fs;
use std::path::Path;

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

pub fn run(command: ExtensionCommands, as_json: bool) -> Result<(), String> {
    match command {
        ExtensionCommands::Install {
            browser,
            extension_id,
            version,
            host_only,
            force,
        } => {
            let resolved_ext_id = extension_id
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string)
                .unwrap_or_else(resolved_chrome_extension_id);
            let version_tag = version
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty());
            cmd_install(
                browser.map(|b| b.as_str()),
                &resolved_ext_id,
                version_tag,
                host_only,
                force,
                as_json,
            )
        }
        ExtensionCommands::Upgrade {
            browser,
            version,
            force,
        } => {
            let version_tag = version
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty());
            cmd_upgrade(browser.map(|b| b.as_str()), version_tag, force, as_json)
        }
        ExtensionCommands::Uninstall { browser } => {
            cmd_uninstall(browser.map(|b| b.as_str()), as_json)
        }
        ExtensionCommands::Status => cmd_status(as_json),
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

fn cmd_install(
    browser_filter: Option<&str>,
    extension_id: &str,
    version_tag: Option<&str>,
    host_only: bool,
    force: bool,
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
        if !kinds.is_empty() {
            match resolve_extension_target(version_tag) {
                Ok(target) => {
                    for kind in kinds {
                        match download_and_unpack_extension(kind, &target, force) {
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
                "previousVersion": b.previous_version,
                "skipped": b.skipped,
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
            if b.skipped {
                println!(
                    "\nEar {} extension is already up to date ({}):",
                    b.kind, b.tag
                );
                println!("  Dir:     {}", b.dest_dir.display());
            } else {
                println!("\nUnpacked Ear {} extension ({}):", b.kind, b.tag);
                println!("  Dir:     {}", b.dest_dir.display());
                if b.kind == "chrome" {
                    println!("  Chrome:  Open chrome://extensions → Load unpacked (or Reload) → select Dir above");
                } else {
                    println!("  Firefox: Open about:debugging#/runtime/this-firefox → Load Temporary Add-on → select manifest.json");
                }
            }
        }
        for w in &download_warnings {
            eprintln!("! Skipped extension zip download: {w}");
        }
    }
    Ok(())
}

fn cmd_upgrade(
    browser_filter: Option<&str>,
    version_tag: Option<&str>,
    force: bool,
    as_json: bool,
) -> Result<(), String> {
    let kinds = upgrade_bundle_kinds(browser_filter);
    if kinds.is_empty() {
        return Err(
            "No installed Ear extension bundles found. Run `ear extension install` first."
                .to_string(),
        );
    }

    let target = resolve_extension_target(version_tag)?;
    let mut results = Vec::new();
    for kind in kinds {
        results.push(download_and_unpack_extension(kind, &target, force)?);
    }

    let bundles_json: Vec<Value> = results
        .iter()
        .map(|b| {
            json!({
                "kind": b.kind,
                "version": b.tag,
                "previousVersion": b.previous_version,
                "skipped": b.skipped,
                "dir": b.dest_dir.to_string_lossy(),
            })
        })
        .collect();

    if as_json {
        emit_json(json!({
            "v": 1,
            "type": "extension_upgrade",
            "targetVersion": target.version_label,
            "bundles": bundles_json,
        }));
    } else {
        for b in &results {
            if b.skipped {
                println!(
                    "✓ Ear {} extension is already up to date ({})",
                    b.kind, b.tag
                );
                println!("  Dir:     {}", b.dest_dir.display());
            } else {
                match &b.previous_version {
                    Some(prev) => println!(
                        "✓ Upgraded Ear {} extension: v{} → {}",
                        b.kind,
                        prev.trim_start_matches('v'),
                        b.tag
                    ),
                    None => println!("✓ Installed Ear {} extension ({})", b.kind, b.tag),
                }
                println!("  Dir:     {}", b.dest_dir.display());
                if b.kind == "chrome" {
                    println!("  Chrome:  Open chrome://extensions → click Reload on Ear");
                } else {
                    println!("  Firefox: Open about:debugging#/runtime/this-firefox → click Reload on Ear");
                }
            }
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

    let mut bundles = Vec::new();
    for kind in ["chrome", "firefox"] {
        if let Ok(dir) = extension_bundle_dir(kind) {
            let version = installed_bundle_version(kind);
            bundles.push(json!({
                "kind": kind,
                "installed": version.is_some(),
                "version": version,
                "dir": dir.to_string_lossy(),
            }));
        }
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
            "bundles": bundles,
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
        let installed_bundles: Vec<&Value> = bundles
            .iter()
            .filter(|b| b["installed"].as_bool().unwrap_or(false))
            .collect();
        if !installed_bundles.is_empty() {
            println!("Extension Bundles:");
            for b in installed_bundles {
                let kind = b["kind"].as_str().unwrap_or("");
                let ver = b["version"].as_str().unwrap_or("unknown");
                let dir = b["dir"].as_str().unwrap_or("");
                println!("  {:<15} v{}  ({})", kind, ver.trim_start_matches('v'), dir);
            }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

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
        assert!(!content.contains("\"$@\"") && !content.contains("%*"));
        let _ = fs::remove_dir_all(&tmp);
    }
}
