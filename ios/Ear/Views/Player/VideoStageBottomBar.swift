import SwiftUI
import UIKit

/// Bottom overlay bar for `VideoStageView` (seek bar, time label, study toggles, and fullscreen control).
struct VideoStageBottomBar: View {
    let playbackTime: PlaybackTimeState
    let durationSec: Double
    let sentences: [Sentence]
    let maskAll: Bool
    let sentencePause: Bool
    let showSubtitles: Bool
    let blockerEnabled: Bool
    let isMuted: Bool
    let isAudioOnly: Bool
    let hasMedia: Bool
    let isFullscreen: Bool
    let isCompactStage: Bool
    let isRegularWidth: Bool
    let pipSupported: Bool
    let pipPossible: Bool
    let pipActive: Bool
    let bottomInset: CGFloat
    let leadingInset: CGFloat
    let trailingInset: CGFloat
    let brandColor: Color
    let copy: AppCopy

    @Binding var seekBarFrame: CGRect

    let onSeek: (Double) -> Void
    let onToggleMask: () -> Void
    let onToggleSentencePause: () -> Void
    let onToggleSubtitles: () -> Void
    let onToggleBlockerTap: () -> Void
    let onToggleMute: () -> Void
    let onTogglePiP: () -> Void
    let onToggleFullscreen: () -> Void

    private var hasSentences: Bool { !sentences.isEmpty }

    var body: some View {
        let btnSize: CGFloat = isFullscreen ? 32 : 28
        let corner: CGFloat = isFullscreen ? 8 : 7

        VStack(spacing: isCompactStage ? 3 : 6) {
            VideoSeekBar(
                playbackTime: playbackTime,
                durationSec: durationSec,
                sentences: sentences,
                showSentencePreview: !maskAll,
                brandColor: brandColor,
                onSeek: onSeek
            )
            .background {
                GeometryReader { geo in
                    let frame = geo.frame(in: .named("videoStageLocal"))
                    Color.clear
                        .onAppear { seekBarFrame = frame }
                        .onChange(of: frame) { _, newFrame in
                            seekBarFrame = newFrame
                        }
                        .onDisappear { seekBarFrame = .zero }
                }
            }

            HStack(spacing: isFullscreen ? 10 : 7) {
                VideoTimeLabel(playbackTime: playbackTime, durationSec: durationSec, isFullscreen: isFullscreen)

                Spacer(minLength: 0)

                if !isFullscreen && (!showSubtitles || hasSentences) {
                    barButton(
                        icon: maskAll ? "eye.slash.fill" : "eye.fill",
                        active: maskAll,
                        size: btnSize,
                        corner: corner,
                        label: copy.blindMask,
                        action: onToggleMask
                    )

                    barButton(
                        icon: sentencePause ? "text.line.last.and.arrowtriangle.forward" : "text.justify.left",
                        active: sentencePause,
                        size: btnSize,
                        corner: corner,
                        label: copy.sentencePause,
                        action: onToggleSentencePause
                    )
                }

                if !isFullscreen {
                    barButton(
                        icon: showSubtitles ? "captions.bubble.fill" : "captions.bubble",
                        active: showSubtitles,
                        size: btnSize,
                        corner: corner,
                        label: showSubtitles ? copy.hideSubtitles : copy.showSubtitles,
                        action: onToggleSubtitles
                    )
                }

                if !isAudioOnly && (isFullscreen || !isCompactStage) {
                    barButton(
                        icon: blockerEnabled ? "rectangle.bottomhalf.inset.filled" : "rectangle.dashed",
                        active: blockerEnabled,
                        size: btnSize,
                        corner: corner,
                        label: copy.subtitleBlocker,
                        action: onToggleBlockerTap
                    )
                }

                if isFullscreen || isRegularWidth {
                    barButton(
                        icon: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                        active: isMuted,
                        size: btnSize,
                        corner: corner,
                        label: isMuted ? copy.unmute : copy.mute,
                        action: onToggleMute
                    )

                    if !isAudioOnly && hasMedia && pipSupported {
                        barButton(
                            icon: pipActive ? "pip.exit" : "pip.enter",
                            active: pipActive,
                            size: btnSize,
                            corner: corner,
                            label: copy.pictureInPicture,
                            action: onTogglePiP
                        )
                        .disabled(!pipPossible && !pipActive)
                        .opacity((pipPossible || pipActive) ? 1 : 0.45)
                    }
                }

                if !isAudioOnly && hasMedia {
                    barButton(
                        icon: isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                        active: false,
                        size: btnSize,
                        corner: corner,
                        label: isFullscreen ? copy.exitFullscreen : copy.fullscreen,
                        action: onToggleFullscreen
                    )
                }
            }
        }
        .padding(.leading, max(12, leadingInset + 12))
        .padding(.trailing, max(12, trailingInset + 12))
        .padding(.top, isCompactStage ? 10 : 18)
        .padding(.bottom, (isCompactStage ? 5 : 8) + bottomInset)
        .background {
            LinearGradient(
                colors: [.clear, .black.opacity(0.5), .black.opacity(0.84)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }

    private func barButton(
        icon: String,
        active: Bool,
        size: CGFloat,
        corner: CGFloat,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(active ? brandColor : .white.opacity(0.9))
                .frame(width: size, height: size)
                .background(.white.opacity(active ? 0.18 : 0.08), in: RoundedRectangle(cornerRadius: corner))
        }
        .accessibilityLabel(label)
    }
}
