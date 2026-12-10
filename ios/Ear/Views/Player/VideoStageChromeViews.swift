import SwiftUI
import UIKit

struct VideoStageAudioArtworkView: View {
    let thumbURL: URL?
    let remoteThumbnailURL: String?
    let audioBadgeText: String

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let thumbURL, let uiImage = UIImage(contentsOfFile: thumbURL.path) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else if let raw = remoteThumbnailURL, let remote = URL(string: raw), !raw.isEmpty {
                AsyncImage(url: remote) { phase in
                    if case .success(let image) = phase {
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }

            HStack(spacing: 5) {
                Image(systemName: "headphones")
                    .font(.caption2.weight(.semibold))
                Text(audioBadgeText)
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.black.opacity(0.55), in: Capsule())
            .padding(10)
        }
    }

    private var placeholder: some View {
        Image(systemName: "headphones")
            .font(.system(size: 40, weight: .light))
            .foregroundStyle(.white.opacity(0.35))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct VideoStageTopBar: View {
    let title: String
    let topInset: CGFloat
    let leadingInset: CGFloat
    let trailingInset: CGFloat
    let isFullscreen: Bool
    let isCompactStage: Bool
    let isRegularWidth: Bool
    let isAudioOnly: Bool
    let hasMedia: Bool
    let isMuted: Bool
    let rate: PlaybackRate
    let pipSupported: Bool
    let pipPossible: Bool
    let pipActive: Bool
    let showLayoutToggle: Bool
    let layoutMode: PlayerLayoutMode
    let sentenceLength: SentenceLengthMode
    let brandColor: Color
    let copy: AppCopy

    let onBack: () -> Void
    let onCycleRate: () -> Void
    let onToggleMute: () -> Void
    let onTogglePiP: () -> Void
    let onToggleLayout: () -> Void
    let onChangeSentenceLength: (SentenceLengthMode) -> Void
    let onOpenRawSubtitles: () -> Void
    let onOpenVideoInfo: () -> Void

    var body: some View {
        let iconSize: CGFloat = isCompactStage ? 32 : 36
        HStack(spacing: 10) {
            Button(action: onBack) {
                Image(systemName: isFullscreen ? "chevron.down" : "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: iconSize, height: iconSize)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 0.75))
                    .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
                    .environment(\.colorScheme, .dark)
            }
            .accessibilityLabel(isFullscreen ? copy.exitFullscreen : copy.back)

            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                onCycleRate()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                Text(rate.label)
                    .font(.system(size: isCompactStage ? 11 : 12, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(rate != .x1_0 ? brandColor : .white)
                    .padding(.horizontal, isCompactStage ? 8 : 10)
                    .frame(height: isCompactStage ? 30 : 32)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.75))
                    .environment(\.colorScheme, .dark)
            }

            if !isFullscreen {
                trailingNavControls(iconSize: iconSize)
            }
        }
        .padding(.leading, max(12, leadingInset + 12))
        .padding(.trailing, max(12, trailingInset + 12))
        .padding(.top, topInset + (isCompactStage ? 4 : 8))
        .padding(.bottom, isCompactStage ? 8 : 16)
        .background {
            LinearGradient(
                colors: [.black.opacity(0.75), .black.opacity(0.28), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func trailingNavControls(iconSize: CGFloat) -> some View {
        if showLayoutToggle {
            HStack(spacing: 2) {
                Button(action: onToggleLayout) {
                    Image(systemName: layoutMode == .side ? "rectangle.split.1x2" : "rectangle.split.2x1")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .accessibilityLabel(layoutMode == .side ? copy.switchToStackedLayout : copy.switchToSideLayout)

                Rectangle()
                    .fill(.white.opacity(0.2))
                    .frame(width: 0.5, height: 16)

                moreOptionsMenu(size: 32, chrome: false)
            }
            .padding(.horizontal, 4)
            .frame(height: 36)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
            .environment(\.colorScheme, .dark)
        } else {
            moreOptionsMenu(size: iconSize, chrome: true)
        }
    }

    private func moreOptionsMenu(size: CGFloat, chrome: Bool) -> some View {
        Menu {
            if !isRegularWidth {
                Button(action: onToggleMute) {
                    Label(isMuted ? copy.unmute : copy.mute, systemImage: isMuted ? "speaker.wave.2.fill" : "speaker.slash.fill")
                }

                if !isAudioOnly && hasMedia && pipSupported {
                    Button(action: onTogglePiP) {
                        Label(copy.pictureInPicture, systemImage: pipActive ? "pip.exit" : "pip.enter")
                    }
                    .disabled(!pipPossible && !pipActive)
                }

                Divider()
            }

            Picker(copy.sentenceLength, selection: Binding(
                get: { sentenceLength },
                set: { onChangeSentenceLength($0) }
            )) {
                ForEach(SentenceLengthMode.allCases) { mode in
                    Text(copy.sentenceLengthName(mode)).tag(mode)
                }
            }

            Divider()

            Button(action: onOpenRawSubtitles) {
                Label(copy.rawSubtitles, systemImage: "captions.bubble")
            }

            Button(action: onOpenVideoInfo) {
                Label(copy.videoInfo, systemImage: "info.circle")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background {
                    if chrome {
                        Circle().fill(.ultraThinMaterial)
                    }
                }
                .overlay {
                    if chrome {
                        Circle().stroke(.white.opacity(0.18), lineWidth: 0.75)
                    }
                }
                .shadow(color: chrome ? .black.opacity(0.28) : .clear, radius: chrome ? 6 : 0, y: chrome ? 2 : 0)
                .contentShape(Circle())
                .environment(\.colorScheme, .dark)
        }
    }
}

/// Center transport controls in the video overlay: Prev Sentence, Play/Pause, Repeat Current, Next Sentence.
struct VideoStageCenterControls: View {
    let isPlaying: Bool
    let hasSentences: Bool
    let isCompactStage: Bool
    let isFullscreen: Bool
    let brandColor: Color
    let copy: AppCopy

    let onPrevSentence: () -> Void
    let onTogglePlay: () -> Void
    let onRepeatCurrent: () -> Void
    let onNextSentence: () -> Void

    var body: some View {
        let playSize: CGFloat = isFullscreen ? 60 : (isCompactStage ? 42 : 52)
        let secondarySize: CGFloat = isFullscreen ? 44 : (isCompactStage ? 32 : 38)
        let spacing: CGFloat = isFullscreen ? 26 : (isCompactStage ? 14 : 20)

        HStack(spacing: spacing) {
            if hasSentences {
                secondaryButton(
                    icon: "backward.end.fill",
                    size: secondarySize,
                    label: copy.previousSentence,
                    action: onPrevSentence
                )
            }

            Button(action: onTogglePlay) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font((isFullscreen ? Font.title : (isCompactStage ? Font.headline : Font.title2)).weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: playSize, height: playSize)
                    .background(brandColor, in: Circle())
                    .shadow(color: .black.opacity(0.38), radius: 10, y: 3)
            }
            .accessibilityLabel(isPlaying ? copy.pause : copy.play)

            if hasSentences {
                secondaryButton(
                    icon: "arrow.counterclockwise",
                    size: secondarySize,
                    label: copy.repeatSentence,
                    action: onRepeatCurrent
                )

                secondaryButton(
                    icon: "forward.end.fill",
                    size: secondarySize,
                    label: copy.nextSentence,
                    action: onNextSentence
                )
            }
        }
    }

    private func secondaryButton(icon: String, size: CGFloat, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font((isFullscreen ? Font.body : (isCompactStage ? Font.caption : Font.subheadline)).weight(.semibold))
                .foregroundStyle(.white.opacity(0.95))
                .frame(width: size, height: size)
                .background(.black.opacity(0.45), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.16), lineWidth: 0.75))
        }
        .accessibilityLabel(label)
    }
}

struct VideoTimeLabel: View {
    let playbackTime: PlaybackTimeState
    let durationSec: Double
    var isFullscreen: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Text(CaptionSegmentation.formatTime(Int(max(0, playbackTime.currentTimeSec) * 1000)))
                .foregroundStyle(.white.opacity(0.95))
            Text("/")
                .foregroundStyle(.white.opacity(0.45))
            Text(CaptionSegmentation.formatTime(Int(max(0, durationSec) * 1000)))
                .foregroundStyle(.white.opacity(0.7))
        }
        .font(.system(size: isFullscreen ? 12 : 11, weight: .medium, design: .monospaced))
        .monospacedDigit()
    }
}

struct CollapsedProgressHairline: View {
    let playbackTime: PlaybackTimeState
    let durationSec: Double
    let sentences: [Sentence]
    let brandColor: Color

    var body: some View {
        let dur = max(0.1, durationSec)
        let ratio = min(1, max(0, playbackTime.currentTimeSec / dur))
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.24))
                Rectangle()
                    .fill(brandColor)
                    .frame(width: max(0, geo.size.width * ratio))
            }
        }
        .frame(height: 3)
        .allowsHitTesting(false)
    }
}
