use crate::commands::checksum::verify_file_checksum;
use serde_json::Value;
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

pub const EXTENSION_LATEST_TAG: &str = "extension-latest";

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ExtensionReleaseTarget {
    /// GitHub release tag to download assets from (`extension-latest` or `extension-vX.Y.Z`).
    pub download_tag: String,
    /// Display/version string for comparisons and reporting (e.g. `extension-v0.1.0` or `0.1.0`).
    pub version_label: String,
}

pub struct BundleInstallResult {
    pub kind: String,
    pub tag: String,
    pub previous_version: Option<String>,
    pub skipped: bool,
    pub dest_dir: PathBuf,
}

pub fn read_manifest_version(bundle_dir: &Path) -> Option<String> {
    let manifest_path = bundle_dir.join("manifest.json");
    let text = fs::read_to_string(manifest_path).ok()?;
    let val: Value = serde_json::from_str(&text).ok()?;
    val.get("version")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
}

pub fn installed_bundle_version(kind: &str) -> Option<String> {
    let dir = extension_bundle_dir(kind).ok()?;
    read_manifest_version(&dir)
}

pub fn strip_extension_version_prefix(raw: &str) -> &str {
    let s = raw.trim();
    if let Some(rest) = s.strip_prefix("extension-v") {
        rest
    } else if let Some(rest) = s.strip_prefix('v') {
        rest
    } else {
        s
    }
}

pub fn normalize_explicit_extension_tag(raw: &str) -> String {
    let s = raw.trim();
    if s.starts_with("extension-v") || s.starts_with('v') {
        s.to_string()
    } else {
        format!("extension-v{s}")
    }
}

pub fn versions_match(installed: &str, target_tag: &str) -> bool {
    let a = strip_extension_version_prefix(installed);
    let b = strip_extension_version_prefix(target_tag);
    !a.is_empty() && a == b
}

pub fn resolve_extension_target(version_tag: Option<&str>) -> Result<ExtensionReleaseTarget, String> {
    if let Some(v) = version_tag.map(str::trim).filter(|s| !s.is_empty()) {
        let tag = normalize_explicit_extension_tag(v);
        return Ok(ExtensionReleaseTarget {
            download_tag: tag.clone(),
            version_label: tag,
        });
    }
    let repo = github_repo();
    match resolve_latest_extension_version(&repo) {
        Ok(version) => Ok(ExtensionReleaseTarget {
            download_tag: EXTENSION_LATEST_TAG.to_string(),
            version_label: format!("extension-v{version}"),
        }),
        // Transition: before the first extension-v* release, extension-latest does not
        // exist yet. Fall back to the legacy monolithic v* release, which shipped the
        // extension zips (and checksums.txt) alongside Desktop.
        Err(latest_err) => match resolve_legacy_extension_tag(&repo) {
            Ok(tag) => Ok(ExtensionReleaseTarget {
                download_tag: tag.clone(),
                version_label: tag,
            }),
            Err(_) => Err(latest_err),
        },
    }
}

/// Legacy monolithic release tags look like `vX.Y.Z` (not `desktop-v*`, `macos-v*`, ...).
pub fn is_legacy_release_tag(tag: &str) -> bool {
    tag.strip_prefix('v')
        .and_then(|rest| rest.chars().next())
        .is_some_and(|c| c.is_ascii_digit())
}

fn parse_latest_tag_from_json(body: &str) -> Result<String, String> {
    let val: Value =
        serde_json::from_str(body).map_err(|e| format!("Invalid GitHub release response: {e}"))?;
    val.get("tag_name")
        .and_then(|v| v.as_str())
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .ok_or_else(|| "Could not find tag_name in GitHub latest release".to_string())
}

fn resolve_legacy_extension_tag(repo: &str) -> Result<String, String> {
    let url = format!("https://api.github.com/repos/{repo}/releases/latest");
    let out = Command::new("curl")
        .args(["-fsSL", "-H", "Accept: application/vnd.github+json", &url])
        .output()
        .map_err(|e| format!("Failed to run curl: {e}"))?;
    if !out.status.success() {
        let stderr = String::from_utf8_lossy(&out.stderr);
        return Err(format!("Failed to query latest release for {repo}: {}", stderr.trim()));
    }
    let tag = parse_latest_tag_from_json(&String::from_utf8_lossy(&out.stdout))?;
    if is_legacy_release_tag(&tag) {
        Ok(tag)
    } else {
        Err(format!("Latest release {tag} is not a legacy release with extension assets"))
    }
}

fn github_repo() -> String {
    env::var("EAR_GITHUB_REPO")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| "yuler/ear".to_string())
}

pub fn extension_bundle_dir(kind: &str) -> Result<PathBuf, String> {
    #[cfg(target_os = "macos")]
    {
        let home = env::var("HOME").map_err(|_| "HOME is not set".to_string())?;
        return Ok(PathBuf::from(home)
            .join("Library/Application Support/dev.yuler.ear/extension")
            .join(kind));
    }
    #[cfg(target_os = "windows")]
    {
        let base = env::var("LOCALAPPDATA")
            .or_else(|_| env::var("APPDATA"))
            .map_err(|_| "LOCALAPPDATA/APPDATA is not set".to_string())?;
        return Ok(PathBuf::from(base)
            .join("dev.yuler.ear")
            .join("extension")
            .join(kind));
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
        Ok(dir.join("ear/extension").join(kind))
    }
}

fn parse_version_file(body: &str) -> Result<String, String> {
    let ver = strip_extension_version_prefix(body);
    if ver.is_empty() {
        return Err("Empty VERSION file in extension-latest release".to_string());
    }
    Ok(ver.to_string())
}

fn resolve_latest_extension_version(repo: &str) -> Result<String, String> {
    let url = format!(
        "https://github.com/{repo}/releases/download/{EXTENSION_LATEST_TAG}/VERSION"
    );
    let out = Command::new("curl")
        .args(["-fsSL", &url])
        .output()
        .map_err(|e| format!("Failed to run curl: {e}"))?;
    if !out.status.success() {
        let stderr = String::from_utf8_lossy(&out.stderr);
        return Err(format!(
            "Failed to query latest extension version from {url}: {}",
            stderr.trim()
        ));
    }
    let body = String::from_utf8_lossy(&out.stdout);
    parse_version_file(&body)
}

fn extract_zip(zip_path: &Path, dest_dir: &Path) -> Result<(), String> {
    fs::create_dir_all(dest_dir)
        .map_err(|e| format!("Failed to create {}: {e}", dest_dir.display()))?;

    #[cfg(target_os = "windows")]
    {
        let status = Command::new("powershell")
            .args([
                "-NoProfile",
                "-Command",
                &format!(
                    "Expand-Archive -LiteralPath '{}' -DestinationPath '{}' -Force",
                    zip_path.display(),
                    dest_dir.display()
                ),
            ])
            .status()
            .map_err(|e| format!("Failed to run PowerShell Expand-Archive: {e}"))?;
        if status.success() {
            return Ok(());
        }
        return Err("PowerShell Expand-Archive failed".to_string());
    }

    #[cfg(not(target_os = "windows"))]
    {
        if let Ok(st) = Command::new("unzip")
            .args([
                "-qo",
                &zip_path.to_string_lossy(),
                "-d",
                &dest_dir.to_string_lossy(),
            ])
            .status()
        {
            if st.success() {
                return Ok(());
            }
        }
        if let Ok(st) = Command::new("python3")
            .args([
                "-c",
                "import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])",
                &zip_path.to_string_lossy(),
                &dest_dir.to_string_lossy(),
            ])
            .status()
        {
            if st.success() {
                return Ok(());
            }
        }
        Err("Failed to extract extension zip (install `unzip` or `python3`)".to_string())
    }
}

fn copy_dir_recursive(src: &Path, dst: &Path) -> Result<(), String> {
    fs::create_dir_all(dst).map_err(|e| format!("mkdir {}: {e}", dst.display()))?;
    for entry in fs::read_dir(src).map_err(|e| format!("read_dir {}: {e}", src.display()))? {
        let entry = entry.map_err(|e| e.to_string())?;
        let src_path = entry.path();
        let dst_path = dst.join(entry.file_name());
        if src_path.is_dir() {
            copy_dir_recursive(&src_path, &dst_path)?;
        } else {
            fs::copy(&src_path, &dst_path)
                .map_err(|e| format!("copy {} -> {}: {e}", src_path.display(), dst_path.display()))?;
        }
    }
    Ok(())
}

/// Returns a hidden sibling path of dest_dir used for staging or backup.
fn sibling_bundle_temp(dest_dir: &Path, label: &str) -> PathBuf {
    let name = dest_dir
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| "bundle".to_string());
    let parent = dest_dir
        .parent()
        .map(Path::to_path_buf)
        .unwrap_or_else(|| PathBuf::from("."));
    parent.join(format!(".{name}.{label}-{}", std::process::id()))
}

/// Moves staging_dir into dest_dir, keeping the previous dest_dir unless the swap succeeds.
fn replace_bundle_dir(staging_dir: &Path, dest_dir: &Path) -> Result<(), String> {
    if !dest_dir.exists() {
        return fs::rename(staging_dir, dest_dir).map_err(|e| {
            format!(
                "Failed to move staged extension {} -> {}: {e}",
                staging_dir.display(),
                dest_dir.display()
            )
        });
    }

    let backup_dir = sibling_bundle_temp(dest_dir, "backup");
    let _ = fs::remove_dir_all(&backup_dir);
    fs::rename(dest_dir, &backup_dir).map_err(|e| {
        format!(
            "Failed to move previous extension {} aside: {e}",
            dest_dir.display()
        )
    })?;

    match fs::rename(staging_dir, dest_dir) {
        Ok(()) => {
            let _ = fs::remove_dir_all(&backup_dir);
            Ok(())
        }
        Err(e) => {
            if let Err(restore_err) = fs::rename(&backup_dir, dest_dir) {
                return Err(format!(
                    "Failed to install staged extension {}: {e}; also failed to restore previous extension from {}: {restore_err}",
                    staging_dir.display(),
                    backup_dir.display()
                ));
            }
            Err(format!(
                "Failed to install staged extension {} -> {}: {e}",
                staging_dir.display(),
                dest_dir.display()
            ))
        }
    }
}

pub fn download_and_unpack_extension(
    kind: &str,
    target: &ExtensionReleaseTarget,
    force: bool,
) -> Result<BundleInstallResult, String> {
    let repo = github_repo();
    let tag = target.version_label.clone();

    let dest_dir = extension_bundle_dir(kind)?;
    let previous_version = read_manifest_version(&dest_dir);
    if !force {
        if let Some(ref prev) = previous_version {
            if versions_match(prev, &tag) {
                return Ok(BundleInstallResult {
                    kind: kind.to_string(),
                    tag,
                    previous_version,
                    skipped: true,
                    dest_dir,
                });
            }
        }
    }

    let asset = format!("ear-extension-{kind}.zip");
    let base_url = format!(
        "https://github.com/{repo}/releases/download/{}",
        target.download_tag
    );
    let url = format!("{base_url}/{asset}");
    let checksums_url = format!("{base_url}/checksums.txt");
    let tmp_dir = env::temp_dir().join(format!("ear-ext-dl-{}-{}", std::process::id(), kind));
    let _ = fs::remove_dir_all(&tmp_dir);
    fs::create_dir_all(&tmp_dir)
        .map_err(|e| format!("Failed to create temp dir {}: {e}", tmp_dir.display()))?;

    let checksums_out = Command::new("curl")
        .args(["-fsSL", &checksums_url])
        .output()
        .map_err(|e| format!("Failed to run curl: {e}"))?;
    if !checksums_out.status.success() {
        let _ = fs::remove_dir_all(&tmp_dir);
        let stderr = String::from_utf8_lossy(&checksums_out.stderr);
        return Err(format!(
            "Failed to download checksums.txt ({}): {}",
            target.download_tag,
            stderr.trim()
        ));
    }
    let checksums_text = String::from_utf8_lossy(&checksums_out.stdout).into_owned();

    let zip_path = tmp_dir.join(&asset);
    let dl_out = Command::new("curl")
        .args(["-fsSL", &url, "-o", &zip_path.to_string_lossy()])
        .output()
        .map_err(|e| format!("Failed to run curl: {e}"))?;

    if !dl_out.status.success() {
        let _ = fs::remove_dir_all(&tmp_dir);
        let stderr = String::from_utf8_lossy(&dl_out.stderr);
        return Err(format!("Failed to download {asset} ({tag}): {}", stderr.trim()));
    }

    if let Err(err) = verify_file_checksum(&zip_path, &asset, &checksums_text) {
        let _ = fs::remove_dir_all(&tmp_dir);
        return Err(err);
    }

    let unpacked_dir = tmp_dir.join("unpacked");
    if let Err(err) = extract_zip(&zip_path, &unpacked_dir) {
        let _ = fs::remove_dir_all(&tmp_dir);
        return Err(err);
    }

    // Stage next to dest_dir so the final swap is a same-filesystem rename and a
    // failed copy leaves the previously installed extension untouched.
    let staging_dir = sibling_bundle_temp(&dest_dir, "staging");
    let _ = fs::remove_dir_all(&staging_dir);
    let copy_res = copy_dir_recursive(&unpacked_dir, &staging_dir);
    let _ = fs::remove_dir_all(&tmp_dir);
    if let Err(err) = copy_res {
        let _ = fs::remove_dir_all(&staging_dir);
        return Err(err);
    }

    if let Err(err) = replace_bundle_dir(&staging_dir, &dest_dir) {
        let _ = fs::remove_dir_all(&staging_dir);
        return Err(err);
    }

    Ok(BundleInstallResult {
        kind: kind.to_string(),
        tag,
        previous_version,
        skipped: false,
        dest_dir,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_version_file_and_normalize_tag() {
        assert_eq!(parse_version_file("0.4.2\n").unwrap(), "0.4.2");
        assert_eq!(parse_version_file("extension-v0.4.2").unwrap(), "0.4.2");
        assert!(parse_version_file("   \n").is_err());

        assert_eq!(normalize_explicit_extension_tag("0.4.2"), "extension-v0.4.2");
        assert_eq!(
            normalize_explicit_extension_tag("extension-v0.4.2"),
            "extension-v0.4.2"
        );
        assert_eq!(normalize_explicit_extension_tag("v0.4.2"), "v0.4.2");
    }

    #[test]
    fn legacy_release_tag_detection() {
        assert!(is_legacy_release_tag("v0.0.124"));
        assert!(!is_legacy_release_tag("desktop-v0.1.0"));
        assert!(!is_legacy_release_tag("macos-v0.0.1"));
        assert!(!is_legacy_release_tag("extension-latest"));
        assert!(!is_legacy_release_tag("v"));
        assert_eq!(
            parse_latest_tag_from_json(r#"{"tag_name": "v0.0.124"}"#).unwrap(),
            "v0.0.124"
        );
    }

    fn temp_root(label: &str) -> PathBuf {
        let root = std::env::temp_dir().join(format!(
            "ear_bundle_{label}_{}_{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        fs::create_dir_all(&root).unwrap();
        root
    }

    #[test]
    fn test_replace_bundle_dir_swaps_in_staging() {
        let root = temp_root("swap");
        let dest = root.join("chrome");
        fs::create_dir_all(&dest).unwrap();
        fs::write(dest.join("manifest.json"), "old").unwrap();
        let staging = sibling_bundle_temp(&dest, "staging");
        fs::create_dir_all(&staging).unwrap();
        fs::write(staging.join("manifest.json"), "new").unwrap();

        replace_bundle_dir(&staging, &dest).unwrap();

        assert_eq!(fs::read_to_string(dest.join("manifest.json")).unwrap(), "new");
        assert!(!staging.exists());
        assert!(!sibling_bundle_temp(&dest, "backup").exists());
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn test_replace_bundle_dir_installs_when_dest_missing() {
        let root = temp_root("fresh");
        let dest = root.join("chrome");
        let staging = sibling_bundle_temp(&dest, "staging");
        fs::create_dir_all(&staging).unwrap();
        fs::write(staging.join("manifest.json"), "new").unwrap();

        replace_bundle_dir(&staging, &dest).unwrap();

        assert_eq!(fs::read_to_string(dest.join("manifest.json")).unwrap(), "new");
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn test_replace_bundle_dir_keeps_previous_when_staging_missing() {
        let root = temp_root("keep");
        let dest = root.join("chrome");
        fs::create_dir_all(&dest).unwrap();
        fs::write(dest.join("manifest.json"), "old").unwrap();
        let staging = sibling_bundle_temp(&dest, "staging");

        assert!(replace_bundle_dir(&staging, &dest).is_err());

        assert_eq!(fs::read_to_string(dest.join("manifest.json")).unwrap(), "old");
        assert!(!sibling_bundle_temp(&dest, "backup").exists());
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn test_extension_bundle_dir_ends_with_kind() {
        let dir = extension_bundle_dir("chrome").unwrap();
        assert_eq!(dir.file_name().and_then(|s| s.to_str()), Some("chrome"));
        assert_eq!(
            dir.parent().and_then(|p| p.file_name()).and_then(|s| s.to_str()),
            Some("extension")
        );
    }

    #[test]
    fn test_read_manifest_version_and_match() {
        let root = temp_root("version");
        assert_eq!(read_manifest_version(&root), None);
        fs::write(root.join("manifest.json"), r#"{"version":"0.0.92"}"#).unwrap();
        assert_eq!(read_manifest_version(&root).as_deref(), Some("0.0.92"));

        assert!(versions_match("0.0.92", "v0.0.92"));
        assert!(versions_match("0.0.92", "extension-v0.0.92"));
        assert!(versions_match("v0.0.92", "0.0.92"));
        assert!(!versions_match("0.0.91", "extension-v0.0.92"));
        assert!(!versions_match("", "extension-v0.0.92"));
        let _ = fs::remove_dir_all(&root);
    }
}
