use std::env;
use std::path::{Path, PathBuf};

/// `ear install-cli`: make the current executable reachable as `ear`.
///
/// - macOS/Linux: symlink `~/.local/bin/ear` (or `$EAR_INSTALL_DIR/ear`) to the real exe.
/// - Windows: add the exe's directory to the user-level PATH (no admin rights).
pub fn run(_args: &[String]) -> Result<(), String> {
    let exe = env::current_exe()
        .and_then(|p| p.canonicalize())
        .map_err(|e| format!("Cannot resolve current executable: {e}"))?;
    install(&exe)
}

#[cfg(not(windows))]
fn install(exe: &Path) -> Result<(), String> {
    let dir = link_dir(
        env::var("EAR_INSTALL_DIR").ok().as_deref(),
        env::var("HOME").ok().as_deref(),
    )?;
    let link = link_into(exe, &dir)?;
    println!("Linked {} -> {}", link.display(), exe.display());
    if let Some(hint) = path_hint(&dir, env::var_os("PATH").as_deref()) {
        println!("{hint}");
    }
    Ok(())
}

/// Directory that will hold the `ear` link: `EAR_INSTALL_DIR` if set, else `$HOME/.local/bin`.
#[cfg(not(windows))]
fn link_dir(override_dir: Option<&str>, home: Option<&str>) -> Result<PathBuf, String> {
    if let Some(d) = override_dir.filter(|d| !d.is_empty()) {
        return Ok(PathBuf::from(d));
    }
    match home.filter(|h| !h.is_empty()) {
        Some(h) => Ok(Path::new(h).join(".local").join("bin")),
        None => Err("HOME is not set; set EAR_INSTALL_DIR instead".to_string()),
    }
}

/// Create `dir` if needed and (re)point `dir/ear` at `exe`.
#[cfg(not(windows))]
fn link_into(exe: &Path, dir: &Path) -> Result<PathBuf, String> {
    std::fs::create_dir_all(dir).map_err(|e| format!("Cannot create {}: {e}", dir.display()))?;
    let link = dir.join("ear");
    if link.symlink_metadata().is_ok() {
        if link.is_dir() && !link.is_symlink() {
            return Err(format!("{} is a directory", link.display()));
        }
        std::fs::remove_file(&link)
            .map_err(|e| format!("Cannot replace {}: {e}", link.display()))?;
    }
    std::os::unix::fs::symlink(exe, &link)
        .map_err(|e| format!("Cannot create {}: {e}", link.display()))?;
    Ok(link)
}

/// A PATH hint when `dir` is not on `path`, otherwise `None`.
#[cfg(not(windows))]
fn path_hint(dir: &Path, path: Option<&std::ffi::OsStr>) -> Option<String> {
    let on_path = path.is_some_and(|p| env::split_paths(p).any(|e| e == dir));
    if on_path {
        return None;
    }
    let shown = match env::var("HOME") {
        Ok(h) if dir == Path::new(&h).join(".local").join("bin") => "$HOME/.local/bin".to_string(),
        _ => dir.display().to_string(),
    };
    Some(format!(
        "{} is not on your PATH. Add this line to your shell profile:\n  export PATH=\"{shown}:$PATH\"",
        dir.display()
    ))
}

#[cfg(windows)]
fn install(exe: &Path) -> Result<(), String> {
    use std::process::Command;
    let dir = exe
        .parent()
        .ok_or_else(|| "Executable has no parent directory".to_string())?;
    let dir = dir.display().to_string();
    let dir = dir.strip_prefix(r"\\?\").unwrap_or(&dir).to_string();

    let get = Command::new("powershell")
        .args([
            "-NoProfile",
            "-Command",
            "[Environment]::GetEnvironmentVariable('Path','User')",
        ])
        .output()
        .map_err(|e| format!("Cannot run powershell: {e}"))?;
    let current = String::from_utf8_lossy(&get.stdout).trim().to_string();

    match add_to_path_list(&current, &dir) {
        None => println!("{dir} is already on your user PATH."),
        Some(updated) => {
            let status = Command::new("powershell")
                .args([
                    "-NoProfile",
                    "-Command",
                    "[Environment]::SetEnvironmentVariable('Path',$args[0],'User')",
                    &updated,
                ])
                .status()
                .map_err(|e| format!("Cannot run powershell: {e}"))?;
            if !status.success() {
                return Err("Failed to update user PATH".to_string());
            }
            println!("Added {dir} to your user PATH. Open a new terminal to use `ear`.");
        }
    }
    Ok(())
}

/// Return the new `;`-separated PATH with `dir` appended, or `None` if already present.
#[cfg_attr(not(windows), allow(dead_code))]
fn add_to_path_list(current: &str, dir: &str) -> Option<String> {
    let norm = |s: &str| s.trim().trim_end_matches(['\\', '/']).to_lowercase();
    let target = norm(dir);
    if current.split(';').any(|e| norm(e) == target) {
        return None;
    }
    if current.trim().is_empty() {
        Some(dir.to_string())
    } else {
        Some(format!("{};{}", current.trim_end_matches(';'), dir))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn path_list_is_idempotent() {
        assert_eq!(add_to_path_list("", r"C:\Ear"), Some(r"C:\Ear".into()));
        assert_eq!(
            add_to_path_list(r"C:\A;", r"C:\Ear"),
            Some(r"C:\A;C:\Ear".into())
        );
        assert_eq!(add_to_path_list(r"C:\A;c:\ear\", r"C:\Ear"), None);
    }

    #[cfg(not(windows))]
    mod unix {
        use super::super::*;
        use std::ffi::OsString;

        fn temp_home(name: &str) -> PathBuf {
            let p = env::temp_dir().join(format!("ear-install-cli-{name}-{}", std::process::id()));
            let _ = std::fs::remove_dir_all(&p);
            std::fs::create_dir_all(&p).unwrap();
            p
        }

        fn fake_exe(home: &Path, name: &str) -> PathBuf {
            let exe = home.join(name);
            std::fs::write(&exe, b"x").unwrap();
            exe
        }

        #[test]
        fn creates_dir_and_link() {
            let home = temp_home("create");
            let exe = fake_exe(&home, "ear-a");
            let dir = link_dir(None, home.to_str()).unwrap();
            assert_eq!(dir, home.join(".local/bin"));
            let link = link_into(&exe, &dir).unwrap();
            assert_eq!(std::fs::read_link(&link).unwrap(), exe);
        }

        #[test]
        fn overwrites_existing_link() {
            let home = temp_home("overwrite");
            let a = fake_exe(&home, "ear-a");
            let b = fake_exe(&home, "ear-b");
            let dir = link_dir(None, home.to_str()).unwrap();
            link_into(&a, &dir).unwrap();
            let link = link_into(&b, &dir).unwrap();
            assert_eq!(std::fs::read_link(&link).unwrap(), b);
        }

        #[test]
        fn install_dir_override_wins() {
            let home = temp_home("override");
            let custom = home.join("custom");
            let dir = link_dir(custom.to_str(), home.to_str()).unwrap();
            assert_eq!(dir, custom);
            assert!(link_dir(None, None).is_err());
        }

        #[test]
        fn hint_only_when_not_on_path() {
            let dir = PathBuf::from("/tmp/ear-hint-test/bin");
            let on: OsString = env::join_paths(["/usr/bin", "/tmp/ear-hint-test/bin"]).unwrap();
            let off: OsString = env::join_paths(["/usr/bin"]).unwrap();
            assert!(path_hint(&dir, Some(&on)).is_none());
            let hint = path_hint(&dir, Some(&off)).unwrap();
            assert!(hint.contains("export PATH=\"/tmp/ear-hint-test/bin:$PATH\""));
        }

        #[test]
        fn default_hint_uses_home_line() {
            let home = env::var("HOME").unwrap();
            let dir = Path::new(&home).join(".local/bin");
            let hint = path_hint(&dir, None).unwrap();
            assert!(hint.contains("export PATH=\"$HOME/.local/bin:$PATH\""));
        }
    }
}
