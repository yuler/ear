import AVFoundation
import AVKit
import AppKit
import SwiftUI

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

/// Native macOS AirPlay route picker button backed by `AVRoutePickerView`.
struct AirPlayRoutePickerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.player = player
        picker.isRoutePickerButtonBordered = false
        return picker
    }

    func updateNSView(_ nsView: AVRoutePickerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }
}

/// Video stage + audio-only poster mode + SubtitleBlockerOverlay + custom transport bar.
struct VideoStageView: View {
    @Environment(\.colorScheme) private var colorScheme
    let controller: PlayerController
    @Binding var blockerRect: SubtitleBlockerRect
    let onCommitBlockerRect: (SubtitleBlockerRect) -> Void
    let onResetBlockerRect: () -> Void

    @State private var isScrubbing = false
    @State private var scrubTimeSec: Double = 0
    @State private var castPopoverPresented = false

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(spacing: 0) {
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

                // Live subtitle caption overlay when the side panel is hidden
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
                        .padding(.bottom, 16)
                    }
                    .allowsHitTesting(false)
                }
            }
            .coordinateSpace(name: "blockerStage")
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            transportBar(theme: theme)
        }
    }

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
                    .frame(maxWidth: 380)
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

    private func transportBar(theme: EarTheme) -> some View {
        let maxTime = max(controller.durationSec, 1)
        let displayedTime = isScrubbing ? scrubTimeSec : controller.currentTimeSec

        return VStack(spacing: 6) {
            HStack(spacing: 10) {
                Text(CaptionPlayback.formatTime(seconds: displayedTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 40, alignment: .trailing)

                Slider(
                    value: Binding(
                        get: { min(maxTime, displayedTime) },
                        set: { newVal in
                            scrubTimeSec = newVal
                            if !isScrubbing {
                                controller.seek(to: newVal)
                            }
                        }
                    ),
                    in: 0...maxTime,
                    onEditingChanged: { editing in
                        isScrubbing = editing
                        if !editing {
                            controller.seek(to: scrubTimeSec)
                        }
                    }
                )
                .controlSize(.small)
                .tint(theme.brand)

                Text(CaptionPlayback.formatTime(seconds: controller.durationSec))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 40, alignment: .leading)
            }

            HStack(spacing: 12) {
                // Sentence & Play Controls
                HStack(spacing: 4) {
                    Button {
                        controller.prevSentence()
                    } label: {
                        Image(systemName: "backward.end.fill")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!controller.canGoPrevSentence)
                    .help(String(localized: "player.prev_sentence"))

                    Button {
                        controller.togglePlay()
                    } label: {
                        Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3)
                            .frame(width: 28, height: 24)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.brand)
                    .disabled(controller.mediaMissing)
                    .help(String(localized: "player.play_pause"))

                    Button {
                        controller.nextSentence()
                    } label: {
                        Image(systemName: "forward.end.fill")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!controller.canGoNextSentence)
                    .help(String(localized: "player.next_sentence"))

                    Button {
                        controller.repeatCurrentSentence()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .buttonStyle(.borderless)
                    .disabled(controller.mediaMissing)
                    .help(String(localized: "player.repeat_sentence"))
                }

                Divider().frame(height: 16)

                // Rate Menu
                Menu {
                    ForEach(PlaybackRate.allCases) { preset in
                        Button {
                            controller.setRate(preset)
                        } label: {
                            HStack {
                                Text(preset.label)
                                if controller.rate == preset {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Text(controller.rate.label)
                        .font(.callout.monospacedDigit().weight(.medium))
                        .frame(minWidth: 42)
                }
                .menuStyle(.borderlessButton)
                .help(String(localized: "player.playback_speed"))

                Spacer()

                // Volume
                HStack(spacing: 6) {
                    Button {
                        controller.toggleMute()
                    } label: {
                        Image(systemName: controller.isMuted || controller.volume == 0
                            ? "speaker.slash.fill"
                            : (controller.volume < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.2.fill"))
                    }
                    .buttonStyle(.borderless)
                    .help(String(localized: "player.mute"))

                    Slider(
                        value: Binding(
                            get: { controller.isMuted ? 0 : Double(controller.volume) },
                            set: { controller.setVolume(Float($0)) }
                        ),
                        in: 0...1
                    )
                    .controlSize(.mini)
                    .frame(width: 72)
                }

                // Cast to TV (DLNA + AirPlay)
                Button {
                    castPopoverPresented.toggle()
                } label: {
                    Image(systemName: "airplayvideo")
                        .foregroundStyle(controller.isCastingActive ? theme.brand : .primary)
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(controller.mediaMissing || controller.isAudioOnly)
                .help(String(localized: "player.airplay"))
                .popover(isPresented: $castPopoverPresented, arrowEdge: .top) {
                    CastPopoverView(
                        controller: controller,
                        brandColor: theme.brand,
                        onDismiss: { castPopoverPresented = false }
                    )
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(theme.well)
        .overlay(alignment: .top) {
            Rectangle().fill(theme.line).frame(height: 1)
        }
    }
}
