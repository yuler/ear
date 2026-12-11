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

    private var item: MirrorItemView? { session.activeItem }
    private var isAudioOnly: Bool { item?.isAudioOnly ?? false }

    private var progressRatio: Double {
        let dur = max(0.1, session.durationSec)
        return min(1, max(0, session.currentTimeSec / dur))
    }

    private var subtitleLine: String {
        let cur = CaptionSegmentation.formatTime(Int(max(0, session.currentTimeSec) * 1000))
        let dur = CaptionSegmentation.formatTime(Int(max(0, session.durationSec) * 1000))
        return "\(cur) / \(dur)"
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(theme.line)
                    Rectangle()
                        .fill(theme.brand)
                        .frame(width: geo.size.width * progressRatio)
                }
            }
            .frame(height: 2.5)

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

                    Text(subtitleLine)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 4) {
                    Button {
                        session.togglePlay()
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 36, height: 36)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(session.isPlaying ? copy.pause : copy.play)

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
    }

    @ViewBuilder
    private var thumbnailStage: some View {
        ZStack {
            Color.black

            if isAudioOnly {
                if let thumbURL = session.thumbURL, let uiImage = UIImage(contentsOfFile: thumbURL.path) {
                    Image(uiImage: uiImage)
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

/// Non-interactive mini-player card chrome rendered inside the morphing detail container
/// while the live `VideoStageView` shrinks into the left `84×48` thumbnail slot.
struct MiniPlayerMorphChromeView: View {
    let session: PlayerSession
    let item: MirrorItemView?
    let theme: EarTheme
    let copy: AppCopy

    private var progressRatio: Double {
        let dur = max(0.1, session.durationSec)
        return min(1, max(0, session.currentTimeSec / dur))
    }

    private var subtitleLine: String {
        let cur = CaptionSegmentation.formatTime(Int(max(0, session.currentTimeSec) * 1000))
        let dur = CaptionSegmentation.formatTime(Int(max(0, session.durationSec) * 1000))
        return "\(cur) / \(dur)"
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(theme.line)
                    Rectangle()
                        .fill(theme.brand)
                        .frame(width: geo.size.width * progressRatio)
                }
            }
            .frame(height: 2.5)

            HStack(spacing: 10) {
                Color.clear
                    .frame(width: PlayerMorphTransitionMath.miniThumbSlot.width, height: PlayerMorphTransitionMath.miniThumbSlot.height)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item?.title ?? copy.videoInfo)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(subtitleLine)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 4) {
                    Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 36, height: 36)

                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Mirrors MiniPlayerBarView's own card styling so the morph hands off seamlessly;
        // the overlay card around it stays transparent.
        .background(.ultraThinMaterial, in: shape)
        .background(theme.card.opacity(0.82), in: shape)
        .clipShape(shape)
        .overlay(shape.stroke(theme.line, lineWidth: 0.75))
        .shadow(color: .black.opacity(theme.isDark ? 0.45 : 0.14), radius: 14, y: 5)
        .allowsHitTesting(false)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: PlayerMorphTransitionMath.miniBarCornerRadius, style: .continuous)
    }
}
