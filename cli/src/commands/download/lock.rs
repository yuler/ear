use crate::commands::download::library_sync::now_millis;
use serde::{Deserialize, Serialize};
use std::fmt;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct DownloadLockInfo {
    pub pid: u32,
    #[serde(default = "default_source")]
    pub source: String,
    #[serde(default)]
    pub started_at: u64,
}

fn default_source() -> String {
    "cli".to_string()
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DownloadLockError {
    AlreadyInProgress {
        output_path: PathBuf,
        holder: Option<DownloadLockInfo>,
    },
    Io(String),
}

impl fmt::Display for DownloadLockError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            DownloadLockError::AlreadyInProgress {
                output_path,
                holder: Some(info),
            } => write!(
                f,
                "Another download for {} is already in progress (source: {}, pid {})",
                output_path.display(),
                info.source,
                info.pid
            ),
            DownloadLockError::AlreadyInProgress {
                output_path,
                holder: None,
            } => write!(
                f,
                "Another download for {} is already in progress",
                output_path.display()
            ),
            DownloadLockError::Io(msg) => write!(f, "{msg}"),
        }
    }
}

pub fn lock_path_for(output_path: &Path) -> PathBuf {
    output_path.with_extension("download.lock")
}

/// Parse lock file contents: supports JSON `DownloadLockInfo` and legacy plain-PID files.
pub fn parse_lock_contents(contents: &str) -> Option<DownloadLockInfo> {
    let trimmed = contents.trim();
    if trimmed.is_empty() {
        return None;
    }
    if let Ok(info) = serde_json::from_str::<DownloadLockInfo>(trimmed) {
        return Some(info);
    }
    trimmed.parse::<u32>().ok().map(|pid| DownloadLockInfo {
        pid,
        source: default_source(),
        started_at: 0,
    })
}

pub struct DownloadLock {
    path: PathBuf,
}

impl DownloadLock {
    pub fn acquire(output_path: &Path, source: &str) -> Result<Self, DownloadLockError> {
        let lock_path = lock_path_for(output_path);
        let pid = std::process::id();
        let info = DownloadLockInfo {
            pid,
            source: if source.trim().is_empty() {
                default_source()
            } else {
                source.trim().to_string()
            },
            started_at: now_millis(),
        };
        let payload = serde_json::to_string(&info)
            .unwrap_or_else(|_| format!(r#"{{"pid":{pid},"source":"cli","startedAt":0}}"#));

        for _ in 0..2 {
            match OpenOptions::new()
                .write(true)
                .create_new(true)
                .open(&lock_path)
            {
                Ok(mut f) => {
                    let _ = f.write_all(payload.as_bytes());
                    return Ok(Self { path: lock_path });
                }
                Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => {
                    if let Ok(contents) = fs::read_to_string(&lock_path) {
                        if let Some(holder) = parse_lock_contents(&contents) {
                            if holder.pid != pid && is_process_alive(holder.pid) {
                                return Err(DownloadLockError::AlreadyInProgress {
                                    output_path: output_path.to_path_buf(),
                                    holder: Some(holder),
                                });
                            }
                        }
                    }
                    // Stale lock from a crashed process; remove and retry once
                    let _ = fs::remove_file(&lock_path);
                }
                Err(e) => {
                    return Err(DownloadLockError::Io(format!(
                        "Failed to create download lock {}: {e}",
                        lock_path.display()
                    )));
                }
            }
        }

        Err(DownloadLockError::AlreadyInProgress {
            output_path: output_path.to_path_buf(),
            holder: None,
        })
    }
}

impl Drop for DownloadLock {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.path);
    }
}

fn is_process_alive(pid: u32) -> bool {
    #[cfg(target_os = "linux")]
    {
        Path::new(&format!("/proc/{pid}")).exists()
    }
    #[cfg(all(unix, not(target_os = "linux")))]
    {
        extern "C" {
            fn kill(pid: i32, sig: i32) -> i32;
        }
        // EPERM means the process exists but is owned by another user (e.g. PID 1).
        const EPERM: i32 = 1;
        let Ok(pid_i32) = i32::try_from(pid) else {
            return false;
        };
        let res = unsafe { kill(pid_i32, 0) };
        if res == 0 {
            return true;
        }
        std::io::Error::last_os_error().raw_os_error() == Some(EPERM)
    }
    #[cfg(windows)]
    {
        // PROCESS_QUERY_LIMITED_INFORMATION works for processes owned by the same user.
        const PROCESS_QUERY_LIMITED_INFORMATION: u32 = 0x1000;
        const STILL_ACTIVE: u32 = 259;
        const ERROR_ACCESS_DENIED: i32 = 5;

        #[link(name = "kernel32")]
        extern "system" {
            fn OpenProcess(
                dw_desired_access: u32,
                b_inherit_handle: i32,
                dw_process_id: u32,
            ) -> *mut core::ffi::c_void;
            fn GetExitCodeProcess(h_process: *mut core::ffi::c_void, lp_exit_code: *mut u32)
                -> i32;
            fn CloseHandle(h_object: *mut core::ffi::c_void) -> i32;
        }

        let handle = unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid) };
        if handle.is_null() {
            // Access denied means the process exists but cannot be queried.
            return std::io::Error::last_os_error().raw_os_error() == Some(ERROR_ACCESS_DENIED);
        }
        let mut exit_code: u32 = 0;
        let ok = unsafe { GetExitCodeProcess(handle, &mut exit_code) };
        unsafe {
            CloseHandle(handle);
        }
        // If the exit code cannot be read, treat the lock as stale.
        ok != 0 && exit_code == STILL_ACTIVE
    }
    #[cfg(not(any(unix, windows)))]
    {
        // No way to verify the PID here; treat the lock as stale.
        let _ = pid;
        false
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_json_and_legacy_pid_lock_contents() {
        let json_lock = r#"{"pid":1234,"source":"extension","startedAt":1700000000000}"#;
        let parsed = parse_lock_contents(json_lock).unwrap();
        assert_eq!(parsed.pid, 1234);
        assert_eq!(parsed.source, "extension");
        assert_eq!(parsed.started_at, 1700000000000);

        let legacy = parse_lock_contents("4242\n").unwrap();
        assert_eq!(legacy.pid, 4242);
        assert_eq!(legacy.source, "cli");
        assert_eq!(legacy.started_at, 0);

        assert!(parse_lock_contents("").is_none());
        assert!(parse_lock_contents("not-a-pid").is_none());
    }

    #[test]
    fn lock_writes_json_source_prevents_concurrent_and_recovers_stale() {
        let temp_dir = std::env::temp_dir().join(format!("ear_lock_mod_test_{}", now_millis()));
        fs::create_dir_all(&temp_dir).unwrap();
        let target = temp_dir.join("sample.mp4");
        let lock_path = lock_path_for(&target);

        // Stale legacy lock with nonexistent PID should be recovered automatically
        fs::write(&lock_path, "99999999").unwrap();
        {
            let _guard =
                DownloadLock::acquire(&target, "extension").expect("stale lock should be recovered");
            assert!(lock_path.exists());
            let written = parse_lock_contents(&fs::read_to_string(&lock_path).unwrap()).unwrap();
            assert_eq!(written.pid, std::process::id());
            assert_eq!(written.source, "extension");
            assert!(written.started_at > 0);

            // Re-acquiring while held by another live PID (PID 1) must fail with holder info
            fs::write(
                &lock_path,
                r#"{"pid":1,"source":"extension","startedAt":123}"#,
            )
            .unwrap();
            let err = DownloadLock::acquire(&target, "desktop")
                .err()
                .expect("live PID lock must block");
            match err {
                DownloadLockError::AlreadyInProgress {
                    holder: Some(h), ..
                } => {
                    assert_eq!(h.pid, 1);
                    assert_eq!(h.source, "extension");
                }
                other => panic!("unexpected err: {other:?}"),
            }
        }
        // Lock removed on drop
        assert!(!lock_path.exists());
        let _ = fs::remove_dir_all(&temp_dir);
    }
}
