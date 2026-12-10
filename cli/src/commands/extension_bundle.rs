use serde_json::Value;
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

pub struct BundleInstallResult {
    pub kind: String,
    pub tag: String,
    pub dest_dir: PathBuf,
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

fn resolve_latest_tag(repo: &str) -> Result<String, String> {
    let url = format!("https://api.github.com/repos/{repo}/releases/latest");
    let out = Command::new("curl")
        .args(["-fsSL", "-H", "Accept: application/vnd.github+json", &url])
        .output()
        .map_err(|e| format!("Failed to run curl: {e}"))?;
    if !out.status.success() {
        let stderr = String::from_utf8_lossy(&out.stderr);
        return Err(format!("Failed to query latest release for {repo}: {}", stderr.trim()));
    }
    let body = String::from_utf8_lossy(&out.stdout);
    parse_latest_tag_from_json(&body)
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

pub fn download_and_unpack_extension(
    kind: &str,
    version_tag: Option<&str>,
) -> Result<BundleInstallResult, String> {
    let repo = env::var("EAR_GITHUB_REPO")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| "yuler/ear".to_string());
    let tag = match version_tag.map(str::trim).filter(|s| !s.is_empty()) {
        Some(v) => v.to_string(),
        None => resolve_latest_tag(&repo)?,
    };

    let asset = format!("ear-extension-{kind}.zip");
    let url = format!("https://github.com/{repo}/releases/download/{tag}/{asset}");
    let tmp_dir = env::temp_dir().join(format!("ear-ext-dl-{}-{}", std::process::id(), kind));
    let _ = fs::remove_dir_all(&tmp_dir);
    fs::create_dir_all(&tmp_dir)
        .map_err(|e| format!("Failed to create temp dir {}: {e}", tmp_dir.display()))?;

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

    let unpacked_dir = tmp_dir.join("unpacked");
    if let Err(err) = extract_zip(&zip_path, &unpacked_dir) {
        let _ = fs::remove_dir_all(&tmp_dir);
        return Err(err);
    }

    let dest_dir = extension_bundle_dir(kind)?;
    let _ = fs::remove_dir_all(&dest_dir);
    let copy_res = copy_dir_recursive(&unpacked_dir, &dest_dir);
    let _ = fs::remove_dir_all(&tmp_dir);
    copy_res?;

    Ok(BundleInstallResult {
        kind: kind.to_string(),
        tag,
        dest_dir,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_latest_tag_from_json() {
        let tag = parse_latest_tag_from_json(r#"{"tag_name": "v0.4.2", "name": "v0.4.2"}"#).unwrap();
        assert_eq!(tag, "v0.4.2");
        assert!(parse_latest_tag_from_json(r#"{"name":"missing"}"#).is_err());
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
}
