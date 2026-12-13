import AVFoundation
import SwiftUI
import UIKit

struct MiniPlayerBarView: View {
    let session: PlayerSession
    let theme: EarTheme
    let copy: AppCopy
    let onExpand: () -> Void
    let onClose: () -> Void

    @State private var dragOffset: CGSize = .zero
    @State private var audioThumbImage: UIImage?

    private var item: MirrorItemView? { session.activeItem }
    private var isAudioOnly: Bool { item?.isAudioOnly ?? false }

    var body: some View {
        VStack(spacing: 0) {
            MiniPlayerProgressBar(
                playbackTime: session.playbackTime,
                durationSec: session.durationSec,
                theme: theme
            )

            HStack(spacing: 10) {
                thumbnailStage
                    .frame(width: 84, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(.white.opacity(0.12), lineWidth: 0.5)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(item?.title ?? copy.videoInfo)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    MiniPlayerTimeLabel(
                        playbackTime: session.playbackTime,
                        durationSec: session.durationSec
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 4) {
                    Button {
                        session.togglePlay()
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Image(systemName: session.isPlaying ? "pause.fill" : (session.isPlaybackEnded ? "arrow.counterclockwise" : "play.fill"))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 36, height: 36)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(session.isPlaying ? copy.pause : (session.isPlaybackEnded ? copy.replay : copy.play))

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: 32)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(copy.close)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .background(theme.card.opacity(0.82), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(theme.line, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(theme.isDark ? 0.45 : 0.14), radius: 14, y: 5)
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture {
            onExpand()
        }
        .offset(x: min(0, dragOffset.width), y: max(0, dragOffset.height))
        .opacity(dismissOpacity)
        .gesture(dismissDragGesture)
        .task(id: session.thumbURL?.path) {
            guard isAudioOnly, let thumbURL = session.thumbURL else {
                audioThumbImage = nil
                return
            }
            if let cached = ThumbnailImageCache.shared.cachedImage(for: thumbURL, maxPixelSize: 256) {
                audioThumbImage = cached
                return
            }
            audioThumbImage = await ThumbnailImageCache.shared.loadImage(from: thumbURL, maxPixelSize: 256)
        }
    }

    @ViewBuilder
    private var thumbnailStage: some View {
        ZStack {
            Color.black

            if isAudioOnly {
                if let audioThumbImage {
                    Image(uiImage: audioThumbImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "headphones")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white.opacity(0.75))
                }
            } else {
                InlineAVPlayerLayerView(
                    player: session.player,
                    videoGravity: .resizeAspectFill,
                    allowsPiP: true,
                    pipController: session.pipController,
                    pipSurface: .miniplayer
                )
                .allowsHitTesting(false)
            }
        }
    }

    private var dismissOpacity: Double {
        let horizontal = abs(min(0, dragOffset.width)) / 140.0
        let vertical = max(0, dragOffset.height) / 90.0
        return max(0.35, 1.0 - max(horizontal, vertical) * 0.65)
    }

    private var dismissDragGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height
                if dy > 0 && dy >= abs(dx) {
                    dragOffset = CGSize(width: 0, height: dy)
                } else if dx < 0 && abs(dx) > abs(dy) {
                    dragOffset = CGSize(width: dx, height: 0)
                }
            }
            .onEnded { value in
                let shouldDismissDown = value.translation.height > 44 || value.predictedEndTranslation.height > 90
                let shouldDismissLeft = value.translation.width < -72 || value.predictedEndTranslation.width < -140
                if shouldDismissDown || shouldDismissLeft {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onClose()
                } else {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        dragOffset = .zero
                    }
                }
            }
    }
}

/// Isolated 12.5Hz progress hairline so `MiniPlayerBarView` doesn't re-render its blur/shadow/AVPlayerLayer on every tick.
private struct MiniPlayerProgressBar: View {
    let playbackTime: PlaybackTimeState
    let durationSec: Double
    let theme: EarTheme

    var body: some View {
        let dur = max(0.1, durationSec)
        let ratio = min(1, max(0, playbackTime.currentTimeSec / dur))
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(theme.line)
                Rectangle()
                    .fill(theme.brand)
                    .frame(width: geo.size.width * ratio)
            }
        }
        .frame(height: 2.5)
    }
}

/// Isolated 12.5Hz time label for `MiniPlayerBarView`.
private struct MiniPlayerTimeLabel: View {
    let playbackTime: PlaybackTimeState
    let durationSec: Double

    var body: some View {
        let cur = CaptionPlayback.formatTime(Int(max(0, playbackTime.currentTimeSec) * 1000))
        let dur = CaptionPlayback.formatTime(Int(max(0, durationSec) * 1000))
        Text("\(cur) / \(dur)")
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}
