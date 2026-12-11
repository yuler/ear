// Top bar & center chrome: VideoStageChromeViews.swift. Bottom bar: VideoStageBottomBar.swift.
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
    let sentencePause: Bool
    let rate: PlaybackRate
    let playbackTime: PlaybackTimeState
    let durationSec: Double
    let sentences: [Sentence]
    let sentenceLength: SentenceLengthMode
    let blockerEnabled: Bool
    let blockerRect: SubtitleBlockerRect
    let stageSize: CGSize
    let safeAreaInsets: EdgeInsets
    let isFullscreen: Bool
    let isRegularWidth: Bool
    let pipController: PlayerPiPController
    let showLayoutToggle: Bool
    let layoutMode: PlayerLayoutMode
    let showSubtitles: Bool
    var morphProgress: CGFloat = 0
    var chromeOpacity: Double = 1
    let theme: EarTheme
    let copy: AppCopy

    let onBack: () -> Void
    let onTogglePlay: () -> Void
    let onPrevSentence: () -> Void
    let onNextSentence: () -> Void
    let onToggleMask: () -> Void
    let onToggleSentencePause: () -> Void
    let onCycleRate: () -> Void
    let onSeek: (Double) -> Void
    let onSeekBy: (Double) -> Void
    let onSetSpeedBoost: (Bool) -> Void
    let onToggleMute: () -> Void
    let onTogglePiP: () -> Void
    let onToggleFullscreen: () -> Void
    let onToggleLayout: () -> Void
    let onToggleSubtitles: () -> Void
    let onChangeSentenceLength: (SentenceLengthMode) -> Void
    let onToggleBlocker: (Bool) -> Void
    let onCommitBlockerRect: (SubtitleBlockerRect) -> Void
    let onOpenRawSubtitles: () -> Void
    let onOpenVideoInfo: () -> Void

    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var seekBurst: SeekBurstFeedback?
    @State private var seekBurstTask: Task<Void, Never>?
    @State private var blockerFocused = false
    @State private var blockerIntensity = SubtitleBlockerIntensity.load()
    @State private var seekBarFrame: CGRect = .zero
    @State private var topBarFrame: CGRect = .zero
    @State private var bottomBarFrame: CGRect = .zero
    @State private var isScrubbing = false

    // Fullscreen brightness/volume vertical pan state
    @State private var verticalControlStartLevel: Float = 0.5
    @State private var hudFeedback: FullscreenHUDFeedback?
    @State private var hudHideTask: Task<Void, Never>?
    @State private var volumeBridge = SystemVolumeBridge()

    private var isAudioOnly: Bool { item?.isAudioOnly ?? false }
    private var hasSentences: Bool { !sentences.isEmpty }
    private var visibleVideoHeight: CGFloat {
        isFullscreen ? stageSize.height : max(0, stageSize.height - max(0, safeAreaInsets.top))
    }
    private var isCompactStage: Bool {
        !isFullscreen && PlayerStageHeightMath.isCompactControls(videoHeight: visibleVideoHeight)
    }
    private var showOverlay: Bool { !blockerFocused && !isBoosted2x && controlsVisible }

    var body: some View {
        let width = max(1, stageSize.width)
        let height = max(1, stageSize.height)
        let topInset = isFullscreen ? max(12, safeAreaInsets.top) : max(0, safeAreaInsets.top)
        let bottomInset = isFullscreen
            ? max(12, safeAreaInsets.bottom)
            : (showSubtitles ? 0 : max(0, safeAreaInsets.bottom))
        let leadingInset = safeAreaInsets.leading
        let trailingInset = safeAreaInsets.trailing
        let insetScale: CGFloat = morphProgress > 0.001 ? max(0, 1.0 - morphProgress * 1.6) : 1.0
        let mediaTopPad: CGFloat = isFullscreen ? 0 : max(0, safeAreaInsets.top) * insetScale
        let mediaLeadingPad: CGFloat = isFullscreen ? 0 : leadingInset * insetScale
        let mediaTrailingPad: CGFloat = isFullscreen ? 0 : trailingInset * insetScale
        let mediaGravity: AVLayerVideoGravity = morphProgress > 0.45 ? .resizeAspectFill : .resizeAspect

        ZStack {
            Color.black

            HiddenSystemVolumeView(bridge: volumeBridge)
                .frame(width: 44, height: 44)
                .opacity(0.015)
                .offset(x: -1000, y: -1000)
                .allowsHitTesting(false)

            if mediaURL != nil {
                InlineAVPlayerLayerView(
                    player: player,
                    videoGravity: mediaGravity,
                    allowsPiP: !isAudioOnly,
                    pipController: pipController,
                    pipSurface: isFullscreen ? .fullscreen : .inlineStage
                )
                .allowsHitTesting(false)
                .padding(.top, mediaTopPad)
                .padding(.leading, mediaLeadingPad)
                .padding(.trailing, mediaTrailingPad)
            } else if mediaLoadFailed {
                ContentUnavailableView(copy.mediaUnavailable, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.white)
                    .padding(.top, isFullscreen ? 0 : max(0, safeAreaInsets.top))
            } else {
                ProgressView()
                    .tint(.white)
                    .padding(.top, isFullscreen ? 0 : max(0, safeAreaInsets.top))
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
                verticalPanEnabled: true,
                excludedPanFrame: showOverlay ? seekBarFrame : .zero,
                excludedTouchFrames: showOverlay ? [topBarFrame, bottomBarFrame] : [],
                onSingleTap: handleStageTap,
                onDoubleTap: handleDoubleTap,
                onLongPressChanged: handleLongPressChanged,
                onVerticalPanBegan: handleFullscreenVerticalPanBegan,
                onVerticalPanChanged: handleFullscreenVerticalPanChanged,
                onVerticalPanEnded: handleFullscreenVerticalPanEnded
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())

            if !isAudioOnly && blockerEnabled {
                SubtitleBlockerOverlay(
                    player: player,
                    committedRect: blockerRect,
                    isFocused: $blockerFocused,
                    intensity: $blockerIntensity,
                    overlayTopInset: isFullscreen ? safeAreaInsets.top : max(0, safeAreaInsets.top),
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
                .padding(.top, isFullscreen ? 0 : max(0, safeAreaInsets.top))
                .zIndex(blockerFocused ? 20 : 0)
            }

            VideoStageFeedbackOverlay(
                seekBurst: seekBurst,
                isBoosted2x: isBoosted2x,
                hudFeedback: hudFeedback,
                topInset: isFullscreen ? safeAreaInsets.top : max(0, safeAreaInsets.top),
                brandColor: theme.brand,
                speedBoostLabel: copy.speedBoost2x
            )

            if showOverlay && mediaURL != nil && !isCompactStage {
                VideoStageCenterControls(
                    isPlaying: isPlaying,
                    hasSentences: hasSentences,
                    isFullscreen: isFullscreen,
                    brandColor: theme.brand,
                    copy: copy,
                    onPrevSentence: {
                        onPrevSentence()
                        bumpAutoHide()
                    },
                    onTogglePlay: {
                        onTogglePlay()
                        bumpAutoHide()
                    },
                    onNextSentence: {
                        onNextSentence()
                        bumpAutoHide()
                    }
                )
                .padding(.top, isFullscreen ? 0 : max(0, safeAreaInsets.top))
                .opacity(chromeOpacity)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }

            VStack(spacing: 0) {
                if showOverlay {
                    VideoStageTopBar(
                        title: item?.title ?? copy.videoInfo,
                        topInset: topInset,
                        leadingInset: leadingInset,
                        trailingInset: trailingInset,
                        isFullscreen: isFullscreen,
                        isAudioOnly: isAudioOnly,
                        hasMedia: mediaURL != nil,
                        hasSentences: hasSentences,
                        isMuted: isMuted,
                        showSubtitles: showSubtitles,
                        sentencePause: sentencePause,
                        pipSupported: pipController.isSupported,
                        pipPossible: pipController.isPossible,
                        pipActive: pipController.isActive,
                        showLayoutToggle: showLayoutToggle,
                        layoutMode: layoutMode,
                        sentenceLength: sentenceLength,
                        copy: copy,
                        onBack: isFullscreen ? onToggleFullscreen : onBack,
                        onToggleMute: {
                            onToggleMute()
                            bumpAutoHide()
                        },
                        onTogglePiP: {
                            onTogglePiP()
                            bumpAutoHide()
                        },
                        onToggleSubtitles: {
                            onToggleSubtitles()
                            bumpAutoHide()
                        },
                        onToggleSentencePause: {
                            onToggleSentencePause()
                            bumpAutoHide()
                        },
                        onToggleLayout: {
                            onToggleLayout()
                            bumpAutoHide()
                        },
                        onChangeSentenceLength: onChangeSentenceLength,
                        onOpenRawSubtitles: onOpenRawSubtitles,
                        onOpenVideoInfo: onOpenVideoInfo,
                        onBarInteraction: { bumpAutoHide() },
                        onMenuTap: {
                            hideTask?.cancel()
                            controlsVisible = true
                        }
                    )
                    .background {
                        GeometryReader { geo in
                            let frame = geo.frame(in: .named("videoStageLocal"))
                            Color.clear
                                .onAppear { topBarFrame = frame }
                                .onChange(of: frame) { _, newFrame in topBarFrame = newFrame }
                                .onDisappear { topBarFrame = .zero }
                        }
                    }
                    .transition(.opacity)
                }

                Spacer(minLength: 0)

                if showOverlay {
                    VideoStageBottomBar(
                        playbackTime: playbackTime,
                        durationSec: durationSec,
                        sentences: sentences,
                        rate: rate,
                        maskAll: maskAll,
                        showSubtitles: showSubtitles,
                        blockerEnabled: blockerEnabled,
                        isAudioOnly: isAudioOnly,
                        hasMedia: mediaURL != nil,
                        isFullscreen: isFullscreen,
                        isCompactStage: isCompactStage,
                        bottomInset: bottomInset,
                        leadingInset: leadingInset,
                        trailingInset: trailingInset,
                        brandColor: theme.brand,
                        copy: copy,
                        seekBarFrame: $seekBarFrame,
                        onSeek: { sec in
                            onSeek(sec)
                            if !isScrubbing {
                                bumpAutoHide()
                            }
                        },
                        onScrubbingChanged: { scrubbing in
                            isScrubbing = scrubbing
                            if scrubbing {
                                hideTask?.cancel()
                                controlsVisible = true
                            } else {
                                bumpAutoHide()
                            }
                        },
                        onBarInteraction: { bumpAutoHide() },
                        onCycleRate: {
                            onCycleRate()
                            bumpAutoHide()
                        },
                        onToggleMask: {
                            onToggleMask()
                            bumpAutoHide()
                        },
                        onToggleBlockerTap: {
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
                        },
                        onToggleFullscreen: onToggleFullscreen
                    )
                    .background {
                        GeometryReader { geo in
                            let frame = geo.frame(in: .named("videoStageLocal"))
                            Color.clear
                                .onAppear { bottomBarFrame = frame }
                                .onChange(of: frame) { _, newFrame in bottomBarFrame = newFrame }
                                .onDisappear { bottomBarFrame = .zero }
                        }
                    }
                    .transition(.opacity)
                } else if !isFullscreen {
                    CollapsedProgressHairline(
                        playbackTime: playbackTime,
                        durationSec: durationSec,
                        sentences: sentences,
                        brandColor: theme.brand
                    )
                    .padding(.bottom, bottomInset)
                    .transition(.opacity)
                }
            }
            .opacity(chromeOpacity)
        }
        .frame(width: width, height: height)
        .clipped()
        .coordinateSpace(name: "videoStageLocal")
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
        .onChange(of: isFullscreen) { _, entering in
            hudFeedback = nil
            if entering && isPlaying {
                scheduleAutoHide()
            }
        }
        .onDisappear {
            hideTask?.cancel()
            seekBurstTask?.cancel()
            hudHideTask?.cancel()
            if isBoosted2x {
                onSetSpeedBoost(false)
            }
        }
    }

    private func handleFullscreenVerticalPanBegan(_ side: FullscreenVerticalControlSide) {
        switch side {
        case .brightness:
            verticalControlStartLevel = FullscreenDeviceController.currentScreenBrightness()
        case .volume:
            verticalControlStartLevel = volumeBridge.currentVolume()
        }
    }

    private func handleFullscreenVerticalPanChanged(_ side: FullscreenVerticalControlSide, translationY: CGFloat) {
        let nextLevel = PlayerGestureMath.adjustedLevel(
            startLevel: verticalControlStartLevel,
            translationY: translationY
        )
        switch side {
        case .brightness:
            FullscreenDeviceController.setScreenBrightness(nextLevel)
        case .volume:
            volumeBridge.setVolume(nextLevel)
        }
        hudFeedback = FullscreenHUDFeedback(side: side, level: nextLevel)
        hudHideTask?.cancel()
    }

    private func handleFullscreenVerticalPanEnded() {
        hudHideTask?.cancel()
        hudHideTask = Task {
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                hudFeedback = nil
            }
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

    private func handleDoubleTap(_ zone: DoubleTapSeekZone, location: CGPoint) {
        switch zone {
        case .backward:
            triggerSeekBurst(isForward: false, tapLocation: location)
        case .forward:
            triggerSeekBurst(isForward: true, tapLocation: location)
        case .center:
            onTogglePlay()
            bumpAutoHide()
        }
    }

    private func triggerSeekBurst(isForward: Bool, tapLocation: CGPoint) {
        let delta = isForward ? PlayerGestureMath.seekDeltaSeconds : -PlayerGestureMath.seekDeltaSeconds
        onSeekBy(delta)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        let step = Int(PlayerGestureMath.seekDeltaSeconds)
        if let existing = seekBurst, existing.isForward == isForward {
            seekBurst = SeekBurstFeedback(
                isForward: isForward,
                totalSeconds: existing.totalSeconds + step,
                pulseId: existing.pulseId + 1,
                tapLocation: tapLocation
            )
        } else {
            seekBurst = SeekBurstFeedback(
                isForward: isForward,
                totalSeconds: step,
                pulseId: 1,
                tapLocation: tapLocation
            )
        }

        seekBurstTask?.cancel()
        seekBurstTask = Task {
            try? await Task.sleep(for: .milliseconds(780))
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
        controlsVisible = true
        if isPlaying && !isScrubbing {
            scheduleAutoHide()
        } else {
            hideTask?.cancel()
        }
    }

    private func scheduleAutoHide() {
        hideTask?.cancel()
        guard !isScrubbing else { return }
        hideTask = Task {
            try? await Task.sleep(for: .seconds(isFullscreen ? 3.0 : 2.6))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if isPlaying && !isScrubbing {
                    controlsVisible = false
                }
            }
        }
    }
}
