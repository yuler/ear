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
    let outcome = link_into(exe, &dir)?;
    let link = dir.join("ear");
    match outcome {
        LinkOutcome::AlreadyInstalled => {
            println!("{} is already installed.", link.display());
        }
        LinkOutcome::Linked { backed_up } => {
            if let Some(bak) = backed_up {
                println!("Moved existing {} to {}", link.display(), bak.display());
            }
            println!("Linked {} -> {}", link.display(), exe.display());
        }
    }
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

/// Result of [`link_into`].
#[cfg(not(windows))]
#[derive(Debug, PartialEq, Eq)]
enum LinkOutcome {
    /// `dir/ear` now points at `exe` (a previous regular file, if any, was moved to `ear.bak`).
    Linked { backed_up: Option<PathBuf> },
    /// `dir/ear` is the running executable itself; nothing was changed.
    AlreadyInstalled,
}

/// Whether `path` is a regular file (not a symlink) that is the same file as `exe`.
#[cfg(not(windows))]
fn is_same_regular_file(path: &Path, exe: &Path) -> bool {
    use std::os::unix::fs::MetadataExt;
    let Ok(target) = std::fs::symlink_metadata(path) else {
        return false;
    };
    if !target.file_type().is_file() {
        return false;
    }
    std::fs::metadata(exe).is_ok_and(|e| target.dev() == e.dev() && target.ino() == e.ino())
}

/// Point `link` at `exe` by creating a temporary symlink next to it and renaming it
/// over `link`, so an existing symlink is replaced atomically.
#[cfg(not(windows))]
fn symlink_via_rename(exe: &Path, link: &Path) -> Result<(), String> {
    let tmp = link.with_file_name(format!(".ear.symlink-{}", std::process::id()));
    let _ = std::fs::remove_file(&tmp);
    std::os::unix::fs::symlink(exe, &tmp)
        .map_err(|e| format!("Cannot create {}: {e}", tmp.display()))?;
    if let Err(e) = std::fs::rename(&tmp, link) {
        let _ = std::fs::remove_file(&tmp);
        return Err(format!("Cannot create {}: {e}", link.display()));
    }
    Ok(())
}

/// Create `dir` if needed and (re)point `dir/ear` at `exe`.
///
/// - `dir/ear` is the running executable itself (a real file): leave it, already installed.
/// - `dir/ear` is a symlink or missing: (re)create the symlink via a temporary symlink + rename.
/// - `dir/ear` is some other regular file: move it to `dir/ear.bak`, then symlink. If `ear.bak`
///   already exists, refuse instead of overwriting it.
#[cfg(not(windows))]
fn link_into(exe: &Path, dir: &Path) -> Result<LinkOutcome, String> {
    std::fs::create_dir_all(dir).map_err(|e| format!("Cannot create {}: {e}", dir.display()))?;
    let link = dir.join("ear");
    let mut backed_up = None;
    if let Ok(meta) = link.symlink_metadata() {
        if meta.file_type().is_symlink() {
            // Existing link: replaced below via a temporary symlink + rename.
        } else if meta.is_dir() {
            return Err(format!("{} is a directory", link.display()));
        } else if is_same_regular_file(&link, exe) {
            return Ok(LinkOutcome::AlreadyInstalled);
        } else {
            let bak = dir.join("ear.bak");
            if bak.symlink_metadata().is_ok() {
                return Err(format!(
                    "{} is a regular file and {} already exists; move or remove one of them and retry",
                    link.display(),
                    bak.display()
                ));
            }
            std::fs::rename(&link, &bak)
                .map_err(|e| format!("Cannot move {} to {}: {e}", link.display(), bak.display()))?;
            backed_up = Some(bak);
        }
    }
    if let Err(e) = symlink_via_rename(exe, &link) {
        // Put a backed-up file back so the user is not left without `ear`.
        if let Some(bak) = &backed_up {
            let _ = std::fs::rename(bak, &link);
        }
        return Err(e);
    }
    Ok(LinkOutcome::Linked { backed_up })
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

/// PowerShell that prints the raw user PATH, without expanding `%VAR%` references.
#[cfg(windows)]
const READ_USER_PATH: &str = "$ErrorActionPreference = 'Stop'; [string](Get-Item -LiteralPath 'HKCU:\\Environment').GetValue('Path', $null, 'DoNotExpandEnvironmentNames')";

/// PowerShell that sets the user PATH from `$env:EAR_NEW_PATH`. The value travels in the
/// environment, not in argv: arguments after `-Command` are appended to the command text
/// and would not become `$args[0]`.
#[cfg(windows)]
const WRITE_USER_PATH: &str =
    "$ErrorActionPreference = 'Stop'; [Environment]::SetEnvironmentVariable('Path', $env:EAR_NEW_PATH, 'User')";

#[cfg(windows)]
fn read_user_path() -> Result<String, String> {
    use std::process::Command;
    let out = Command::new("powershell")
        .args(["-NoProfile", "-Command", READ_USER_PATH])
        .output()
        .map_err(|e| format!("Cannot run powershell: {e}"))?;
    if !out.status.success() {
        let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
        return Err(format!("Failed to read user PATH: {err}"));
    }
    Ok(String::from_utf8_lossy(&out.stdout)
        .trim_end_matches(['\r', '\n'])
        .to_string())
}

#[cfg(windows)]
fn install(exe: &Path) -> Result<(), String> {
    use std::process::Command;
    let dir = exe
        .parent()
        .ok_or_else(|| "Executable has no parent directory".to_string())?;
    let dir = dir.display().to_string();
    let dir = dir.strip_prefix(r"\\?\").unwrap_or(&dir).to_string();

    let current = read_user_path()?;

    match add_to_path_list(&current, &dir) {
        None => println!("{dir} is already on your user PATH."),
        Some(updated) => {
            let status = Command::new("powershell")
                .args(["-NoProfile", "-Command", WRITE_USER_PATH])
                .env("EAR_NEW_PATH", &updated)
                .status()
                .map_err(|e| format!("Cannot run powershell: {e}"))?;
            if !status.success() {
                return Err("Failed to update user PATH".to_string());
            }
            let readback = read_user_path()?;
            if readback != updated {
                return Err(format!(
                    "User PATH did not match after update (expected {updated:?}, got {readback:?})"
                ));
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
            let outcome = link_into(&exe, &dir).unwrap();
            assert_eq!(outcome, LinkOutcome::Linked { backed_up: None });
            assert_eq!(std::fs::read_link(dir.join("ear")).unwrap(), exe);
        }

        #[test]
        fn overwrites_existing_link() {
            let home = temp_home("overwrite");
            let a = fake_exe(&home, "ear-a");
            let b = fake_exe(&home, "ear-b");
            let dir = link_dir(None, home.to_str()).unwrap();
            link_into(&a, &dir).unwrap();
            link_into(&b, &dir).unwrap();
            assert_eq!(std::fs::read_link(dir.join("ear")).unwrap(), b);
        }

        #[test]
        fn real_file_that_is_the_running_exe_is_left_alone() {
            let home = temp_home("self");
            let dir = link_dir(None, home.to_str()).unwrap();
            std::fs::create_dir_all(&dir).unwrap();
            let exe = dir.join("ear");
            std::fs::write(&exe, b"binary").unwrap();

            let outcome = link_into(&exe, &dir).unwrap();

            assert_eq!(outcome, LinkOutcome::AlreadyInstalled);
            let meta = std::fs::symlink_metadata(&exe).unwrap();
            assert!(
                meta.file_type().is_file(),
                "must stay a real file, not a symlink"
            );
            assert_eq!(std::fs::read(&exe).unwrap(), b"binary");
        }

        #[test]
        fn hard_link_to_the_running_exe_is_left_alone() {
            let home = temp_home("hardlink");
            let exe = fake_exe(&home, "ear-real");
            let dir = link_dir(None, home.to_str()).unwrap();
            std::fs::create_dir_all(&dir).unwrap();
            std::fs::hard_link(&exe, dir.join("ear")).unwrap();

            assert_eq!(
                link_into(&exe, &dir).unwrap(),
                LinkOutcome::AlreadyInstalled
            );
            assert!(std::fs::symlink_metadata(dir.join("ear"))
                .unwrap()
                .file_type()
                .is_file());
        }

        #[test]
        fn backs_up_other_regular_file() {
            let home = temp_home("backup");
            let exe = fake_exe(&home, "ear-a");
            let dir = link_dir(None, home.to_str()).unwrap();
            std::fs::create_dir_all(&dir).unwrap();
            std::fs::write(dir.join("ear"), b"other").unwrap();

            let outcome = link_into(&exe, &dir).unwrap();

            assert_eq!(
                outcome,
                LinkOutcome::Linked {
                    backed_up: Some(dir.join("ear.bak"))
                }
            );
            assert_eq!(std::fs::read_link(dir.join("ear")).unwrap(), exe);
            assert_eq!(std::fs::read(dir.join("ear.bak")).unwrap(), b"other");
        }

        #[test]
        fn refuses_to_overwrite_existing_backup() {
            let home = temp_home("backup-exists");
            let exe = fake_exe(&home, "ear-a");
            let dir = link_dir(None, home.to_str()).unwrap();
            std::fs::create_dir_all(&dir).unwrap();
            std::fs::write(dir.join("ear"), b"other").unwrap();
            std::fs::write(dir.join("ear.bak"), b"older").unwrap();

            assert!(link_into(&exe, &dir).is_err());
            assert_eq!(std::fs::read(dir.join("ear")).unwrap(), b"other");
            assert_eq!(std::fs::read(dir.join("ear.bak")).unwrap(), b"older");
        }

        #[test]
        fn replacing_symlink_leaves_no_temp_file() {
            let home = temp_home("replace-link");
            let a = fake_exe(&home, "ear-a");
            let b = fake_exe(&home, "ear-b");
            let dir = link_dir(None, home.to_str()).unwrap();
            link_into(&a, &dir).unwrap();
            link_into(&b, &dir).unwrap();
            let names: Vec<_> = std::fs::read_dir(&dir)
                .unwrap()
                .map(|e| e.unwrap().file_name())
                .collect();
            assert_eq!(names, vec![std::ffi::OsString::from("ear")]);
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
