// Floating bottom Liquid Glass controls live in `VideoStageControlsView.swift`;
// center transport, seek burst HUD, casting & audio stages live in `VideoStageOverlays.swift`.
import AVFoundation
import AVKit
import AppKit
import SwiftUI

public enum PlayerLayoutMode: String, Sendable {
    case stacked
    case side
}

/// Lightweight `AVPlayerLayer` host for crisp native macOS video rendering without stealing overlays.
struct AVPlayerLayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> PlayerLayerNSView {
        let view = PlayerLayerNSView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateNSView(_ nsView: PlayerLayerNSView, context: Context) {
        if nsView.playerLayer.player !== player {
            nsView.playerLayer.player = player
        }
    }

    final class PlayerLayerNSView: NSView {
        let playerLayer = AVPlayerLayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.backgroundColor = NSColor.black.cgColor
            playerLayer.backgroundColor = NSColor.black.cgColor
            layer?.addSublayer(playerLayer)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.frame = bounds
            CATransaction.commit()
        }
    }
}

/// Video stage with floating Liquid Glass header, center 3-button transport,
/// double-click ±10s SeekBurstHud, 2.4s idle auto-hide + 3px bottom progress hairline,
/// and real-time CoreImage mosaic SubtitleBlocker (`desktop/views/VideoDetailView.tsx`).
struct VideoStageView: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: LibraryEntry
    let mediaURL: URL?
    let controller: PlayerController
    let layoutMode: PlayerLayoutMode
    let onToggleLayout: () -> Void
    @Binding var blockerRect: SubtitleBlockerRect
    @Binding var blockerIntensity: Double
    @Binding var seekBurstDirection: Int?
    let heroNamespace: Namespace.ID
    let onBack: () -> Void
    let onCommitBlockerRect: (SubtitleBlockerRect) -> Void
    let onResetBlockerRect: () -> Void

    @State private var isScrubbing = false
    @State private var scrubTimeSec: Double = 0
    @State private var isStageHovered = false
    @State private var isChromeAwake = true
    @State private var idleHideTask: Task<Void, Never>?
    @State private var castPopoverPresented = false

    private var showChrome: Bool {
        !controller.isPlaying || isChromeAwake || isScrubbing || castPopoverPresented || controller.isCastingActive
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        GeometryReader { stageGeo in
            ZStack {
                Color.black

                if controller.mediaMissing {
                    VStack(spacing: 10) {
                        EarIcon(.film, size: 32)
                            .foregroundStyle(.secondary)
                        Text(L("player.media_missing"))
                            .font(.headline)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .padding(24)
                } else if controller.isAudioOnly {
                    VideoStageAudioPosterView(controller: controller)
                } else {
                    AVPlayerLayerView(player: controller.player)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { location in
                            handleStageDoubleClick(at: location, width: stageGeo.size.width)
                        }
                        .onTapGesture(count: 1) {
                            wakeChrome()
                            controller.togglePlay()
                        }
                }

                if controller.isCastingActive && !controller.mediaMissing {
                    VideoStageCastingOverlay(
                        controller: controller,
                        theme: theme,
                        castPopoverPresented: $castPopoverPresented
                    )
                }

                if controller.blockerEnabled && !controller.isAudioOnly && !controller.mediaMissing && !controller.isCastingActive {
                    SubtitleBlockerOverlay(
                        rect: $blockerRect,
                        intensity: $blockerIntensity,
                        onCommit: onCommitBlockerRect,
                        onReset: onResetBlockerRect,
                        onClose: { controller.toggleBlocker() }
                    )
                }

                // Floating ±10s SeekBurstHud (`desktop/views/VideoDetailView.tsx`)
                if let dir = seekBurstDirection {
                    VideoStageSeekBurstOverlay(direction: dir)
                }

                // Center 3-button Liquid Glass transport (`desktop/views/VideoStageCenterControls.tsx`)
                if showChrome && !controller.mediaMissing && !controller.isCastingActive {
                    VideoStageCenterTransport(controller: controller, onWakeChrome: wakeChrome)
                        .transition(.opacity)
                }

                // Live subtitle caption overlay when the Subtitle Studio panel is hidden
                if !controller.showSubtitlesPanel,
                   let active = controller.activeSubtitle,
                   let cur = controller.currentSentence {
                    let masked = controller.isSentenceMasked(cur)
                    VStack {
                        Spacer()
                        VStack(spacing: 4) {
                            Text(CaptionPlayback.displaySentenceText(active.primary, isMasked: masked, isRevealed: !masked))
                                .font(.title3.weight(.medium))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                            if controller.showBilingual, !masked, let sec = active.secondary {
                                Text(sec)
                                    .font(.callout)
                                    .foregroundStyle(.white.opacity(0.82))
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(.horizontal, 24)
                        .padding(.bottom, showChrome ? 86 : 22)
                    }
                    .allowsHitTesting(false)
                }

                // Floating Liquid Glass Top Header & Bottom Controls
                VStack(spacing: 0) {
                    floatingHeader
                    Spacer(minLength: 0)
                    VideoStageControlsView(
                        controller: controller,
                        isScrubbing: $isScrubbing,
                        scrubTimeSec: $scrubTimeSec,
                        castPopoverPresented: $castPopoverPresented
                    )
                }
                .opacity(showChrome ? 1 : 0)
                .allowsHitTesting(showChrome)
                .animation(.easeInOut(duration: 0.22), value: showChrome)

                // Persistent 3px bottom progress hairline when controls fade out while playing
                if !showChrome && controller.durationSec > 0 && !controller.mediaMissing {
                    VStack {
                        Spacer()
                        GeometryReader { barGeo in
                            let frac = max(0, min(1, controller.currentTimeSec / max(controller.durationSec, 1)))
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.white.opacity(0.18))
                                Rectangle()
                                    .fill(theme.brand)
                                    .frame(width: barGeo.size.width * CGFloat(frac))
                            }
                        }
                        .frame(height: 3)
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
        }
        .matchedGeometryEffect(id: "hero-\(entry.videoId)", in: heroNamespace)
        .coordinateSpace(name: "blockerStage")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onContinuousHover { phase in
            switch phase {
            case .active:
                isStageHovered = true
                wakeChrome()
            case .ended:
                isStageHovered = false
                scheduleIdleHide()
            }
        }
        .onChange(of: controller.isPlaying) { _, playing in
            if playing {
                scheduleIdleHide()
            } else {
                idleHideTask?.cancel()
                isChromeAwake = true
            }
        }
        .onDisappear {
            idleHideTask?.cancel()
        }
    }

    private func wakeChrome() {
        isChromeAwake = true
        scheduleIdleHide()
    }

    private func scheduleIdleHide() {
        idleHideTask?.cancel()
        guard controller.isPlaying else { return }
        idleHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard !Task.isCancelled else { return }
            if controller.isPlaying && !isScrubbing && !castPopoverPresented {
                withAnimation(.easeInOut(duration: 0.24)) {
                    isChromeAwake = false
                }
            }
        }
    }

    private func handleStageDoubleClick(at location: CGPoint, width: CGFloat) {
        let ratio = width > 0 ? location.x / width : 0.5
        if ratio < 0.34 {
            controller.seek(by: -10)
            triggerSeekBurst(-1)
        } else if ratio > 0.66 {
            controller.seek(by: 10)
            triggerSeekBurst(1)
        } else {
            withAnimation(.easeInOut(duration: 0.18)) {
                controller.toggleSubtitlesPanel()
            }
        }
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

    // MARK: - Floating Liquid Glass Header

    private var floatingHeader: some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                EarIcon(.chevronLeft, size: 14)
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.14), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("\(L("action.back_to_library")) (Esc)")

            Text(entry.title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.94))
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 8)

            // Top-right Liquid Glass capsule: stacked/side layout + subtitles toggle + more menu
            HStack(spacing: 4) {
                Button(action: onToggleLayout) {
                    EarIcon(layoutMode == .stacked ? .layoutStacked : .layoutSide, size: 13)
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.plain)
                .help(L("player.toggle_layout"))

                Divider()
                    .frame(height: 12)
                    .overlay(Color.white.opacity(0.25))

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        controller.toggleSubtitlesPanel()
                    }
                } label: {
                    EarIcon(.subtitles, size: 13)
                        .foregroundStyle(
                            controller.showSubtitlesPanel
                                ? Color(red: 0x93 / 255, green: 0xC5 / 255, blue: 0xFD / 255)
                                : .white.opacity(0.75)
                        )
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.plain)
                .help("\(L("player.toggle_studio")) (C)")

                Divider()
                    .frame(height: 12)
                    .overlay(Color.white.opacity(0.25))

                Menu {
                    if let mediaURL {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([mediaURL])
                        } label: {
                            Label(L("action.reveal_in_finder"), systemImage: "folder")
                        }
                    }
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(entry.url, forType: .string)
                    } label: {
                        Label(L("action.copy_url"), systemImage: "link")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Color.white.opacity(0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
        }
        // Clear macOS traffic lights under `.hiddenTitleBar`
        .padding(.leading, 78)
        .padding(.trailing, 14)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .background(
            LinearGradient(
                colors: [Color.black.opacity(0.74), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
}
