// Top bar and audio-only artwork chrome: ios/Ear/Views/Player/VideoStageChromeViews.swift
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
    let isBoosted2x: Bool
    let maskAll: Bool
    let playbackTime: PlaybackTimeState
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
    let showSubtitles: Bool
    let theme: EarTheme
    let copy: AppCopy

    let onBack: () -> Void
    let onTogglePlay: () -> Void
    let onSeek: (Double) -> Void
    let onSeekBy: (Double) -> Void
    let onSetSpeedBoost: (Bool) -> Void
    let onToggleMute: () -> Void
    let onTogglePiP: () -> Void
    let onFullscreen: () -> Void
    let onToggleLayout: () -> Void
    let onToggleSubtitles: () -> Void
    let onChangeSentenceLength: (SentenceLengthMode) -> Void
    let onToggleBlocker: (Bool) -> Void
    let onCommitBlockerRect: (SubtitleBlockerRect) -> Void
    let onOpenRawSubtitles: () -> Void
    let onOpenVideoInfo: () -> Void
    let pullDown: PlayerPullDownState

    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var seekBurst: SeekBurstFeedback?
    @State private var seekBurstTask: Task<Void, Never>?
    @State private var blockerFocused = false
    @State private var blockerIntensity = SubtitleBlockerIntensity.load()
    @State private var pullDownActive = false
    @State private var pullDownRejected = false
    @State private var seekBarFrame: CGRect = .zero

    private var isAudioOnly: Bool { item?.isAudioOnly ?? false }
    private var isCompactStage: Bool { PlayerStageHeightMath.isCompactControls(videoHeight: stageSize.height) }
    private var showOverlay: Bool { !blockerFocused && !isBoosted2x && controlsVisible }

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
                    videoGravity: .resizeAspect,
                    allowsPiP: !isAudioOnly,
                    pipController: pipController
                )
                .padding(.top, bleedTop)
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
                VideoStageAudioArtworkView(
                    thumbURL: thumbURL,
                    remoteThumbnailURL: item?.thumbnailUrl,
                    audioBadgeText: copy.audioBadge
                )
                .allowsHitTesting(false)
            }

            VideoStageGestureLayer(
                enabled: !blockerFocused && mediaURL != nil,
                onSingleTap: handleStageTap,
                onDoubleTap: handleDoubleTap,
                onLongPressChanged: handleLongPressChanged
            )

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

            VideoStageFeedbackOverlay(
                seekBurst: seekBurst,
                isBoosted2x: isBoosted2x,
                hudFeedback: nil,
                topInset: bleedTop,
                brandColor: theme.brand,
                speedBoostLabel: copy.speedBoost2x
            )

            if showOverlay && mediaURL != nil {
                let buttonSize: CGFloat = isCompactStage ? 42 : 54
                Button {
                    onTogglePlay()
                    bumpAutoHide()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font((isCompactStage ? Font.headline : Font.title2).weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: buttonSize, height: buttonSize)
                        .background(theme.brand, in: Circle())
                        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
                }
                .accessibilityLabel(isPlaying ? copy.pause : copy.play)
                .padding(.top, bleedTop)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }

            VStack(spacing: 0) {
                if showOverlay {
                    VideoStageTopBar(
                        title: item?.title ?? copy.videoInfo,
                        topInset: bleedTop,
                        isCompactStage: isCompactStage,
                        showLayoutToggle: showLayoutToggle,
                        layoutMode: layoutMode,
                        sentenceLength: sentenceLength,
                        copy: copy,
                        onBack: onBack,
                        onToggleLayout: {
                            onToggleLayout()
                            bumpAutoHide()
                        },
                        onChangeSentenceLength: onChangeSentenceLength,
                        onOpenRawSubtitles: onOpenRawSubtitles,
                        onOpenVideoInfo: onOpenVideoInfo
                    )
                    .transition(.opacity)
                }

                Spacer(minLength: 0)

                if showOverlay {
                    bottomControlsBar
                        .transition(.opacity)
                } else {
                    CollapsedProgressHairline(
                        playbackTime: playbackTime,
                        durationSec: durationSec,
                        sentences: sentences,
                        brandColor: theme.brand
                    )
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
            seekBurstTask?.cancel()
            if isBoosted2x {
                onSetSpeedBoost(false)
            }
        }
    }

    private var bottomControlsBar: some View {
        VStack(spacing: isCompactStage ? 3 : 6) {
            VideoSeekBar(
                playbackTime: playbackTime,
                durationSec: durationSec,
                sentences: sentences,
                showSentencePreview: !maskAll,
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
                VideoTimeLabel(playbackTime: playbackTime, durationSec: durationSec)

                Spacer(minLength: 0)

                Button {
                    onToggleSubtitles()
                    bumpAutoHide()
                } label: {
                    Image(systemName: showSubtitles ? "captions.bubble.fill" : "captions.bubble")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(showSubtitles ? theme.brand : .white.opacity(0.9))
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(showSubtitles ? 0.18 : 0.08), in: RoundedRectangle(cornerRadius: 7))
                }
                .accessibilityLabel(showSubtitles ? copy.hideSubtitles : copy.showSubtitles)

                if !isAudioOnly && !isCompactStage {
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

                if !isAudioOnly && !isCompactStage && mediaURL != nil && pipController.isSupported {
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
        .padding(.top, isCompactStage ? 10 : 18)
        .padding(.bottom, isCompactStage ? 5 : 8)
        .background {
            LinearGradient(
                colors: [.clear, .black.opacity(0.5), .black.opacity(0.84)],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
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
        controlsVisible.toggle()
        if controlsVisible && isPlaying {
            scheduleAutoHide()
        } else {
            hideTask?.cancel()
        }
    }

    private func handleDoubleTap(_ zone: DoubleTapSeekZone) {
        switch zone {
        case .backward:
            triggerSeekBurst(isForward: false)
        case .forward:
            triggerSeekBurst(isForward: true)
        case .center:
            onTogglePlay()
            bumpAutoHide()
        }
    }

    private func triggerSeekBurst(isForward: Bool) {
        let delta = isForward ? PlayerGestureMath.seekDeltaSeconds : -PlayerGestureMath.seekDeltaSeconds
        onSeekBy(delta)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        let step = Int(PlayerGestureMath.seekDeltaSeconds)
        if let existing = seekBurst, existing.isForward == isForward {
            seekBurst = SeekBurstFeedback(
                isForward: isForward,
                totalSeconds: existing.totalSeconds + step,
                pulseId: existing.pulseId + 1
            )
        } else {
            seekBurst = SeekBurstFeedback(isForward: isForward, totalSeconds: step, pulseId: 1)
        }

        seekBurstTask?.cancel()
        seekBurstTask = Task {
            try? await Task.sleep(for: .milliseconds(720))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                seekBurst = nil
            }
        }
    }

    private func handleLongPressChanged(_ active: Bool) {
        if active {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        onSetSpeedBoost(active)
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

private struct VideoTimeLabel: View {
    let playbackTime: PlaybackTimeState
    let durationSec: Double

    var body: some View {
        HStack(spacing: 4) {
            Text(CaptionSegmentation.formatTime(Int(max(0, playbackTime.currentTimeSec) * 1000)))
                .foregroundStyle(.white.opacity(0.95))
            Text("/")
                .foregroundStyle(.white.opacity(0.45))
            Text(CaptionSegmentation.formatTime(Int(max(0, durationSec) * 1000)))
                .foregroundStyle(.white.opacity(0.7))
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .monospacedDigit()
    }
}

private struct CollapsedProgressHairline: View {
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
