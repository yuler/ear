import AVFoundation
import SwiftUI
import UIKit

struct VideoStageView: View {
    let player: AVPlayer
    let item: MirrorItemView?
    let mediaURL: URL?
    let thumbURL: URL?
    let mediaLoadFailed: Bool
    let isPlaying: Bool
    let isMuted: Bool
    let currentTimeSec: Double
    let durationSec: Double
    let sentences: [Sentence]
    let sentenceLength: SentenceLengthMode
    let blockerEnabled: Bool
    let blockerRect: SubtitleBlockerRect
    let stageSize: CGSize
    let topSafeArea: CGFloat
    let pipController: PlayerPiPController
    let showLayoutToggle: Bool
    let layoutMode: PlayerLayoutMode
    let theme: EarTheme
    let copy: AppCopy

    let onBack: () -> Void
    let onTogglePlay: () -> Void
    let onSeek: (Double) -> Void
    let onToggleMute: () -> Void
    let onTogglePiP: () -> Void
    let onFullscreen: () -> Void
    let onToggleLayout: () -> Void
    let onChangeSentenceLength: (SentenceLengthMode) -> Void
    let onToggleBlocker: (Bool) -> Void
    let onCommitBlockerRect: (SubtitleBlockerRect) -> Void
    let onOpenRawSubtitles: () -> Void
    let onOpenVideoInfo: () -> Void
    let pullDown: PlayerPullDownState

    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var blockerFocused = false
    @State private var blockerIntensity = SubtitleBlockerIntensity.load()
    @State private var pullDownActive = false
    @State private var pullDownRejected = false
    @State private var seekBarFrame: CGRect = .zero

    private var isAudioOnly: Bool { item?.isAudioOnly ?? false }
    private var showOverlay: Bool { !blockerFocused && (!isPlaying || controlsVisible) }

    var body: some View {
        let width = max(1, stageSize.width)
        let height = max(1, stageSize.height)
        let bleedTop = max(0, topSafeArea)
        let visualHeight = height + bleedTop

        ZStack {
            Color.black

            if mediaURL != nil {
                InlineAVPlayerLayerView(
                    player: player,
                    videoGravity: .resizeAspectFill,
                    allowsPiP: !isAudioOnly,
                    pipController: pipController
                )
            } else if mediaLoadFailed {
                ContentUnavailableView(copy.mediaUnavailable, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.white)
                    .padding(.top, bleedTop)
            } else {
                ProgressView()
                    .tint(.white)
                    .padding(.top, bleedTop)
            }

            if isAudioOnly {
                audioArtworkLayer
                    .allowsHitTesting(false)
            }

            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    handleStageTap()
                }

            if !isAudioOnly && blockerEnabled {
                SubtitleBlockerOverlay(
                    player: player,
                    committedRect: blockerRect,
                    isFocused: $blockerFocused,
                    intensity: $blockerIntensity,
                    overlayTopInset: bleedTop,
                    brandColor: theme.brand,
                    copy: copy,
                    onCommitRect: onCommitBlockerRect,
                    onCommitIntensity: { val in
                        blockerIntensity = SubtitleBlockerIntensity.save(val)
                    },
                    onReset: {
                        blockerIntensity = SubtitleBlockerIntensity.save(SubtitleBlockerIntensity.defaultValue)
                        onCommitBlockerRect(.defaultRect)
                    },
                    onClose: {
                        blockerFocused = false
                        onToggleBlocker(false)
                    }
                )
                .padding(.top, bleedTop)
                .zIndex(blockerFocused ? 20 : 0)
            }

            if showOverlay && mediaURL != nil {
                Button {
                    onTogglePlay()
                    bumpAutoHide()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 54, height: 54)
                        .background(theme.brand, in: Circle())
                        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
                }
                .accessibilityLabel(isPlaying ? copy.pause : copy.play)
                .padding(.top, bleedTop)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }

            VStack(spacing: 0) {
                if showOverlay {
                    topBar(topInset: bleedTop)
                        .transition(.opacity)
                }

                Spacer(minLength: 0)

                if showOverlay {
                    bottomControlsBar
                        .transition(.opacity)
                } else {
                    collapsedProgressHairline
                        .transition(.opacity)
                }
            }
        }
        .frame(width: width, height: visualHeight)
        .clipped()
        .frame(width: width, height: height, alignment: .bottom)
        .gesture(
            pullDownDismissGesture,
            including: blockerFocused ? .subviews : .all
        )
        .animation(.easeOut(duration: 0.2), value: showOverlay)
        .onChange(of: isPlaying) { _, playing in
            if playing {
                scheduleAutoHide()
            } else {
                hideTask?.cancel()
                controlsVisible = true
            }
        }
        .onChange(of: blockerEnabled) { _, enabled in
            if !enabled {
                blockerFocused = false
            }
        }
        .onDisappear {
            hideTask?.cancel()
        }
    }

    @ViewBuilder
    private var audioArtworkLayer: some View {
        ZStack(alignment: .bottomLeading) {
            if let thumbURL, let uiImage = UIImage(contentsOfFile: thumbURL.path) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else if let raw = item?.thumbnailUrl, let remote = URL(string: raw), !raw.isEmpty {
                AsyncImage(url: remote) { phase in
                    if case .success(let image) = phase {
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                    } else {
                        audioPlaceholder
                    }
                }
            } else {
                audioPlaceholder
            }

            HStack(spacing: 5) {
                Image(systemName: "headphones")
                    .font(.caption2.weight(.semibold))
                Text(copy.audioBadge)
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.black.opacity(0.55), in: Capsule())
            .padding(10)
        }
    }

    private var audioPlaceholder: some View {
        Image(systemName: "headphones")
            .font(.system(size: 40, weight: .light))
            .foregroundStyle(.white.opacity(0.35))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func topBar(topInset: CGFloat) -> some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 0.75))
                    .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
                    .environment(\.colorScheme, .dark)
            }
            .accessibilityLabel(copy.back)

            Text(item?.title ?? copy.videoInfo)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            trailingNavControls
        }
        .padding(.horizontal, 12)
        .padding(.top, topInset + 8)
        .padding(.bottom, 16)
        .background {
            LinearGradient(
                colors: [.black.opacity(0.72), .black.opacity(0.28), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var trailingNavControls: some View {
        if showLayoutToggle {
            HStack(spacing: 2) {
                Button {
                    onToggleLayout()
                    bumpAutoHide()
                } label: {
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
            moreOptionsMenu(size: 36, chrome: true)
        }
    }

    private func moreOptionsMenu(size: CGFloat, chrome: Bool) -> some View {
        Menu {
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

    private var bottomControlsBar: some View {
        VStack(spacing: 6) {
            VideoSeekBar(
                currentTimeSec: currentTimeSec,
                durationSec: durationSec,
                sentences: sentences,
                brandColor: theme.brand,
                onSeek: { sec in
                    onSeek(sec)
                    bumpAutoHide()
                }
            )
            .background {
                GeometryReader { geo in
                    let frame = geo.frame(in: .global)
                    Color.clear
                        .onAppear { seekBarFrame = frame }
                        .onChange(of: frame) { _, newFrame in
                            seekBarFrame = newFrame
                        }
                        .onDisappear { seekBarFrame = .zero }
                }
            }

            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Text(CaptionSegmentation.formatTime(Int(max(0, currentTimeSec) * 1000)))
                        .foregroundStyle(.white.opacity(0.95))
                    Text("/")
                        .foregroundStyle(.white.opacity(0.45))
                    Text(CaptionSegmentation.formatTime(Int(max(0, durationSec) * 1000)))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .monospacedDigit()

                Spacer(minLength: 0)

                if !isAudioOnly {
                    Button {
                        if blockerEnabled {
                            blockerFocused = false
                            onToggleBlocker(false)
                            bumpAutoHide()
                        } else {
                            onToggleBlocker(true)
                            blockerFocused = true
                            hideTask?.cancel()
                        }
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Image(systemName: blockerEnabled ? "rectangle.bottomhalf.inset.filled" : "rectangle.dashed")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(blockerEnabled ? theme.brand : .white.opacity(0.9))
                            .frame(width: 28, height: 28)
                            .background(.white.opacity(blockerEnabled ? 0.18 : 0.08), in: RoundedRectangle(cornerRadius: 7))
                    }
                    .accessibilityLabel(copy.subtitleBlocker)
                }

                Button {
                    onToggleMute()
                    bumpAutoHide()
                } label: {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(isMuted ? theme.brand : .white.opacity(0.9))
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(isMuted ? 0.18 : 0.08), in: RoundedRectangle(cornerRadius: 7))
                }
                .accessibilityLabel(isMuted ? copy.unmute : copy.mute)

                if !isAudioOnly && mediaURL != nil && pipController.isSupported {
                    Button {
                        onTogglePiP()
                        bumpAutoHide()
                    } label: {
                        Image(systemName: pipController.isActive ? "pip.exit" : "pip.enter")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(pipController.isActive ? theme.brand : .white.opacity(0.9))
                            .frame(width: 28, height: 28)
                            .background(.white.opacity(pipController.isActive ? 0.18 : 0.08), in: RoundedRectangle(cornerRadius: 7))
                    }
                    .disabled(!pipController.isPossible && !pipController.isActive)
                    .opacity((pipController.isPossible || pipController.isActive) ? 1 : 0.45)
                    .accessibilityLabel(copy.pictureInPicture)
                }

                if !isAudioOnly && mediaURL != nil {
                    Button {
                        onFullscreen()
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 28, height: 28)
                            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                    }
                    .accessibilityLabel(copy.fullscreen)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 20)
        .padding(.bottom, 8)
        .background {
            LinearGradient(
                colors: [.clear, .black.opacity(0.5), .black.opacity(0.84)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }

    private var collapsedProgressHairline: some View {
        GeometryReader { geo in
            let dur = max(0.1, durationSec)
            let ratio = min(1, max(0, currentTimeSec / dur))
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.22))
                Rectangle()
                    .fill(theme.brand)
                    .frame(width: geo.size.width * ratio)
                ForEach(sentences) { s in
                    let frac = min(1, max(0, (Double(s.startMs) / 1000.0) / dur))
                    Rectangle()
                        .fill(.black.opacity(0.45))
                        .frame(width: 1)
                        .offset(x: geo.size.width * frac)
                }
            }
        }
        .frame(height: 3)
        .allowsHitTesting(false)
    }

    private var pullDownDismissGesture: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .global)
            .onChanged { value in
                if !pullDownActive && !pullDownRejected {
                    guard PlayerPullDownDismissMath.shouldAcceptStart(
                            location: value.startLocation,
                            excluding: [seekBarFrame]
                          ),
                          PlayerPullDownDismissMath.isVerticalPullDown(translation: value.translation) else {
                        pullDownRejected = true
                        return
                    }
                    pullDownActive = true
                }
                guard pullDownActive else { return }
                pullDown.handleChanged(value.translation.height)
            }
            .onEnded { value in
                defer {
                    pullDownActive = false
                    pullDownRejected = false
                }
                guard pullDownActive else { return }
                pullDown.handleEnded(
                    translationY: value.translation.height,
                    predictedY: value.predictedEndTranslation.height,
                    onDismiss: onBack
                )
            }
    }

    private func handleStageTap() {
        if isPlaying {
            controlsVisible.toggle()
            if controlsVisible {
                scheduleAutoHide()
            } else {
                hideTask?.cancel()
            }
        } else {
            onTogglePlay()
        }
    }

    private func bumpAutoHide() {
        if isPlaying {
            controlsVisible = true
            scheduleAutoHide()
        }
    }

    private func scheduleAutoHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if isPlaying {
                    controlsVisible = false
                }
            }
        }
    }
}

private struct VideoSeekBar: View {
    let currentTimeSec: Double
    let durationSec: Double
    let sentences: [Sentence]
    let brandColor: Color
    let onSeek: (Double) -> Void

    @State private var isDragging = false
    @State private var dragRatio: Double = 0

    var body: some View {
        GeometryReader { geo in
            let dur = max(0.1, durationSec)
            let liveRatio = min(1, max(0, currentTimeSec / dur))
            let ratio = isDragging ? dragRatio : liveRatio
            let width = max(1, geo.size.width)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.28))
                    .frame(height: isDragging ? 5 : 3)

                Capsule()
                    .fill(brandColor)
                    .frame(width: width * ratio, height: isDragging ? 5 : 3)

                ForEach(sentences) { s in
                    let frac = min(1, max(0, (Double(s.startMs) / 1000.0) / dur))
                    Rectangle()
                        .fill(.black.opacity(0.55))
                        .frame(width: 1, height: isDragging ? 5 : 3)
                        .offset(x: width * frac)
                }

                Circle()
                    .fill(brandColor)
                    .overlay(Circle().stroke(.white.opacity(0.9), lineWidth: 1.5))
                    .frame(width: isDragging ? 14 : 11, height: isDragging ? 14 : 11)
                    .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                    .offset(x: max(0, min(width - 11, width * ratio - 5.5)))
            }
            .frame(height: 18)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        let r = min(1, max(0, Double(value.location.x / width)))
                        dragRatio = r
                        onSeek(r * dur)
                    }
                    .onEnded { value in
                        let r = min(1, max(0, Double(value.location.x / width)))
                        isDragging = false
                        onSeek(r * dur)
                    }
            )
        }
        .frame(height: 18)
    }
}
