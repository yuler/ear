import AppKit
import SwiftUI

/// General & Downloads pane (`09-desktop` 04a) for `SettingsView.swift`.
struct GeneralSettingsPane: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var settings: AppSettings
    let paths: DataPaths

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        let downloadFolderURL = settings.effectiveDownloadFolder(paths: paths)
        let downloadDisplay = (downloadFolderURL.path as NSString).abbreviatingWithTildeInPath
        let dataDisplay = (paths.dataDir.path as NSString).abbreviatingWithTildeInPath

        ScrollView {
            VStack(spacing: 0) {
                SettingsRow(
                    title: String(localized: "settings.general.download_folder"),
                    subtitle: downloadDisplay
                ) {
                    HStack(spacing: 6) {
                        SettingsSecondaryButton(String(localized: "settings.general.choose_folder"), icon: "folder") {
                            chooseDownloadFolder()
                        }
                        if !settings.downloadFolder.isEmpty {
                            SettingsSecondaryButton(String(localized: "settings.general.reset"), icon: nil) {
                                settings.downloadFolder = ""
                            }
                        }
                    }
                }

                SettingsRow(
                    title: String(localized: "settings.general.library_data_dir"),
                    subtitle: dataDisplay
                ) {
                    SettingsSecondaryButton(String(localized: "action.open"), icon: "folder") {
                        NSWorkspace.shared.open(paths.dataDir)
                    }
                }

                SettingsRow(
                    title: String(localized: "settings.general.appearance"),
                    subtitle: nil
                ) {
                    SettingsSegmentedPills(
                        options: [
                            (AppAppearance.system, String(localized: "settings.appearance.system")),
                            (AppAppearance.light, String(localized: "settings.appearance.light")),
                            (AppAppearance.dark, String(localized: "settings.appearance.dark")),
                        ],
                        selection: $settings.appearance
                    )
                }

                SettingsRow(
                    title: String(localized: "settings.general.language"),
                    subtitle: String(localized: "settings.language.restart")
                ) {
                    SettingsSegmentedPills(
                        options: [
                            (AppLanguage.system, String(localized: "settings.language.system")),
                            (AppLanguage.zhHans, "简体中文"),
                            (AppLanguage.en, "English"),
                        ],
                        selection: $settings.language
                    )
                }

                SettingsRow(
                    title: String(localized: "settings.general.quality"),
                    subtitle: nil
                ) {
                    SettingsSegmentedPills(
                        options: [
                            (VideoQualityPreset.q360p, "360p"),
                            (VideoQualityPreset.q720p, "720p"),
                            (VideoQualityPreset.q1080p, "1080p"),
                            (VideoQualityPreset.audio, "Audio"),
                        ],
                        selection: $settings.defaultQuality
                    )
                }

                SettingsRow(
                    title: String(localized: "settings.subtitles.secondary_lang"),
                    subtitle: nil
                ) {
                    Picker("", selection: $settings.defaultSecondarySubtitleLang) {
                        Text(String(localized: "settings.subtitles.none")).tag("")
                        Text("简体中文").tag("zh-Hans")
                        Text("繁體中文").tag("zh-Hant")
                        Text("English").tag("en")
                        Text("日本語").tag("ja")
                        Text("한국어").tag("ko")
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }

                SettingsRow(
                    title: String(localized: "settings.subtitles.bilingual_default"),
                    subtitle: nil
                ) {
                    Toggle("", isOn: $settings.showBilingualSubtitles)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .controlSize(.small)
                }

                SettingsRow(
                    title: String(localized: "settings.general.clipboard"),
                    subtitle: String(localized: "settings.general.clipboard_subtitle"),
                    isLast: true
                ) {
                    Toggle("", isOn: $settings.clipboardAutoDetect)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
            .background(theme.ground)
        }
    }

    private func chooseDownloadFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = settings.effectiveDownloadFolder(paths: paths)
        if panel.runModal() == .OK, let url = panel.url {
            settings.downloadFolder = url.path
        }
    }
}

/// System & Diagnostics pane (`09-desktop` 04c) for `SettingsView.swift`.
struct SystemSettingsPane: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var settings: AppSettings
    let diagnosticsService: CLIDiagnosticsService
    @Bindable var updaterController: UpdaterController
    let appVersionLabel: String

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        let report = diagnosticsService.report

        ScrollView {
            VStack(spacing: 0) {
                SettingsRow(
                    title: "FFmpeg",
                    subtitle: report.ffmpeg.ok
                        ? "\(String(localized: "settings.diagnostics.available")) · \(report.ffmpeg.path ?? "")"
                        : (report.ffmpeg.installCommand ?? String(localized: "settings.diagnostics.missing")),
                    subtitleColor: report.ffmpeg.ok ? theme.ready : theme.amber
                ) {
                    SettingsSecondaryButton(String(localized: "action.refresh"), icon: "arrow.clockwise") {
                        Task { await diagnosticsService.refresh() }
                    }
                    .disabled(diagnosticsService.isChecking)
                }

                SettingsRow(
                    title: String(localized: "settings.diagnostics.cli_section"),
                    subtitle: report.cliFound
                        ? "\(String(localized: "settings.diagnostics.available")) · \(report.cliVersion ?? report.cliPath ?? "")"
                        : String(localized: "settings.diagnostics.missing"),
                    subtitleColor: report.cliFound ? theme.muted : theme.danger
                ) {
                    HStack(spacing: 6) {
                        if diagnosticsService.isInstallingCLI {
                            ProgressView().controlSize(.small)
                        }
                        SettingsSecondaryButton(
                            report.isInstalledInLocalBin
                                ? String(localized: "settings.diagnostics.reinstall_cli")
                                : String(localized: "settings.diagnostics.install_cli"),
                            icon: "terminal"
                        ) {
                            Task { await diagnosticsService.installCLI() }
                        }
                        .disabled(!report.cliFound || diagnosticsService.isInstallingCLI)
                    }
                }

                if let msg = diagnosticsService.installMessage, !msg.isEmpty {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                }

                SettingsRow(
                    title: String(localized: "settings.updates.section"),
                    subtitle: updaterController.isAvailable
                        ? "v\(appVersionLabel)"
                        : "v\(appVersionLabel) · \(String(localized: "settings.updates.unavailable"))"
                ) {
                    Button {
                        updaterController.checkForUpdates()
                    } label: {
                        Text(String(localized: "action.check_for_updates"))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .foregroundStyle(.white)
                            .background(
                                updaterController.canCheckForUpdates ? theme.brand : theme.dim,
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!updaterController.canCheckForUpdates)
                }

                SettingsRow(
                    title: String(localized: "settings.updates.auto_check"),
                    subtitle: nil
                ) {
                    Toggle("", isOn: $updaterController.automaticallyChecksForUpdates)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .controlSize(.small)
                        .disabled(!updaterController.isAvailable)
                }

                SettingsRow(
                    title: String(localized: "settings.subtitles.blocker_default"),
                    subtitle: nil,
                    isLast: true
                ) {
                    HStack(spacing: 8) {
                        SettingsSecondaryButton(String(localized: "player.blocker.reset"), icon: nil) {
                            settings.subtitleBlockerDefaultRect = .defaultRect
                        }
                        Toggle("", isOn: $settings.subtitleBlockerEnabled)
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .controlSize(.small)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
        }
        .task {
            await diagnosticsService.refresh()
        }
    }
}

// MARK: - Shared Settings Form Building Blocks

struct SettingsRow<Control: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let subtitle: String?
    var subtitleColor: Color? = nil
    var isLast: Bool = false
    @ViewBuilder let control: () -> Control

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.foreground)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(subtitleColor ?? theme.muted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 8)
            control()
        }
        .frame(minHeight: 48)
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) {
            if !isLast {
                Rectangle().fill(theme.line).frame(height: 1)
            }
        }
    }
}

struct SettingsSegmentedPills<T: Hashable>: View {
    @Environment(\.colorScheme) private var colorScheme
    let options: [(T, String)]
    @Binding var selection: T

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                let isOn = selection == opt.0
                Button {
                    selection = opt.0
                } label: {
                    Text(opt.1)
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .foregroundStyle(isOn ? theme.foreground : theme.muted)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isOn ? theme.card : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(isOn ? theme.line : Color.clear, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(theme.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
    }
}

struct SettingsSecondaryButton: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let icon: String?
    let action: () -> Void

    init(_ title: String, icon: String?, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        Button(action: action) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11))
                }
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .foregroundStyle(theme.foreground)
            .background(theme.well, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
