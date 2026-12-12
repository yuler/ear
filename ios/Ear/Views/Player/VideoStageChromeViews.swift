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

/// Navigation-only top bar matching system Navigation Bar Liquid Glass button metrics (44×44pt).
struct VideoStageTopBar: View {
    static let glassButtonSize: CGFloat = 44

    let title: String
    let topInset: CGFloat
    let leadingInset: CGFloat
    let trailingInset: CGFloat
    let isFullscreen: Bool
    let hasSentences: Bool
    let isMuted: Bool
    let showSubtitles: Bool
    let sentencePause: Bool
    let showLayoutToggle: Bool
    let layoutMode: PlayerLayoutMode
    let copy: AppCopy

    let onBack: () -> Void
    let onToggleMute: () -> Void
    let onToggleSubtitles: () -> Void
    let onToggleSentencePause: () -> Void
    let onToggleLayout: () -> Void
    let onOpenRawSubtitles: () -> Void
    let onOpenVideoInfo: () -> Void
    let onBarInteraction: () -> Void
    let onMenuOpenChanged: (Bool) -> Void

    var body: some View {
        let size = Self.glassButtonSize
        let resolvedTopPad: CGFloat = topInset > 0 ? topInset + 4 : 10

        HStack(spacing: 12) {
            Button(action: onBack) {
                Image(systemName: isFullscreen ? "chevron.down" : "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .modifier(PlayerGlassCircle())
            .accessibilityLabel(isFullscreen ? copy.exitFullscreen : copy.back)

            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            trailingNavControls(size: size)
        }
        .padding(.leading, max(16, leadingInset + 12))
        .padding(.trailing, max(16, trailingInset + 12))
        .padding(.top, resolvedTopPad)
        .padding(.bottom, 12)
        .background {
            LinearGradient(
                colors: [.black.opacity(0.76), .black.opacity(0.28), .clear],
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

    @ViewBuilder
    private func trailingNavControls(size: CGFloat) -> some View {
        if showLayoutToggle && !isFullscreen {
            HStack(spacing: 0) {
                Button(action: onToggleLayout) {
                    Image(systemName: layoutMode == .side ? "rectangle.split.1x2" : "rectangle.split.2x1")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: size, height: size)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(layoutMode == .side ? copy.switchToStackedLayout : copy.switchToSideLayout)

                Rectangle()
                    .fill(.white.opacity(0.2))
                    .frame(width: 0.5, height: 18)

                moreOptionsMenu(size: size, standaloneGlass: false)
            }
            .frame(height: size)
            .modifier(PlayerTopGlassCapsule())
        } else {
            moreOptionsMenu(size: size, standaloneGlass: true)
        }
    }

    private func moreOptionsMenu(size: CGFloat, standaloneGlass: Bool) -> some View {
        VideoStageMoreMenuButton(
            size: size,
            isFullscreen: isFullscreen,
            hasSentences: hasSentences,
            isMuted: isMuted,
            showSubtitles: showSubtitles,
            sentencePause: sentencePause,
            copy: copy,
            onToggleMute: onToggleMute,
            onToggleSubtitles: onToggleSubtitles,
            onToggleSentencePause: onToggleSentencePause,
            onOpenRawSubtitles: onOpenRawSubtitles,
            onOpenVideoInfo: onOpenVideoInfo,
            onMenuOpenChanged: onMenuOpenChanged
        )
        .frame(width: size, height: size)
        .contentShape(Circle())
        .modifier(ConditionalPlayerGlassCircle(enabled: standaloneGlass))
    }
}

/// UIKit-backed menu trigger so `willDisplayMenuFor` / `willEndFor` reliably pause and resume
/// player control auto-hide while the more-options menu is open during playback.
private struct VideoStageMoreMenuButton: UIViewRepresentable {
    let size: CGFloat
    let isFullscreen: Bool
    let hasSentences: Bool
    let isMuted: Bool
    let showSubtitles: Bool
    let sentencePause: Bool
    let copy: AppCopy

    let onToggleMute: () -> Void
    let onToggleSubtitles: () -> Void
    let onToggleSentencePause: () -> Void
    let onOpenRawSubtitles: () -> Void
    let onOpenVideoInfo: () -> Void
    let onMenuOpenChanged: (Bool) -> Void

    func makeUIView(context: Context) -> MenuTrackingButton {
        let button = MenuTrackingButton(type: .system)
        button.showsMenuAsPrimaryAction = true
        button.tintColor = .white
        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        button.setImage(UIImage(systemName: "ellipsis", withConfiguration: symbolConfig), for: .normal)
        button.onMenuOpenChanged = onMenuOpenChanged
        button.menu = buildMenu()
        return button
    }

    func updateUIView(_ uiView: MenuTrackingButton, context: Context) {
        uiView.onMenuOpenChanged = onMenuOpenChanged
        if !uiView.isMenuPresented {
            uiView.menu = buildMenu()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MenuTrackingButton, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }

    private func buildMenu() -> UIMenu {
        var primaryActions: [UIAction] = [
            UIAction(
                title: isMuted ? copy.unmute : copy.mute,
                image: UIImage(systemName: isMuted ? "speaker.wave.2.fill" : "speaker.slash.fill")
            ) { _ in
                onToggleMute()
            }
        ]

        if !isFullscreen {
            primaryActions.append(
                UIAction(
                    title: showSubtitles ? copy.hideSubtitles : copy.showSubtitles,
                    image: UIImage(systemName: showSubtitles ? "captions.bubble.fill" : "captions.bubble")
                ) { _ in
                    onToggleSubtitles()
                }
            )
        }

        if hasSentences {
            primaryActions.append(
                UIAction(
                    title: copy.sentencePause,
                    image: UIImage(systemName: "text.line.last.and.arrowtriangle.forward"),
                    state: sentencePause ? .on : .off
                ) { _ in
                    onToggleSentencePause()
                }
            )
        }

        let secondarySection = UIMenu(
            options: .displayInline,
            children: [
                UIAction(
                    title: copy.rawSubtitles,
                    image: UIImage(systemName: "captions.bubble")
                ) { _ in
                    onOpenRawSubtitles()
                },
                UIAction(
                    title: copy.videoInfo,
                    image: UIImage(systemName: "info.circle")
                ) { _ in
                    onOpenVideoInfo()
                }
            ]
        )

        return UIMenu(children: primaryActions + [secondarySection])
    }

    final class MenuTrackingButton: UIButton {
        var onMenuOpenChanged: ((Bool) -> Void)?
        private(set) var isMenuPresented = false

        override func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction,
            willDisplayMenuFor configuration: UIContextMenuConfiguration,
            animator: (any UIContextMenuInteractionAnimating)?
        ) {
            super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
            isMenuPresented = true
            onMenuOpenChanged?(true)
        }

        override func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction,
            willEndFor configuration: UIContextMenuConfiguration,
            animator: (any UIContextMenuInteractionAnimating)?
        ) {
            super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
            isMenuPresented = false
            onMenuOpenChanged?(false)
        }
    }
}

private struct PlayerGlassCircle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: Circle())
                .environment(\.colorScheme, .dark)
        } else {
            content
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
                .environment(\.colorScheme, .dark)
        }
    }
}

private struct ConditionalPlayerGlassCircle: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.modifier(PlayerGlassCircle())
        } else {
            content
        }
    }
}

private struct PlayerTopGlassCapsule: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: Capsule())
                .environment(\.colorScheme, .dark)
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
                .environment(\.colorScheme, .dark)
        }
    }
}

private struct PlayerCenterGlassCircle: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(
                    isEnabled
                        ? .clear.tint(.black.opacity(0.32)).interactive()
                        : .clear.tint(.black.opacity(0.22)),
                    in: Circle()
                )
                .environment(\.colorScheme, .dark)
        } else {
            content
                .background(.ultraThinMaterial, in: Circle())
                .background(Color.black.opacity(isEnabled ? 0.32 : 0.22), in: Circle())
                .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
                .environment(\.colorScheme, .dark)
        }
    }
}

/// Symmetric 3-button center transport controls: Prev Sentence, Play/Pause/Replay (dead center), Next Sentence.
struct VideoStageCenterControls: View {
    let isPlaying: Bool
    let isPlaybackEnded: Bool
    let hasSentences: Bool
    let canGoPrevSentence: Bool
    let canGoNextSentence: Bool
    let isFullscreen: Bool
    let brandColor: Color
    let copy: AppCopy

    let onPrevSentence: () -> Void
    let onTogglePlay: () -> Void
    let onNextSentence: () -> Void

    private var primaryIconName: String {
        if isPlaying { return "pause.fill" }
        return isPlaybackEnded ? "arrow.counterclockwise" : "play.fill"
    }

    private var primaryAccessibilityLabel: String {
        if isPlaying { return copy.pause }
        return isPlaybackEnded ? copy.replay : copy.play
    }

    var body: some View {
        let playSize: CGFloat = isFullscreen ? 76 : 64
        let secondarySize: CGFloat = isFullscreen ? 50 : 44
        let spacing: CGFloat = isFullscreen ? 48 : 36
        let playIconSize: CGFloat = isFullscreen ? 32 : 26
        let secondaryIconSize: CGFloat = isFullscreen ? 19 : 16

        HStack(spacing: spacing) {
            if hasSentences {
                secondaryButton(
                    icon: "backward.end.fill",
                    size: secondarySize,
                    iconSize: secondaryIconSize,
                    isEnabled: canGoPrevSentence,
                    label: copy.previousSentence,
                    action: onPrevSentence
                )
            }

            Button(action: onTogglePlay) {
                Image(systemName: primaryIconName)
                    .font(.system(size: playIconSize, weight: .semibold))
                    .foregroundStyle(.white)
                    .offset(x: (!isPlaying && !isPlaybackEnded) ? 2 : 0)
                    .frame(width: playSize, height: playSize)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .modifier(PlayerCenterGlassCircle(isEnabled: true))
            .accessibilityLabel(primaryAccessibilityLabel)

            if hasSentences {
                secondaryButton(
                    icon: "forward.end.fill",
                    size: secondarySize,
                    iconSize: secondaryIconSize,
                    isEnabled: canGoNextSentence,
                    label: copy.nextSentence,
                    action: onNextSentence
                )
            }
        }
    }

    private func secondaryButton(
        icon: String,
        size: CGFloat,
        iconSize: CGFloat,
        isEnabled: Bool,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(.white.opacity(isEnabled ? 0.96 : 0.35))
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .modifier(PlayerCenterGlassCircle(isEnabled: isEnabled))
        .accessibilityLabel(label)
    }
}

struct VideoTimeLabel: View {
    let playbackTime: PlaybackTimeState
    let durationSec: Double
    var isFullscreen: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Text(CaptionPlayback.formatTime(Int(max(0, playbackTime.currentTimeSec) * 1000)))
                .foregroundStyle(.white.opacity(0.95))
            Text("/")
                .foregroundStyle(.white.opacity(0.45))
            Text(CaptionPlayback.formatTime(Int(max(0, durationSec) * 1000)))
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

/// Floating closed-caption overlay shown during fullscreen playback.
/// Reads `playbackTime` locally so 10Hz ticks only re-render the caption pill.
struct FullscreenSubtitleOverlay: View {
    let playbackTime: PlaybackTimeState
    let sentences: [Sentence]
    let leadingInset: CGFloat
    let trailingInset: CGFloat
    let isRegularWidth: Bool

    var body: some View {
        let text = CaptionPlayback.activeSubtitleText(in: sentences, at: playbackTime.currentTimeSec)
        Group {
            if let text {
                Text(text)
                    .font(.system(size: isRegularWidth ? 20 : 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(.black.opacity(0.68))
                    )
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                    .frame(maxWidth: isRegularWidth ? 680 : 520)
                    .padding(.leading, max(16, leadingInset + 12))
                    .padding(.trailing, max(16, trailingInset + 12))
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.14), value: text)
        .allowsHitTesting(false)
    }
}
