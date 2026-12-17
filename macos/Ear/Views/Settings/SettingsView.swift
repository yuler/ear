import AppKit
import SwiftUI

/// Native macOS Settings scene (`Cmd+,`) with General, Subtitles, iOS Mirror, and Diagnostics tabs.
struct SettingsView: View {
    @Bindable var settings: AppSettings
    let paths: DataPaths
    let mirrorService: MirrorService
    let diagnosticsService: CLIDiagnosticsService
    @Bindable var updaterController: UpdaterController

    var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label(String(localized: "settings.tab.general"), systemImage: "gearshape")
                }

            subtitlesTab
                .tabItem {
                    Label(String(localized: "settings.tab.subtitles"), systemImage: "captions.bubble")
                }

            MirrorSettingsTab(settings: settings, mirrorService: mirrorService)
                .tabItem {
                    Label(String(localized: "settings.tab.mirror"), systemImage: "iphone.radiowaves.left.and.right")
                }

            diagnosticsTab
                .tabItem {
                    Label(String(localized: "settings.tab.diagnostics"), systemImage: "stethoscope")
                }
        }
        .frame(width: 560, height: 480)
    }

    private var generalTab: some View {
        Form {
            Picker(String(localized: "settings.general.appearance"), selection: $settings.appearance) {
                Text(String(localized: "settings.appearance.system")).tag(AppAppearance.system)
                Text(String(localized: "settings.appearance.dark")).tag(AppAppearance.dark)
                Text(String(localized: "settings.appearance.light")).tag(AppAppearance.light)
            }

            Picker(String(localized: "settings.general.language"), selection: $settings.language) {
                Text(String(localized: "settings.language.system")).tag(AppLanguage.system)
                Text("简体中文").tag(AppLanguage.zhHans)
                Text("English").tag(AppLanguage.en)
            }
            Text(String(localized: "settings.language.restart"))
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle(String(localized: "settings.general.clipboard"), isOn: $settings.clipboardAutoDetect)

            Picker(String(localized: "settings.general.quality"), selection: $settings.defaultQuality) {
                ForEach(VideoQualityPreset.allCases) { preset in
                    Text(preset.label).tag(preset)
                }
            }

            LabeledContent(String(localized: "settings.general.download_folder")) {
                HStack(spacing: 8) {
                    Text(settings.effectiveDownloadFolder(paths: paths).path)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Button(String(localized: "settings.general.choose_folder")) {
                        chooseDownloadFolder()
                    }
                    .controlSize(.small)

                    if !settings.downloadFolder.isEmpty {
                        Button(String(localized: "settings.general.reset")) {
                            settings.downloadFolder = ""
                        }
                        .controlSize(.small)
                    }
                }
            }

            Section(String(localized: "settings.updates.section")) {
                Toggle(
                    String(localized: "settings.updates.auto_check"),
                    isOn: $updaterController.automaticallyChecksForUpdates
                )
                .disabled(!updaterController.isAvailable)

                LabeledContent(String(localized: "settings.updates.current_version")) {
                    HStack(spacing: 10) {
                        Text(appVersionLabel)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)

                        Button(String(localized: "action.check_for_updates")) {
                            updaterController.checkForUpdates()
                        }
                        .controlSize(.small)
                        .disabled(!updaterController.canCheckForUpdates)
                    }
                }

                if !updaterController.isAvailable {
                    Text(String(localized: "settings.updates.unavailable"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }

    private var appVersionLabel: String {
        let shortVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
        let buildNumber = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(shortVersion) (\(buildNumber))"
    }

    private var subtitlesTab: some View {
        Form {
            Picker(
                String(localized: "settings.subtitles.secondary_lang"),
                selection: $settings.defaultSecondarySubtitleLang
            ) {
                Text(String(localized: "settings.subtitles.none")).tag("")
                Text("简体中文 (zh-Hans)").tag("zh-Hans")
                Text("繁體中文 (zh-Hant)").tag("zh-Hant")
                Text("English (en)").tag("en")
                Text("日本語 (ja)").tag("ja")
                Text("한국어 (ko)").tag("ko")
            }

            Toggle(String(localized: "settings.subtitles.bilingual_default"), isOn: $settings.showBilingualSubtitles)

            Picker(String(localized: "studio.sentence_length"), selection: $settings.sentenceLengthPreset) {
                Text(String(localized: "studio.length.short")).tag(SentenceLengthPreset.short)
                Text(String(localized: "studio.length.medium")).tag(SentenceLengthPreset.medium)
                Text(String(localized: "studio.length.long")).tag(SentenceLengthPreset.long)
            }

            Toggle(String(localized: "settings.subtitles.blocker_default"), isOn: $settings.subtitleBlockerEnabled)

            LabeledContent(String(localized: "settings.subtitles.blocker_position")) {
                Button(String(localized: "player.blocker.reset")) {
                    settings.subtitleBlockerDefaultRect = .defaultRect
                }
                .controlSize(.small)
            }
        }
        .formStyle(.grouped)
        .padding(8)
    }

    private var diagnosticsTab: some View {
        let report = diagnosticsService.report

        return Form {
            Section(String(localized: "settings.diagnostics.cli_section")) {
                LabeledContent(String(localized: "settings.diagnostics.status")) {
                    Label(
                        report.cliFound
                            ? String(localized: "settings.diagnostics.available")
                            : String(localized: "settings.diagnostics.missing"),
                        systemImage: report.cliFound ? "checkmark.circle.fill" : "xmark.circle.fill"
                    )
                    .foregroundStyle(report.cliFound ? .green : .red)
                }

                if let path = report.cliPath {
                    LabeledContent(String(localized: "settings.diagnostics.path")) {
                        Text(path)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }

                if let version = report.cliVersion {
                    LabeledContent(String(localized: "settings.diagnostics.version")) {
                        Text(version)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }

                HStack {
                    Button {
                        Task { await diagnosticsService.installCLI() }
                    } label: {
                        Label(
                            report.isInstalledInLocalBin
                                ? String(localized: "settings.diagnostics.reinstall_cli")
                                : String(localized: "settings.diagnostics.install_cli"),
                            systemImage: "terminal"
                        )
                    }
                    .disabled(!report.cliFound || diagnosticsService.isInstallingCLI)

                    if diagnosticsService.isInstallingCLI {
                        ProgressView().controlSize(.small)
                    }
                }

                if let msg = diagnosticsService.installMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("ffmpeg") {
                LabeledContent(String(localized: "settings.diagnostics.status")) {
                    Label(
                        report.ffmpeg.ok
                            ? String(localized: "settings.diagnostics.available")
                            : String(localized: "settings.diagnostics.missing"),
                        systemImage: report.ffmpeg.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(report.ffmpeg.ok ? .green : .orange)
                }

                if let path = report.ffmpeg.path {
                    LabeledContent(String(localized: "settings.diagnostics.path")) {
                        Text(path)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }

                if !report.ffmpeg.ok, let cmd = report.ffmpeg.installCommand {
                    LabeledContent(String(localized: "settings.diagnostics.install_hint")) {
                        Text(cmd)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                }
            }

            HStack {
                Spacer()
                Button {
                    Task { await diagnosticsService.refresh() }
                } label: {
                    Label(String(localized: "action.refresh"), systemImage: "arrow.clockwise")
                }
                .disabled(diagnosticsService.isChecking)
            }
        }
        .formStyle(.grouped)
        .padding(8)
        .task {
            await diagnosticsService.refresh()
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
