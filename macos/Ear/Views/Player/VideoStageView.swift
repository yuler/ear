// Floating bottom Liquid Glass seek bar & icon-only controls live in `VideoStageControlsView.swift`.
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

/// Video stage with floating Liquid Glass header + bottom icon-only controls (`09-desktop` 03a/03b/03c).
struct VideoStageView: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: LibraryEntry
    let mediaURL: URL?
    let controller: PlayerController
    @Binding var layoutMode: PlayerLayoutMode
    @Binding var blockerRect: SubtitleBlockerRect
    let onBack: () -> Void
    let onCommitBlockerRect: (SubtitleBlockerRect) -> Void
    let onResetBlockerRect: () -> Void

    @State private var isScrubbing = false
    @State private var scrubTimeSec: Double = 0
    @State private var isStageHovered = false
    @State private var castPopoverPresented = false

    private var showChrome: Bool {
        !controller.isPlaying || isStageHovered || isScrubbing || castPopoverPresented || controller.isCastingActive
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        ZStack {
            Color.black

            if controller.mediaMissing {
                missingMediaView
            } else if controller.isAudioOnly {
                audioPosterStage
            } else {
                AVPlayerLayerView(player: controller.player)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        controller.togglePlay()
                    }
            }

            if controller.isCastingActive && !controller.mediaMissing {
                castingStageOverlay(theme: theme)
            }

            if controller.blockerEnabled && !controller.isAudioOnly && !controller.mediaMissing && !controller.isCastingActive {
                SubtitleBlockerOverlay(
                    rect: $blockerRect,
                    onCommit: onCommitBlockerRect,
                    onReset: onResetBlockerRect
                )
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
            // Invisible chrome must not swallow clicks meant for the video (e.g. tap to play/pause).
            .allowsHitTesting(showChrome)
            .animation(.easeInOut(duration: 0.2), value: showChrome)
        }
        .coordinateSpace(name: "blockerStage")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onHover { isStageHovered = $0 }
    }

    // MARK: - Floating Liquid Glass Header

    private var floatingHeader: some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.14), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("\(String(localized: "action.back_to_library")) (Esc)")

            Text(entry.title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.94))
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 8)

            // Top-right Liquid Glass capsule: stacked/side layout + subtitles toggle + more menu
            HStack(spacing: 4) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        layoutMode = (layoutMode == .stacked) ? .side : .stacked
                    }
                } label: {
                    Image(systemName: layoutMode == .stacked ? "rectangle.split.2x1" : "rectangle.split.1x2")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.plain)
                .help(String(localized: "player.toggle_layout"))

                Divider()
                    .frame(height: 12)
                    .overlay(Color.white.opacity(0.25))

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        controller.toggleSubtitlesPanel()
                    }
                } label: {
                    Image(systemName: "captions.bubble")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(
                            controller.showSubtitlesPanel
                                ? Color(red: 0x93 / 255, green: 0xC5 / 255, blue: 0xFD / 255)
                                : .white.opacity(0.75)
                        )
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.plain)
                .help(String(localized: "player.toggle_studio"))

                Divider()
                    .frame(height: 12)
                    .overlay(Color.white.opacity(0.25))

                Menu {
                    if let mediaURL {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([mediaURL])
                        } label: {
                            Label(String(localized: "action.reveal_in_finder"), systemImage: "folder")
                        }
                    }
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(entry.url, forType: .string)
                    } label: {
                        Label(String(localized: "action.copy_url"), systemImage: "link")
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

    // MARK: - Casting / Missing / Audio-Only Stages

    private func castingStageOverlay(theme: EarTheme) -> some View {
        ZStack {
            Color.black
                .overlay {
                    if let posterURL = controller.posterURL {
                        PosterThumbnailView(url: posterURL, cornerRadius: 0)
                            .blur(radius: 26)
                            .scaleEffect(1.12)
                            .opacity(0.45)
                    }
                }
                .overlay(Color.black.opacity(0.55))
                .clipped()

            VStack(spacing: 14) {
                Image(systemName: controller.dlnaController.isCasting ? "tv" : "airplayvideo")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(theme.brand)

                Text(String(format: String(localized: "cast.casting_to"), controller.castingDeviceName ?? "TV"))
                    .font(.headline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                HStack(spacing: 10) {
                    Button {
                        castPopoverPresented = true
                    } label: {
                        Text(String(localized: "cast.switch_device"))
                            .font(.callout.weight(.medium))
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        controller.stopCasting()
                    } label: {
                        Text(String(localized: "cast.stop"))
                            .font(.callout.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.brand)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(.white.opacity(0.16), lineWidth: 1)
            )
            .environment(\.colorScheme, .dark)
        }
    }

    private var missingMediaView: some View {
        VStack(spacing: 10) {
            Image(systemName: "film.slash")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text(String(localized: "player.media_missing"))
                .font(.headline)
                .foregroundStyle(.white.opacity(0.85))
        }
        .padding(24)
    }

    private var audioPosterStage: some View {
        ZStack {
            if let posterURL = controller.posterURL {
                PosterThumbnailView(url: posterURL, cornerRadius: 0)
                    .blur(radius: 36)
                    .opacity(0.35)
                    .scaleEffect(1.15)
            }

            VStack(spacing: 16) {
                PosterThumbnailView(url: controller.posterURL, cornerRadius: 14)
                    .frame(maxWidth: 340)
                    .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
                    .onTapGesture {
                        controller.togglePlay()
                    }

                HStack(spacing: 8) {
                    Image(systemName: controller.isPlaying ? "waveform" : "headphones")
                        .foregroundStyle(EarTheme.brandBlue)
                    Text(String(localized: "player.audio_only_badge"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.1), in: Capsule())
            }
            .padding(24)
        }
    }
}
