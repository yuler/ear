import SwiftUI

/// Non-blocking top banner shown when `ffmpeg` is missing (`desktop/ui/FfmpegNotice.tsx`).
struct FfmpegBannerView: View {
    @Environment(\.colorScheme) private var colorScheme
    let onOpenSystemSettings: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        HStack(spacing: 10) {
            EarIcon(.film, size: 14)
                .foregroundStyle(theme.amber)

            Text(L("banner.ffmpeg.missing"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(theme.foreground)
                .lineLimit(1)

            Spacer()

            Button(L("banner.ffmpeg.action"), action: onOpenSystemSettings)
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(theme.amber)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    Capsule(style: .continuous)
                        .fill(theme.amberSoft)
                        .overlay(Capsule(style: .continuous).strokeBorder(theme.amber.opacity(0.4), lineWidth: 1))
                )

            Button(action: onDismiss) {
                EarIcon(.x, size: 12)
                    .foregroundStyle(theme.muted)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(L("action.close"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(theme.amberSoft.opacity(0.7))
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.amber.opacity(0.3)).frame(height: 1)
        }
    }
}

/// One-time top banner prompting to install/relink the `ear` CLI (`desktop/ui/CliPrompt.tsx`).
struct CliPromptBannerView: View {
    @Environment(\.colorScheme) private var colorScheme
    let isInstalling: Bool
    let onInstall: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        HStack(spacing: 10) {
            EarIcon(.terminal, size: 14)
                .foregroundStyle(theme.brand)

            Text(L("banner.cli.prompt"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(theme.foreground)
                .lineLimit(1)

            Spacer()

            Button(action: onInstall) {
                HStack(spacing: 5) {
                    if isInstalling {
                        ProgressView().controlSize(.mini)
                    }
                    Text(isInstalling ? L("settings.cli.installing") : L("settings.cli.install"))
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule(style: .continuous).fill(theme.brand))
            }
            .buttonStyle(.plain)
            .disabled(isInstalling)

            Button(action: onDismiss) {
                EarIcon(.x, size: 12)
                    .foregroundStyle(theme.muted)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(L("action.close"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(theme.brandSoft.opacity(0.85))
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.brand.opacity(0.28)).frame(height: 1)
        }
    }
}

/// Combined FFmpeg + CLI diagnostic + Handoff banner stack for `MainWindowView.swift`.
struct ShellDiagnosticBanners: View {
    let diagnosticsService: CLIDiagnosticsService
    let mirrorService: MirrorService
    let libraryStore: LibraryStore
    let settings: AppSettings
    @Binding var ffmpegBannerDismissed: Bool
    let onOpenSystemSettings: () -> Void
    let onContinueHandoff: (LibraryEntry, Double) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if !ffmpegBannerDismissed,
               !diagnosticsService.isChecking,
               !diagnosticsService.report.ffmpeg.ok {
                FfmpegBannerView(
                    onOpenSystemSettings: onOpenSystemSettings,
                    onDismiss: { ffmpegBannerDismissed = true }
                )
            }

            if !settings.cliPromptDismissed,
               !diagnosticsService.isChecking,
               diagnosticsService.report.cliFound,
               !diagnosticsService.report.isInstalledInLocalBin {
                CliPromptBannerView(
                    isInstalling: diagnosticsService.isInstallingCLI,
                    onInstall: {
                        Task {
                            await diagnosticsService.installCLI()
                            if diagnosticsService.report.isInstalledInLocalBin {
                                settings.cliPromptDismissed = true
                            }
                        }
                    },
                    onDismiss: { settings.cliPromptDismissed = true }
                )
            }

            HandoffBannerView(
                sessions: mirrorService.snapshot?.remoteActiveSessions ?? [],
                hasLocalEntry: { libraryStore.containsReady(videoId: $0) },
                onContinue: { session in
                    if let local = libraryStore.entry(for: session.videoId), local.state == .ready {
                        onContinueHandoff(local, session.positionSec)
                    } else {
                        ToastCenter.shared.show(L("handoff.not_in_library"))
                    }
                }
            )
        }
    }
}

/// Centered 680x500 split Settings modal backdrop + Esc dismiss handler for `MainWindowView.swift`.
struct SettingsModalBackdrop: View {
    let settings: AppSettings
    let paths: DataPaths
    let mirrorService: MirrorService
    let diagnosticsService: CLIDiagnosticsService
    let updaterController: UpdaterController
    @Binding var selectedTab: SettingsTab
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.56)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)

            SettingsView(
                settings: settings,
                paths: paths,
                mirrorService: mirrorService,
                diagnosticsService: diagnosticsService,
                updaterController: updaterController,
                selectedTab: $selectedTab,
                onClose: onClose
            )

            Button("", action: onClose)
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .transition(.opacity)
    }
}

/// Top-level page route for `MainWindowView`.
public enum AppPage: Hashable, Sendable {
    case library
    case discover
}

/// Pure keyboard shortcut dispatcher for `MainWindowView`.
enum MainWindowKeyAction {
    case closeSettings
    case dismissPreview
    case exitSelectionMode
    case openShortcuts
    case toggleSelectionMode
    case ignored
}

func resolveMainWindowKeyAction(
    _ press: KeyPress,
    showSettingsModal: Bool,
    hasPreview: Bool,
    selectionMode: Bool,
    isOmnibarFocused: Bool,
    hasOpenedEntry: Bool,
    currentPage: AppPage
) -> MainWindowKeyAction {
    if press.key == .escape {
        if showSettingsModal { return .closeSettings }
        if hasPreview { return .dismissPreview }
        if selectionMode { return .exitSelectionMode }
        return .ignored
    }
    if press.characters == "?",
       !isOmnibarFocused,
       !hasOpenedEntry,
       !showSettingsModal,
       press.modifiers.subtracting(.shift).isEmpty {
        return .openShortcuts
    }
    guard !isOmnibarFocused, !hasOpenedEntry, !showSettingsModal else {
        return .ignored
    }
    if press.modifiers.isEmpty,
       press.characters.lowercased() == "x",
       currentPage == .library {
        return .toggleSelectionMode
    }
    return .ignored
}

/// Anchored clipboard/link preview overlay below the Omnibar for `MainWindowView.swift`.
struct ClipboardPreviewOverlay: View {
    let source: PreviewSource
    let rawURL: String
    let videoId: String
    let parsed: ParsedVideoPayload?
    let isParsing: Bool
    let parseStatus: String
    let parseError: String?
    let existingEntry: LibraryEntry?
    let isDownloading: Bool
    @Binding var selectedQuality: String
    @Binding var selectedCaptionTrack: String
    @Binding var selectedSecondaryLang: String
    let onRetryParse: () -> Void
    let onDownload: (Bool) -> Void
    let onOpenExisting: (LibraryEntry) -> Void
    let onDismiss: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.001)
                .contentShape(Rectangle())
                .onTapGesture(perform: onDismiss)

            ClipboardCardPopover(
                source: source,
                rawURL: rawURL,
                videoId: videoId,
                parsed: parsed,
                isParsing: isParsing,
                parseStatus: parseStatus,
                parseError: parseError,
                existingEntry: existingEntry,
                isDownloading: isDownloading,
                selectedQuality: $selectedQuality,
                selectedCaptionTrack: $selectedCaptionTrack,
                selectedSecondaryLang: $selectedSecondaryLang,
                onRetryParse: onRetryParse,
                onDownload: onDownload,
                onOpenExisting: onOpenExisting,
                onDismiss: onDismiss
            )
            .padding(.top, 6)
            .padding(.leading, TopBarView.omnibarLeadingOffset)
            .padding(.trailing, TopBarView.omnibarTrailingOffset)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }
}

/// Non-interactive top-left diagonal amber "DEV" corner ribbon (`desktop/ui/DevRibbon.tsx`).
struct DevRibbonView: View {
    var body: some View {
        #if DEBUG
        ZStack(alignment: .topLeading) {
            Text("DEV")
                .font(.system(size: 9, weight: .heavy, design: .monospaced))
                .tracking(1.2)
                .foregroundStyle(Color.black.opacity(0.85))
                .frame(width: 74, height: 16)
                .background(Color(red: 0xF5 / 255, green: 0x9E / 255, blue: 0x0B / 255))
                .rotationEffect(.degrees(-45))
                .offset(x: -22, y: 8)
        }
        .frame(width: 56, height: 56, alignment: .topLeading)
        .clipped()
        .allowsHitTesting(false)
        #else
        EmptyView()
        #endif
    }
}
