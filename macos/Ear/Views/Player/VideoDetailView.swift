import AppKit
import SwiftUI

/// Immersive full-window intensive listening player (`desktop/views/VideoDetailView.tsx`).
/// Hides the global TopBar, adapts Stacked/Side layout to media & window aspect,
/// and supports full Desktop keyboard shortcuts (`J`/`L`, `↑`/`↓`, `C`, `⇧B`, `[`/`]`, `0`, `M`, `B`, `R`).
struct VideoDetailView: View {
    @Environment(\.colorScheme) private var colorScheme

    let entry: LibraryEntry
    let posterURL: URL?
    let mediaURL: URL?
    let paths: DataPaths
    let settings: AppSettings
    let heroNamespace: Namespace.ID
    var initialPositionSec: Double? = nil
    var mirrorService: MirrorService? = nil
    @Binding var pendingRemoteCommand: RemoteControlCommand?
    let onBack: () -> Void

    @State private var controller = PlayerController()
    @State private var layoutOverride: PlayerLayoutMode? = nil
    @State private var resolvedLayout: PlayerLayoutMode = .stacked
    @State private var blockerRect: SubtitleBlockerRect = .defaultRect
    @State private var seekBurstDirection: Int? = nil
    @FocusState private var isPlayerFocused: Bool

    private var mediaAspect: CGFloat? {
        if let size = controller.player.currentItem?.presentationSize,
           size.width > 0, size.height > 0 {
            return size.width / size.height
        }
        return nil
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(spacing: 0) {
            if let syncedBanner = controller.syncedFromDeviceBanner {
                SyncedProgressBannerView(
                    message: syncedBanner,
                    onDismiss: { controller.dismissSyncedFromDeviceBanner() }
                )
            }

            GeometryReader { geo in
            let autoLayout = PlayerLayoutLogic.resolvedLayout(
                override: nil,
                previous: resolvedLayout,
                mediaAspect: mediaAspect,
                windowSize: geo.size
            )
            let effectiveLayout = layoutOverride ?? autoLayout
            let isCompact = PlayerLayoutLogic.isCompact(windowSize: geo.size)
            let sideWidth = PlayerLayoutLogic.sidePaneWidth(for: geo.size.width)

            Group {
                if !controller.showSubtitlesPanel {
                    videoStage(layoutMode: effectiveLayout, autoLayout: autoLayout)
                } else if effectiveLayout == .stacked {
                    VSplitView {
                        videoStage(layoutMode: .stacked, autoLayout: autoLayout)
                            .frame(
                                minHeight: 240,
                                idealHeight: geo.size.height * 0.52,
                                maxHeight: .infinity
                            )
                        SubtitleStudioView(
                            controller: controller,
                            settings: settings,
                            layoutMode: .stacked,
                            isCompact: isCompact
                        )
                        .frame(
                            minHeight: 200,
                            idealHeight: geo.size.height * 0.48,
                            maxHeight: .infinity
                        )
                    }
                } else {
                    HSplitView {
                        videoStage(layoutMode: .side, autoLayout: autoLayout)
                            .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                        SubtitleStudioView(
                            controller: controller,
                            settings: settings,
                            layoutMode: .side,
                            isCompact: isCompact
                        )
                        .frame(minWidth: 320, idealWidth: sideWidth, maxWidth: 560, maxHeight: .infinity)
                    }
                }
            }
            .onAppear {
                resolvedLayout = autoLayout
            }
            .onChange(of: autoLayout) { _, next in
                resolvedLayout = next
            }
        }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.ground)
        .focusable()
        .focusEffectDisabled()
        .focused($isPlayerFocused)
        .onKeyPress { press in
            handleKeyPress(press)
        }
        .onAppear {
            blockerRect = settings.blockerRect(for: entry.videoId)
            configureSyncCallbacks()
            controller.load(
                entry: entry,
                mediaURL: mediaURL,
                posterURL: posterURL,
                paths: paths,
                settings: settings,
                startAtSec: initialPositionSec
            )
            consumePendingRemoteCommand()
            isPlayerFocused = true
        }
        .onChange(of: pendingRemoteCommand) { _, _ in
            consumePendingRemoteCommand()
        }
        .onChange(of: entry.videoId) { _, _ in
            layoutOverride = nil
            blockerRect = settings.blockerRect(for: entry.videoId)
            configureSyncCallbacks()
            controller.load(
                entry: entry,
                mediaURL: mediaURL,
                posterURL: posterURL,
                paths: paths,
                settings: settings,
                startAtSec: initialPositionSec
            )
        }
        .onDisappear {
            controller.teardown()
        }
    }

    private func configureSyncCallbacks() {
        controller.localDeviceIdentity = { [mirrorService] in
            if let snap = mirrorService?.snapshot {
                return (
                    id: snap.serverId,
                    name: snap.serverName,
                    role: snap.role ?? .hub
                )
            }
            return (
                id: "macos-local",
                name: Host.current().localizedName ?? "Mac",
                role: .hub
            )
        }
        controller.onReportNowPlaying = { [mirrorService] presence in
            mirrorService?.reportNowPlaying(presence)
        }
        controller.onPublishRemoteState = { [mirrorService] state in
            mirrorService?.publishRemoteState(state)
        }
    }

    private func consumePendingRemoteCommand() {
        guard let cmd = pendingRemoteCommand else { return }
        pendingRemoteCommand = nil
        controller.applyRemoteCommand(cmd)
    }

    private func videoStage(layoutMode: PlayerLayoutMode, autoLayout: PlayerLayoutMode) -> some View {
        VideoStageView(
            entry: entry,
            mediaURL: mediaURL,
            controller: controller,
            layoutMode: layoutMode,
            onToggleLayout: {
                withAnimation(.easeInOut(duration: 0.18)) {
                    let next: PlayerLayoutMode = (layoutMode == .stacked) ? .side : .stacked
                    layoutOverride = (next == autoLayout) ? nil : next
                }
            },
            blockerRect: $blockerRect,
            blockerIntensity: Binding(
                get: { settings.subtitleBlockerIntensity },
                set: { settings.subtitleBlockerIntensity = $0 }
            ),
            seekBurstDirection: $seekBurstDirection,
            heroNamespace: heroNamespace,
            onBack: onBack,
            onCommitBlockerRect: { rect in
                settings.setBlockerRect(rect, for: entry.videoId)
            },
            onResetBlockerRect: {
                settings.resetBlockerRect(for: entry.videoId)
                blockerRect = settings.blockerRect(for: entry.videoId)
            }
        )
    }

    private func triggerSeekBurst(_ dir: Int) {
        withAnimation(.easeOut(duration: 0.14)) {
            seekBurstDirection = dir
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 650_000_000)
            withAnimation(.easeOut(duration: 0.2)) {
                if seekBurstDirection == dir {
                    seekBurstDirection = nil
                }
            }
        }
    }

    private func handleKeyPress(_ press: KeyPress) -> KeyPress.Result {
        if press.modifiers.contains(.command) || press.modifiers.contains(.control) {
            return .ignored
        }

        switch press.key {
        case .space:
            controller.handleSpace()
            return .handled
        case .leftArrow:
            if press.modifiers.contains(.shift) {
                controller.seek(by: -10)
                triggerSeekBurst(-1)
            } else {
                controller.prevSentence()
            }
            return .handled
        case .rightArrow:
            if press.modifiers.contains(.shift) {
                controller.seek(by: 10)
                triggerSeekBurst(1)
            } else {
                controller.nextSentence()
            }
            return .handled
        case .upArrow:
            controller.setVolume(min(1.0, controller.volume + 0.1))
            return .handled
        case .downArrow:
            controller.setVolume(max(0.0, controller.volume - 0.1))
            return .handled
        case .escape:
            onBack()
            return .handled
        default:
            break
        }

        let ch = press.characters.lowercased()
        switch ch {
        case "[":
            controller.stepRate(by: -1)
            return .handled
        case "]":
            controller.stepRate(by: 1)
            return .handled
        case "j":
            controller.seek(by: -10)
            triggerSeekBurst(-1)
            return .handled
        case "l":
            if press.modifiers.contains(.shift) {
                controller.toggleLoopSentence()
            } else {
                controller.seek(by: 10)
                triggerSeekBurst(1)
            }
            return .handled
        case "r":
            controller.repeatCurrentSentence()
            return .handled
        case "m":
            controller.toggleMaskAll()
            return .handled
        case "b":
            if press.modifiers.contains(.shift) {
                controller.toggleBlocker()
            } else {
                controller.toggleBilingual()
            }
            return .handled
        case "c", "s":
            controller.toggleSubtitlesPanel()
            return .handled
        case "0":
            controller.resetRate()
            return .handled
        default:
            return .ignored
        }
    }
}
