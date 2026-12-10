use crate::cli::{Cli, CompletionCommands, ShellArg};
use crate::emit::emit_json;
use clap::CommandFactory;
use clap_complete::generate;
use serde_json::json;
use std::env;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};

pub fn detect_shell() -> Option<ShellArg> {
    let shell_env = env::var("SHELL").ok()?;
    let name = Path::new(&shell_env)
        .file_name()?
        .to_string_lossy()
        .to_ascii_lowercase();
    match name.as_str() {
        "bash" => Some(ShellArg::Bash),
        "zsh" => Some(ShellArg::Zsh),
        "fish" => Some(ShellArg::Fish),
        "pwsh" | "powershell" => Some(ShellArg::Powershell),
        _ => None,
    }
}

pub fn completion_install_path(shell: ShellArg) -> Result<PathBuf, String> {
    let home = env::var("HOME")
        .or_else(|_| env::var("USERPROFILE"))
        .map_err(|_| "Could not determine home directory (HOME is not set)".to_string())?;
    let home_path = PathBuf::from(&home);
    let xdg_data = env::var("XDG_DATA_HOME")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| home_path.join(".local/share"));
    let xdg_config = env::var("XDG_CONFIG_HOME")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| home_path.join(".config"));

    let path = match shell {
        ShellArg::Bash => xdg_data.join("bash-completion/completions/ear"),
        ShellArg::Zsh => xdg_data.join("zsh/site-functions/_ear"),
        ShellArg::Fish => xdg_config.join("fish/completions/ear.fish"),
        ShellArg::Powershell => xdg_config.join("powershell/completions/ear.ps1"),
    };
    Ok(path)
}

fn zsh_fpath_hint(install_path: &Path) -> Option<String> {
    let dir = install_path.parent()?;
    let dir_str = dir.to_string_lossy();
    let home = env::var("HOME").ok()?;
    let zshrc = PathBuf::from(home).join(".zshrc");
    let has_dir = fs::read_to_string(&zshrc)
        .map(|content| content.contains(&*dir_str) || content.contains("zsh/site-functions"))
        .unwrap_or(false);
    if has_dir {
        None
    } else {
        Some(format!(
            "Add to ~/.zshrc if completions do not load automatically:\n  fpath=(\"{dir_str}\" $fpath)\n  autoload -Uz compinit && compinit"
        ))
    }
}

fn powershell_hint(install_path: &Path) -> String {
    format!(
        "Add to your PowerShell $PROFILE:\n  . \"{}\"",
        install_path.display()
    )
}

fn render_script(shell: ShellArg) -> Vec<u8> {
    let mut cmd = Cli::command();
    let mut buf = Vec::new();
    generate(shell.to_clap_shell(), &mut cmd, "ear", &mut buf);
    buf
}

fn resolve_shell(explicit: Option<ShellArg>) -> Result<ShellArg, String> {
    explicit.or_else(detect_shell).ok_or_else(|| {
        "Could not detect shell from $SHELL. Specify one explicitly: bash, zsh, fish, or powershell."
            .to_string()
    })
}

pub fn run(command: CompletionCommands, as_json: bool) -> Result<(), String> {
    match command {
        CompletionCommands::Generate { shell } => {
            let mut cmd = Cli::command();
            generate(shell.to_clap_shell(), &mut cmd, "ear", &mut io::stdout());
            Ok(())
        }
        CompletionCommands::Install { shell } => {
            let shell = resolve_shell(shell)?;
            let target = completion_install_path(shell)?;
            if let Some(parent) = target.parent() {
                fs::create_dir_all(parent)
                    .map_err(|e| format!("Failed to create {}: {e}", parent.display()))?;
            }
            let script = render_script(shell);
            fs::write(&target, script)
                .map_err(|e| format!("Failed to write {}: {e}", target.display()))?;

            let hint = match shell {
                ShellArg::Zsh => zsh_fpath_hint(&target),
                ShellArg::Powershell => Some(powershell_hint(&target)),
                ShellArg::Bash | ShellArg::Fish => None,
            };

            if as_json {
                emit_json(json!({
                    "v": 1,
                    "type": "completion",
                    "action": "install",
                    "shell": shell.as_str(),
                    "path": target.to_string_lossy(),
                    "hint": hint,
                }));
            } else {
                println!(
                    "Installed {} completions to {}",
                    shell.as_str(),
                    target.display()
                );
                if let Some(h) = hint {
                    println!("\n{h}");
                } else {
                    println!("Restart your shell (or open a new tab) to activate tab completions.");
                }
            }
            Ok(())
        }
        CompletionCommands::Uninstall { shell } => {
            let shell = resolve_shell(shell)?;
            let target = completion_install_path(shell)?;
            let removed = if target.exists() {
                fs::remove_file(&target)
                    .map_err(|e| format!("Failed to remove {}: {e}", target.display()))?;
                true
            } else {
                false
            };

            if as_json {
                emit_json(json!({
                    "v": 1,
                    "type": "completion",
                    "action": "uninstall",
                    "shell": shell.as_str(),
                    "path": target.to_string_lossy(),
                    "removed": removed,
                }));
            } else if removed {
                println!(
                    "Removed {} completions from {}",
                    shell.as_str(),
                    target.display()
                );
            } else {
                println!(
                    "No {} completion file found at {}",
                    shell.as_str(),
                    target.display()
                );
            }
            Ok(())
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn generates_non_empty_scripts_for_all_shells() {
        for shell in [
            ShellArg::Bash,
            ShellArg::Zsh,
            ShellArg::Fish,
            ShellArg::Powershell,
        ] {
            let bytes = render_script(shell);
            assert!(
                !bytes.is_empty(),
                "expected non-empty completion script for {}",
                shell.as_str()
            );
            let text = String::from_utf8(bytes).expect("utf-8 completion script");
            assert!(text.contains("ear"));
        }
    }
}
