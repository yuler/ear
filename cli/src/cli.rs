use clap::{Args, Parser, Subcommand, ValueEnum};
use std::path::PathBuf;

#[derive(Debug, Parser)]
#[command(
    name = "ear",
    disable_version_flag = true,
    about = "Ear CLI — YouTube video, audio, and subtitle engine",
    long_about = "Ear CLI is the core engine behind Ear Desktop and the Ear browser extension.\n\nUse it directly from the terminal for human-readable output, or pass --json\nfor machine-readable JSON / NDJSON event streams."
)]
pub struct Cli {
    /// Print version information
    #[arg(short = 'V', long = "version")]
    pub version: bool,

    /// Output machine-readable JSON (or NDJSON event stream for long-running commands)
    #[arg(long, global = true)]
    pub json: bool,

    #[command(subcommand)]
    pub command: Option<Commands>,
}

#[derive(Debug, Subcommand)]
pub enum Commands {
    /// Parse a YouTube video's metadata, available qualities, and subtitle tracks
    #[command(after_help = "Examples:\n  ear parse https://www.youtube.com/watch?v=dQw4w9WgXcQ\n  ear parse dQw4w9WgXcQ --json")]
    Parse(ParseArgs),

    /// Fetch and format subtitles for a YouTube video or timedtext URL
    #[command(after_help = "Examples:\n  ear captions dQw4w9WgXcQ --lang en --format srt\n  ear captions dQw4w9WgXcQ --json")]
    Captions(CaptionsArgs),

    /// Download YouTube video/audio and subtitles to local disk or the Ear library
    #[command(after_help = "Examples:\n  ear download https://www.youtube.com/watch?v=dQw4w9WgXcQ -q 720p\n  ear download dQw4w9WgXcQ -q audio -o ~/Downloads/audio.m4a")]
    Download(DownloadArgs),

    /// List or refresh curated YouTube learning videos
    #[command(after_help = "Examples:\n  ear discover\n  ear discover --refresh --json")]
    Discover(DiscoverArgs),

    /// Start the local LAN mirror server for iOS pairing and media sync
    #[command(after_help = "Examples:\n  ear serve\n  ear serve --port 32783 --name \"My Mac\"")]
    Serve(ServeArgs),

    /// Discover DLNA TVs and cast local videos over LAN
    #[command(after_help = "Examples:\n  ear cast\n  ear cast --json")]
    Cast(CastArgs),

    /// Check local dependencies (ffmpeg, yt-dlp, curl, and environment health)
    #[command(alias = "check", after_help = "Examples:\n  ear doctor\n  ear doctor --preflight --json")]
    Doctor(DoctorArgs),

    /// Install, upgrade, uninstall, or inspect the Ear browser extension and native host
    #[command(alias = "ext", after_help = "Examples:\n  ear extension install\n  ear extension upgrade\n  ear extension install --browser firefox\n  ear extension status")]
    Extension {
        #[command(subcommand)]
        command: Option<ExtensionCommands>,
    },

    /// Open a URL in the browser or reveal a file/directory in the native file manager
    #[command(after_help = "Examples:\n  ear open ~/Downloads/video.mp4\n  ear open https://ear.yuler.dev")]
    Open(OpenArgs),

    /// Generate or install shell completions (bash, zsh, fish, powershell)
    #[command(after_help = "Examples:\n  ear completion install\n  ear completion install zsh\n  ear completion generate fish")]
    Completion {
        #[command(subcommand)]
        command: CompletionCommands,
    },

    /// Link the `ear` CLI into PATH (macOS/Linux symlink or Windows user PATH)
    #[command(
        name = "install-cli",
        after_help = "Examples:\n  ear install-cli\n  EAR_INSTALL_DIR=/usr/local/bin ear install-cli"
    )]
    InstallCli,

    /// Upgrade the standalone `ear` CLI to the latest release
    #[command(
        alias = "self-update",
        after_help = "Examples:\n  ear upgrade\n  ear upgrade --check\n  ear upgrade --force"
    )]
    Upgrade(UpgradeArgs),

    /// Query available disk space for a directory (internal client command)
    #[command(hide = true)]
    Storage(StorageArgs),

    /// Probe local MP4 video dimensions (internal client command)
    #[command(hide = true)]
    Probe(ProbeArgs),

    /// Run the browser Native Messaging stdio bridge (internal client command)
    #[command(name = "native-host", hide = true)]
    NativeHost {
        /// Browser-supplied caller metadata (e.g. Chrome origin, `--parent-window=...`, Firefox manifest path)
        #[arg(trailing_var_arg = true, allow_hyphen_values = true, hide = true)]
        _browser_args: Vec<String>,
    },
}

#[derive(Debug, Args)]
pub struct ParseArgs {
    /// YouTube video URL or 11-character video ID
    #[arg(allow_hyphen_values = true)]
    pub target: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, ValueEnum)]
pub enum CaptionFormat {
    /// Human-readable timestamped transcript
    Text,
    /// SubRip (.srt) subtitle format
    Srt,
    /// WebVTT (.vtt) subtitle format
    Vtt,
    /// Raw YouTube timedtext json3 response
    Raw,
}

#[derive(Debug, Args)]
pub struct CaptionsArgs {
    /// YouTube video URL, 11-character video ID, or timedtext track URL
    #[arg(allow_hyphen_values = true)]
    pub target: String,

    /// Output format when --json is not set
    #[arg(short = 'f', long, value_enum, default_value_t = CaptionFormat::Text)]
    pub format: CaptionFormat,

    /// Preferred subtitle language code (e.g. en, ja, zh-Hans)
    #[arg(short = 'l', long)]
    pub lang: Option<String>,

    /// Request YouTube native machine translation into target language (e.g. zh-Hans, en)
    #[arg(long)]
    pub tlang: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, ValueEnum)]
pub enum QualityArg {
    #[value(name = "1080p")]
    Q1080p,
    #[value(name = "720p")]
    Q720p,
    #[value(name = "480p")]
    Q480p,
    #[value(name = "360p")]
    Q360p,
    #[value(name = "240p")]
    Q240p,
    #[value(name = "audio")]
    Audio,
}

impl QualityArg {
    pub fn as_str(self) -> &'static str {
        match self {
            QualityArg::Q1080p => "1080p",
            QualityArg::Q720p => "720p",
            QualityArg::Q480p => "480p",
            QualityArg::Q360p => "360p",
            QualityArg::Q240p => "240p",
            QualityArg::Audio => "audio",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, ValueEnum)]
pub enum DownloadSourceArg {
    Cli,
    Desktop,
    Extension,
}

impl DownloadSourceArg {
    pub fn as_str(self) -> &'static str {
        match self {
            DownloadSourceArg::Cli => "cli",
            DownloadSourceArg::Desktop => "desktop",
            DownloadSourceArg::Extension => "extension",
        }
    }
}

#[derive(Debug, Args)]
pub struct DownloadArgs {
    /// YouTube video URL or 11-character video ID
    #[arg(allow_hyphen_values = true)]
    pub target: String,

    /// Target video resolution or audio-only mode
    #[arg(short = 'q', long, value_enum, default_value_t = QualityArg::Q720p)]
    pub quality: QualityArg,

    /// Output file path (defaults to ~/Downloads/<id>.<ext>)
    #[arg(short = 'o', long)]
    pub output: Option<PathBuf>,

    /// Number of parallel range download workers (1-16)
    #[arg(short = 'c', long, default_value_t = 4, value_parser = clap::value_parser!(usize))]
    pub concurrency: usize,

    /// Specific caption track ID or language code to download (e.g. en, a.en)
    #[arg(long)]
    pub caption_track: Option<String>,

    /// Optional secondary caption track ID, language code, or `tlang:<lang>` (e.g. zh-Hans, tlang:zh-Hans)
    #[arg(long)]
    pub secondary_caption_track: Option<String>,

    /// Skip downloading subtitles
    #[arg(long)]
    pub no_captions: bool,

    /// Re-download and overwrite even if the video already exists locally
    #[arg(short = 'f', long)]
    pub force: bool,

    /// Override the Ear library directory for metadata sync
    #[arg(long)]
    pub library_dir: Option<PathBuf>,

    /// Skip updating Ear library metadata (internal client flag)
    #[arg(long, hide = true)]
    pub no_library_sync: bool,

    /// Pre-resolved direct video stream URL (internal client flag)
    #[arg(long, hide = true)]
    pub video_url: Option<String>,

    /// Pre-resolved direct audio stream URL (internal client flag)
    #[arg(long, hide = true)]
    pub audio_url: Option<String>,

    /// Initiating client source for lock & library metadata (internal client flag)
    #[arg(long, value_enum, default_value_t = DownloadSourceArg::Cli, hide = true)]
    pub source: DownloadSourceArg,
}

#[derive(Debug, Args)]
pub struct DiscoverArgs {
    /// Bypass local cache and fetch the latest catalog from remote
    #[arg(short = 'r', long)]
    pub refresh: bool,
}

#[derive(Debug, Args)]
pub struct ServeArgs {
    /// Bind to a specific TCP port instead of probing the default range
    #[arg(long)]
    pub port: Option<u16>,

    /// Explicit LAN IP / host to advertise for iOS pairing
    #[arg(long)]
    pub host: Option<String>,

    /// Display name for this Ear desktop host
    #[arg(long)]
    pub name: Option<String>,

    /// Override the Ear library directory to serve
    #[arg(long)]
    pub library_dir: Option<PathBuf>,

    /// Override the pairing state file path
    #[arg(long)]
    pub state_file: Option<PathBuf>,

    /// Read newline-delimited JSON control commands from stdin (internal client flag)
    #[arg(long, hide = true)]
    pub control_stdin: bool,
}

#[derive(Debug, Args)]
pub struct CastArgs {
    /// Explicit LAN IP / host to advertise to DLNA TVs
    #[arg(long)]
    pub host: Option<String>,

    /// SSDP discovery timeout in milliseconds (when not using --control-stdin)
    #[arg(long, default_value_t = 2500)]
    pub timeout_ms: u64,

    /// Read newline-delimited JSON control commands from stdin (internal client flag)
    #[arg(long, hide = true)]
    pub control_stdin: bool,
}

#[derive(Debug, Args)]
pub struct DoctorArgs {
    /// Run quick preflight check (ffmpeg only)
    #[arg(short = 'p', long)]
    pub preflight: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, ValueEnum)]
pub enum BrowserArg {
    Chrome,
    Chromium,
    Edge,
    Brave,
    Vivaldi,
    Firefox,
    All,
}

impl BrowserArg {
    pub fn as_str(self) -> &'static str {
        match self {
            BrowserArg::Chrome => "chrome",
            BrowserArg::Chromium => "chromium",
            BrowserArg::Edge => "edge",
            BrowserArg::Brave => "brave",
            BrowserArg::Vivaldi => "vivaldi",
            BrowserArg::Firefox => "firefox",
            BrowserArg::All => "all",
        }
    }
}

#[derive(Debug, Subcommand)]
pub enum ExtensionCommands {
    /// Register the Ear Native Messaging host and download the browser extension bundle
    Install {
        /// Target browser to configure (defaults to all detected browsers)
        #[arg(short = 'b', long, value_enum)]
        browser: Option<BrowserArg>,

        /// Override the Chrome extension ID allowed to connect
        #[arg(long)]
        extension_id: Option<String>,

        /// Release tag to download the extension bundle from (e.g. v0.0.73)
        #[arg(long)]
        version: Option<String>,

        /// Only register the native host manifest without downloading the extension bundle
        #[arg(long)]
        host_only: bool,

        /// Re-download and overwrite the extension bundle even if already at the target version
        #[arg(long)]
        force: bool,
    },

    /// Check and upgrade installed browser extension bundles to the latest release
    #[command(alias = "update")]
    Upgrade {
        /// Target browser bundle to upgrade (defaults to installed bundles)
        #[arg(short = 'b', long, value_enum)]
        browser: Option<BrowserArg>,

        /// Release tag to upgrade the extension bundle to (e.g. v0.0.92)
        #[arg(long)]
        version: Option<String>,

        /// Re-download and overwrite even if already at the target version
        #[arg(long)]
        force: bool,
    },

    /// Remove the Ear Native Messaging host manifests
    #[command(alias = "remove")]
    Uninstall {
        /// Target browser to remove (defaults to all detected browsers)
        #[arg(short = 'b', long, value_enum)]
        browser: Option<BrowserArg>,
    },

    /// Show current browser extension and native host installation status
    Status,
}

#[derive(Debug, Args)]
pub struct OpenArgs {
    /// File path, directory path, or HTTP(S) URL to open/reveal
    pub target: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, ValueEnum)]
pub enum ShellArg {
    Bash,
    Zsh,
    Fish,
    Powershell,
}

impl ShellArg {
    pub fn as_str(self) -> &'static str {
        match self {
            ShellArg::Bash => "bash",
            ShellArg::Zsh => "zsh",
            ShellArg::Fish => "fish",
            ShellArg::Powershell => "powershell",
        }
    }

    pub fn to_clap_shell(self) -> clap_complete::Shell {
        match self {
            ShellArg::Bash => clap_complete::Shell::Bash,
            ShellArg::Zsh => clap_complete::Shell::Zsh,
            ShellArg::Fish => clap_complete::Shell::Fish,
            ShellArg::Powershell => clap_complete::Shell::PowerShell,
        }
    }
}

#[derive(Debug, Subcommand)]
pub enum CompletionCommands {
    /// Install shell completions into the standard user completion directory
    Install {
        /// Target shell (auto-detected from $SHELL if omitted)
        #[arg(value_enum)]
        shell: Option<ShellArg>,
    },

    /// Remove installed shell completions
    Uninstall {
        /// Target shell (auto-detected from $SHELL if omitted)
        #[arg(value_enum)]
        shell: Option<ShellArg>,
    },

    /// Print the raw completion script to stdout
    Generate {
        /// Target shell
        #[arg(value_enum)]
        shell: ShellArg,
    },
}

#[derive(Debug, Args)]
pub struct UpgradeArgs {
    /// Only check whether a newer CLI version is available
    #[arg(long)]
    pub check: bool,

    /// Reinstall even if already on the latest version
    #[arg(long)]
    pub force: bool,
}

#[derive(Debug, Args)]
pub struct StorageArgs {
    /// Directory path to inspect (defaults to ~/Downloads)
    pub path: Option<String>,
}

#[derive(Debug, Args)]
pub struct ProbeArgs {
    /// Local media file paths to probe
    #[arg(required = true)]
    pub paths: Vec<String>,
}

#[cfg(test)]
mod tests {
    use super::*;
    use clap::CommandFactory;

    #[test]
    fn clap_command_tree_is_valid() {
        Cli::command().debug_assert();
    }

    #[test]
    fn parses_global_json_before_or_after_subcommand() {
        let a = Cli::try_parse_from(["ear", "--json", "parse", "dQw4w9WgXcQ"]).unwrap();
        assert!(a.json);
        assert!(matches!(a.command, Some(Commands::Parse(p)) if p.target == "dQw4w9WgXcQ"));

        let b = Cli::try_parse_from(["ear", "parse", "dQw4w9WgXcQ", "--json"]).unwrap();
        assert!(b.json);
        assert!(matches!(b.command, Some(Commands::Parse(p)) if p.target == "dQw4w9WgXcQ"));
    }

    #[test]
    fn parses_version_flag_with_and_without_json() {
        let plain = Cli::try_parse_from(["ear", "--version"]).unwrap();
        assert!(plain.version);
        assert!(!plain.json);
        assert!(plain.command.is_none());

        let as_json = Cli::try_parse_from(["ear", "--version", "--json"]).unwrap();
        assert!(as_json.version);
        assert!(as_json.json);
        assert!(as_json.command.is_none());
    }

    #[test]
    fn parses_upgrade_and_self_update_alias() {
        let up = Cli::try_parse_from(["ear", "upgrade", "--check"]).unwrap();
        assert!(matches!(
            up.command,
            Some(Commands::Upgrade(UpgradeArgs { check: true, force: false }))
        ));

        let alias = Cli::try_parse_from(["ear", "self-update", "--force"]).unwrap();
        assert!(matches!(
            alias.command,
            Some(Commands::Upgrade(UpgradeArgs { check: false, force: true }))
        ));
    }

    #[test]
    fn accepts_hyphen_prefixed_youtube_id() {
        let parsed = Cli::try_parse_from(["ear", "download", "-AbCdEfGhIj", "-q", "1080p"]).unwrap();
        match parsed.command {
            Some(Commands::Download(d)) => {
                assert_eq!(d.target, "-AbCdEfGhIj");
                assert_eq!(d.quality, QualityArg::Q1080p);
            }
            other => panic!("unexpected command: {other:?}"),
        }
    }

    #[test]
    fn parses_completion_subcommands() {
        let cli = Cli::try_parse_from(["ear", "completion", "install", "zsh"]).unwrap();
        assert!(matches!(
            cli.command,
            Some(Commands::Completion {
                command: CompletionCommands::Install {
                    shell: Some(ShellArg::Zsh)
                }
            })
        ));
    }

    #[test]
    fn parses_install_cli_subcommand() {
        let cli = Cli::try_parse_from(["ear", "install-cli"]).unwrap();
        assert!(matches!(cli.command, Some(Commands::InstallCli)));
    }

    #[test]
    fn parses_native_host_with_browser_args() {
        let plain = Cli::try_parse_from(["ear", "native-host"]).unwrap();
        assert!(matches!(plain.command, Some(Commands::NativeHost { .. })));

        let chrome = Cli::try_parse_from([
            "ear",
            "native-host",
            "chrome-extension://lffjnhinhgajghpabghgnjckiepbmgkn/",
        ])
        .unwrap();
        assert!(matches!(chrome.command, Some(Commands::NativeHost { .. })));

        let chrome_win = Cli::try_parse_from([
            "ear",
            "native-host",
            "chrome-extension://lffjnhinhgajghpabghgnjckiepbmgkn/",
            "--parent-window=12345",
        ])
        .unwrap();
        assert!(matches!(chrome_win.command, Some(Commands::NativeHost { .. })));

        let firefox = Cli::try_parse_from([
            "ear",
            "native-host",
            "/Users/yule/Library/Application Support/Mozilla/NativeMessagingHosts/dev.yuler.ear.json",
            "ear@yuler.dev",
        ])
        .unwrap();
        assert!(matches!(firefox.command, Some(Commands::NativeHost { .. })));
    }
}
