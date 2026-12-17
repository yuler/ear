use crate::cli::UpgradeArgs;
use crate::commands::checksum::verify_file_checksum;
use crate::emit::emit_json;
use crate::{cli_channel, cli_version};
use serde_json::json;
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

pub fn check_upgrade_channel(channel: &str) -> Result<(), String> {
    match channel {
        "standalone" => Ok(()),
        "bundled" => Err(
            "This ear CLI is bundled with Ear Desktop and cannot self-update. Update Ear Desktop instead."
                .to_string(),
        ),
        _ => Err(
            "Cannot upgrade a dev build of ear. Install the standalone CLI to use `ear upgrade`."
                .to_string(),
        ),
    }
}

pub fn cli_asset_name(os: &str, arch: &str) -> Result<&'static str, String> {
    match (os, arch) {
        ("macos", "aarch64") => Ok("Ear-cli-macos-aarch64.tar.gz"),
        ("linux", "x86_64") => Ok("Ear-cli-linux-x86_64.tar.gz"),
        ("windows", "x86_64") => Ok("Ear-cli-windows-x86_64.zip"),
        _ => Err(format!(
            "Unsupported platform for `ear upgrade`: {os}/{arch} (supported: macos/aarch64, linux/x86_64, windows/x86_64)"
        )),
    }
}

pub fn normalize_version(raw: &str) -> String {
    raw.trim()
        .trim_start_matches("cli-v")
        .trim_start_matches('v')
        .to_string()
}

pub fn versions_equal(a: &str, b: &str) -> bool {
    let na = normalize_version(a);
    let nb = normalize_version(b);
    !na.is_empty() && na == nb
}

fn release_base_url() -> String {
    if let Ok(override_url) = env::var("EAR_CLI_RELEASE_BASE_URL") {
        let trimmed = override_url.trim().trim_end_matches('/');
        if !trimmed.is_empty() {
            return trimmed.to_string();
        }
    }
    let repo = env::var("EAR_GITHUB_REPO")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| "yuler/ear".to_string());
    format!("https://github.com/{repo}/releases/download/cli-latest")
}

fn fetch_text(url: &str) -> Result<String, String> {
    let out = Command::new("curl")
        .args(["-fsSL", url])
        .output()
        .map_err(|e| format!("Failed to run curl: {e}"))?;
    if !out.status.success() {
        let stderr = String::from_utf8_lossy(&out.stderr);
        return Err(format!("Failed to fetch {url}: {}", stderr.trim()));
    }
    Ok(String::from_utf8_lossy(&out.stdout).into_owned())
}

fn download_file(url: &str, dest: &Path) -> Result<(), String> {
    let out = Command::new("curl")
        .args(["-fsSL", url, "-o", &dest.to_string_lossy()])
        .output()
        .map_err(|e| format!("Failed to run curl: {e}"))?;
    if !out.status.success() {
        let stderr = String::from_utf8_lossy(&out.stderr);
        return Err(format!("Failed to download {url}: {}", stderr.trim()));
    }
    Ok(())
}

fn extract_cli_archive(archive: &Path, extract_dir: &Path) -> Result<PathBuf, String> {
    fs::create_dir_all(extract_dir)
        .map_err(|e| format!("Failed to create {}: {e}", extract_dir.display()))?;

    #[cfg(target_os = "windows")]
    {
        let status = Command::new("powershell")
            .args([
                "-NoProfile",
                "-Command",
                &format!(
                    "Expand-Archive -LiteralPath '{}' -DestinationPath '{}' -Force",
                    archive.display(),
                    extract_dir.display()
                ),
            ])
            .status()
            .map_err(|e| format!("Failed to run PowerShell Expand-Archive: {e}"))?;
        if !status.success() {
            return Err("PowerShell Expand-Archive failed".to_string());
        }
        let bin = extract_dir.join("ear.exe");
        if !bin.is_file() {
            return Err(format!("ear.exe not found inside {}", archive.display()));
        }
        Ok(bin)
    }

    #[cfg(not(target_os = "windows"))]
    {
        let status = Command::new("tar")
            .args([
                "-xzf",
                &archive.to_string_lossy(),
                "-C",
                &extract_dir.to_string_lossy(),
            ])
            .status()
            .map_err(|e| format!("Failed to run tar: {e}"))?;
        if !status.success() {
            return Err(format!("tar failed to extract {}", archive.display()));
        }
        let bin = extract_dir.join("ear");
        if !bin.is_file() {
            return Err(format!("ear binary not found inside {}", archive.display()));
        }
        Ok(bin)
    }
}

/// Replaces `target_exe` with `new_bin` via same-directory staging.
pub fn replace_binary(new_bin: &Path, target_exe: &Path) -> Result<(), String> {
    let parent = target_exe
        .parent()
        .ok_or_else(|| format!("Cannot determine parent directory of {}", target_exe.display()))?;
    let file_name = target_exe
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| "ear".to_string());
    let staged = parent.join(format!(".{file_name}.upgrade-{}", std::process::id()));
    let _ = fs::remove_file(&staged);
    fs::copy(new_bin, &staged)
        .map_err(|e| format!("Failed to stage binary to {}: {e}", staged.display()))?;

    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let perms = fs::Permissions::from_mode(0o755);
        fs::set_permissions(&staged, perms)
            .map_err(|e| format!("Failed to set permissions on {}: {e}", staged.display()))?;
        fs::rename(&staged, target_exe).map_err(|e| {
            let _ = fs::remove_file(&staged);
            format!(
                "Failed to replace {} with {}: {e}",
                target_exe.display(),
                staged.display()
            )
        })?;
        Ok(())
    }

    #[cfg(windows)]
    {
        let backup = parent.join(format!("{file_name}.old"));
        let _ = fs::remove_file(&backup);
        fs::rename(target_exe, &backup).map_err(|e| {
            let _ = fs::remove_file(&staged);
            format!(
                "Failed to move running binary {} aside: {e}",
                target_exe.display()
            )
        })?;
        if let Err(e) = fs::rename(&staged, target_exe) {
            let _ = fs::rename(&backup, target_exe);
            let _ = fs::remove_file(&staged);
            return Err(format!(
                "Failed to install upgraded binary {}: {e}",
                target_exe.display()
            ));
        }
        let _ = fs::remove_file(&backup);
        Ok(())
    }
}

pub fn run(args: &UpgradeArgs, as_json: bool) -> Result<(), String> {
    check_upgrade_channel(cli_channel())?;

    let current = cli_version();
    let base_url = release_base_url();
    let latest_raw = fetch_text(&format!("{base_url}/VERSION"))?;
    let latest = normalize_version(&latest_raw);
    if latest.is_empty() {
        return Err(format!("Empty VERSION response from {base_url}/VERSION"));
    }

    let up_to_date = versions_equal(current, &latest);

    if args.check {
        if as_json {
            emit_json(json!({
                "v": 1,
                "type": "upgrade_check",
                "currentVersion": current,
                "latestVersion": latest,
                "upToDate": up_to_date,
            }));
        } else if up_to_date {
            println!("ear {current} is already up to date.");
        } else {
            println!("Update available: ear {current} -> {latest}. Run `ear upgrade` to install.");
        }
        return Ok(());
    }

    if !args.force && up_to_date {
        if as_json {
            emit_json(json!({
                "v": 1,
                "type": "upgrade",
                "currentVersion": current,
                "latestVersion": latest,
                "upgraded": false,
                "skipped": true,
            }));
        } else {
            println!("ear {current} is already up to date.");
        }
        return Ok(());
    }

    let asset = cli_asset_name(env::consts::OS, env::consts::ARCH)?;
    let checksums_text = fetch_text(&format!("{base_url}/checksums.txt"))?;

    let tmp_dir = env::temp_dir().join(format!("ear-cli-upgrade-{}", std::process::id()));
    let _ = fs::remove_dir_all(&tmp_dir);
    fs::create_dir_all(&tmp_dir)
        .map_err(|e| format!("Failed to create temp dir {}: {e}", tmp_dir.display()))?;

    let archive_path = tmp_dir.join(asset);
    let result = (|| -> Result<PathBuf, String> {
        download_file(&format!("{base_url}/{asset}"), &archive_path)?;
        verify_file_checksum(&archive_path, asset, &checksums_text)?;
        let extracted_bin = extract_cli_archive(&archive_path, &tmp_dir.join("extract"))?;
        let target_exe = env::current_exe()
            .and_then(|p| p.canonicalize())
            .map_err(|e| format!("Cannot resolve current executable: {e}"))?;
        replace_binary(&extracted_bin, &target_exe)?;
        Ok(target_exe)
    })();
    let _ = fs::remove_dir_all(&tmp_dir);
    let target_exe = result?;

    if as_json {
        emit_json(json!({
            "v": 1,
            "type": "upgrade",
            "previousVersion": current,
            "version": latest,
            "upgraded": true,
            "skipped": false,
            "executable": target_exe.to_string_lossy(),
        }));
    } else {
        println!(
            "✓ Upgraded ear: {current} -> {latest} ({})",
            target_exe.display()
        );
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn check_upgrade_channel_allows_only_standalone() {
        assert!(check_upgrade_channel("standalone").is_ok());

        let bundled_err = check_upgrade_channel("bundled").unwrap_err();
        assert!(bundled_err.contains("Desktop"));

        let dev_err = check_upgrade_channel("dev").unwrap_err();
        assert!(dev_err.contains("dev"));
    }

    #[test]
    fn cli_asset_name_maps_supported_platforms() {
        assert_eq!(
            cli_asset_name("macos", "aarch64").unwrap(),
            "Ear-cli-macos-aarch64.tar.gz"
        );
        assert_eq!(
            cli_asset_name("linux", "x86_64").unwrap(),
            "Ear-cli-linux-x86_64.tar.gz"
        );
        assert_eq!(
            cli_asset_name("windows", "x86_64").unwrap(),
            "Ear-cli-windows-x86_64.zip"
        );
        assert!(cli_asset_name("freebsd", "x86_64").is_err());
    }

    #[test]
    fn normalize_and_compare_versions() {
        assert_eq!(normalize_version("  0.2.0\n"), "0.2.0");
        assert_eq!(normalize_version("cli-v0.2.0"), "0.2.0");
        assert_eq!(normalize_version("v0.2.0"), "0.2.0");
        assert!(versions_equal("0.2.0", "cli-v0.2.0"));
        assert!(!versions_equal("0.1.0", "0.2.0"));
        assert!(!versions_equal("", ""));
    }

    #[test]
    fn replace_binary_swaps_target_atomically() {
        let root = std::env::temp_dir().join(format!(
            "ear_upgrade_replace_{}_{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        fs::create_dir_all(&root).unwrap();
        let target = root.join("ear");
        let new_bin = root.join("ear.new");
        fs::write(&target, b"old-bin").unwrap();
        fs::write(&new_bin, b"new-bin").unwrap();

        replace_binary(&new_bin, &target).unwrap();
        assert_eq!(fs::read(&target).unwrap(), b"new-bin");
        let _ = fs::remove_dir_all(&root);
    }
}
