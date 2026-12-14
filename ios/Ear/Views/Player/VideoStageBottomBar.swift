import SwiftUI
import UIKit

/// Bottom overlay bar for `VideoStageView`: seek bar above an aligned row of time + speed/study/fullscreen controls.
struct VideoStageBottomBar: View {
    let playbackTime: PlaybackTimeState
    let durationSec: Double
    let sentences: [Sentence]
    let rate: PlaybackRate
    let maskAll: Bool
    let showSubtitles: Bool
    let showVideoCaptions: Bool
    let showBilingual: Bool
    let hasSecondaryCaptions: Bool
    let blockerEnabled: Bool
    let isAudioOnly: Bool
    let hasMedia: Bool
    let isExternalPlaybackActive: Bool
    let isFullscreen: Bool
    let isCompactStage: Bool
    var isInteractive: Bool = true
    let bottomInset: CGFloat
    let leadingInset: CGFloat
    let trailingInset: CGFloat
    let brandColor: Color
    let copy: AppCopy

    @Binding var seekBarFrame: CGRect

    let onSeek: (Double) -> Void
    let onScrubbingChanged: (Bool) -> Void
    let onBarInteraction: () -> Void
    let onCycleRate: () -> Void
    let onToggleSubtitles: () -> Void
    let onToggleVideoCaptions: () -> Void
    let onToggleBilingual: () -> Void
    let onToggleBlockerTap: () -> Void
    let onToggleFullscreen: () -> Void

    private var hasSentences: Bool { !sentences.isEmpty }

    var body: some View {
        let btnHeight: CGFloat = isFullscreen ? 36 : 32
        let corner: CGFloat = isFullscreen ? 9 : 8
        let horizontalPad = max(16, leadingInset + 12)
        let trailingPad = max(16, trailingInset + 12)

        VStack(spacing: isCompactStage ? 4 : 8) {
            VideoSeekBar(
                playbackTime: playbackTime,
                durationSec: durationSec,
                sentences: sentences,
                // Blind mask belongs to the transcript pane, so it only hides previews while the pane is on.
                showSentencePreview: !(maskAll && showSubtitles),
                brandColor: brandColor,
                onSeek: onSeek,
                onScrubbingChanged: onScrubbingChanged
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

            HStack(spacing: 8) {
                VideoTimeLabel(playbackTime: playbackTime, durationSec: durationSec, isFullscreen: isFullscreen)

                Spacer(minLength: 8)

                rateButton(height: btnHeight, corner: corner)

                if hasSentences && (isFullscreen || !showSubtitles) {
                    if hasSecondaryCaptions && showVideoCaptions {
                        Button {
                            onToggleBilingual()
                            UISelectionFeedbackGenerator().selectionChanged()
                        } label: {
                            Text(showBilingual ? copy.bilingualMode : copy.primaryOnlyMode)
                                .font(.system(size: isFullscreen ? 12 : 11, weight: .semibold))
                                .foregroundStyle(showBilingual ? brandColor : .white.opacity(0.92))
                                .padding(.horizontal, 8)
                                .frame(minHeight: btnHeight, maxHeight: btnHeight)
                                .background(
                                    .white.opacity(showBilingual ? 0.18 : 0.10),
                                    in: RoundedRectangle(cornerRadius: corner, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(copy.toggleBilingual)
                    }

                    barButton(
                        icon: showVideoCaptions ? "captions.bubble.fill" : "captions.bubble",
                        active: showVideoCaptions,
                        size: btnHeight,
                        corner: corner,
                        label: showVideoCaptions ? copy.hideSubtitles : copy.showSubtitles,
                        action: onToggleVideoCaptions
                    )
                }

                if !isFullscreen && hasSentences {
                    barButton(
                        icon: showSubtitles ? "list.bullet.rectangle.fill" : "list.bullet.rectangle",
                        active: showSubtitles,
                        size: btnHeight,
                        corner: corner,
                        label: showSubtitles ? copy.hideTranscript : copy.showTranscript,
                        action: onToggleSubtitles
                    )
                }

                if !isAudioOnly {
                    barButton(
                        icon: "checkerboard.rectangle",
                        active: blockerEnabled,
                        size: btnHeight,
                        corner: corner,
                        label: copy.subtitleBlocker,
                        action: onToggleBlockerTap
                    )
                }

                if !isAudioOnly && hasMedia {
                    AirPlayRoutePickerButton(
                        brandColor: brandColor,
                        active: isExternalPlaybackActive,
                        isInteractive: isInteractive
                    )
                    .frame(width: btnHeight, height: btnHeight)
                    .background(
                        .white.opacity(isExternalPlaybackActive ? 0.18 : 0.10),
                        in: RoundedRectangle(cornerRadius: corner, style: .continuous)
                    )
                    .accessibilityLabel(copy.airplay)

                    barButton(
                        icon: isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                        active: false,
                        size: btnHeight,
                        corner: corner,
                        label: isFullscreen ? copy.exitFullscreen : copy.fullscreen,
                        action: onToggleFullscreen
                    )
                }
            }
        }
        .padding(.leading, horizontalPad)
        .padding(.trailing, trailingPad)
        .padding(.top, isCompactStage ? 10 : 18)
        .padding(.bottom, (isCompactStage ? 6 : 10) + bottomInset)
        .background {
            LinearGradient(
                colors: [.clear, .black.opacity(0.5), .black.opacity(0.84)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onBarInteraction()
        }
    }

    private func rateButton(height: CGFloat, corner: CGFloat) -> some View {
        let active = rate != .x1_0
        return Button {
            onCycleRate()
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            Text(rate.label)
                .font(.system(size: isFullscreen ? 13 : 12, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(active ? brandColor : .white.opacity(0.92))
                .padding(.horizontal, 8)
                .frame(minWidth: isFullscreen ? 46 : 42, minHeight: height, maxHeight: height)
                .background(.white.opacity(active ? 0.18 : 0.10), in: RoundedRectangle(cornerRadius: corner, style: .continuous))
        }
        .buttonStyle(.plain)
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
                .font(.system(size: isFullscreen ? 14 : 13, weight: .semibold))
                .foregroundStyle(active ? brandColor : .white.opacity(0.92))
                .frame(width: size, height: size)
                .background(.white.opacity(active ? 0.18 : 0.10), in: RoundedRectangle(cornerRadius: corner, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
