use std::path::Path;
use std::process::Command;

/// Extracts the expected lowercase SHA-256 hex digest for `asset_name` from a
/// `checksums.txt` file (standard `sha256sum` / `shasum -a 256` format).
pub fn parse_checksum_for_asset(checksums_text: &str, asset_name: &str) -> Option<String> {
    for line in checksums_text.lines() {
        let mut parts = line.split_whitespace();
        let hash = parts.next()?;
        let name = parts.next()?;
        let normalized_name = name.trim_start_matches('*');
        if normalized_name == asset_name && !hash.is_empty() {
            return Some(hash.to_ascii_lowercase());
        }
    }
    None
}

/// Computes the lowercase SHA-256 hex digest of `path` using OS-provided tools.
pub fn sha256_file(path: &Path) -> Result<String, String> {
    #[cfg(target_os = "windows")]
    {
        let out = Command::new("powershell")
            .args([
                "-NoProfile",
                "-Command",
                &format!(
                    "(Get-FileHash -Algorithm SHA256 -LiteralPath '{}').Hash",
                    path.display()
                ),
            ])
            .output()
            .map_err(|e| format!("Failed to run PowerShell Get-FileHash: {e}"))?;
        if !out.status.success() {
            let stderr = String::from_utf8_lossy(&out.stderr);
            return Err(format!("Get-FileHash failed: {}", stderr.trim()));
        }
        let hash = String::from_utf8_lossy(&out.stdout)
            .trim()
            .to_ascii_lowercase();
        if hash.len() == 64 {
            return Ok(hash);
        }
        return Err(format!("Unexpected SHA256 output from Get-FileHash: {hash}"));
    }

    #[cfg(not(target_os = "windows"))]
    {
        if let Ok(out) = Command::new("sha256sum").arg(path).output() {
            if out.status.success() {
                let stdout = String::from_utf8_lossy(&out.stdout);
                if let Some(hash) = stdout.split_whitespace().next() {
                    return Ok(hash.to_ascii_lowercase());
                }
            }
        }
        if let Ok(out) = Command::new("shasum").args(["-a", "256"]).arg(path).output() {
            if out.status.success() {
                let stdout = String::from_utf8_lossy(&out.stdout);
                if let Some(hash) = stdout.split_whitespace().next() {
                    return Ok(hash.to_ascii_lowercase());
                }
            }
        }
        Err("Neither sha256sum nor shasum is available to verify checksums".to_string())
    }
}

pub fn verify_file_checksum(
    file_path: &Path,
    asset_name: &str,
    checksums_text: &str,
) -> Result<(), String> {
    let expected = parse_checksum_for_asset(checksums_text, asset_name)
        .ok_or_else(|| format!("No checksum entry for {asset_name} in checksums.txt"))?;
    let actual = sha256_file(file_path)?;
    if actual != expected {
        return Err(format!(
            "SHA256 checksum mismatch for {asset_name} (expected {expected}, got {actual})"
        ));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    #[test]
    fn parse_checksum_matches_plain_and_binary_mode() {
        let text = "\
AABBCC  Ear-cli-linux-x86_64.tar.gz
112233 *Ear-cli-macos-aarch64.tar.gz
";
        assert_eq!(
            parse_checksum_for_asset(text, "Ear-cli-linux-x86_64.tar.gz").as_deref(),
            Some("aabbcc")
        );
        assert_eq!(
            parse_checksum_for_asset(text, "Ear-cli-macos-aarch64.tar.gz").as_deref(),
            Some("112233")
        );
        assert_eq!(parse_checksum_for_asset(text, "missing.zip"), None);
    }

    #[test]
    fn sha256_and_verify_work_on_file() {
        let tmp = std::env::temp_dir().join(format!("ear_sha_test_{}.txt", std::process::id()));
        fs::write(&tmp, b"hello\n").unwrap();
        let expected = "5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03";
        let actual = sha256_file(&tmp).unwrap();
        assert_eq!(actual, expected);

        let sums = format!("{expected}  hello.txt\n");
        verify_file_checksum(&tmp, "hello.txt", &sums).unwrap();
        assert!(verify_file_checksum(&tmp, "hello.txt", "0000  hello.txt\n").is_err());
        let _ = fs::remove_file(&tmp);
    }
}
