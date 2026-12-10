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
    let theme: EarTheme
    let copy: AppCopy

    let onBack: () -> Void
    let onTogglePlay: () -> Void
    let onPrevSentence: () -> Void
    let onRepeatCurrent: () -> Void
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

    // Fullscreen brightness/volume vertical drag state
    @State private var verticalControlSide: FullscreenVerticalControlSide?
    @State private var verticalControlStartLevel: Float = 0.5
    @State private var verticalControlRejected = false
    @State private var hudFeedback: FullscreenHUDFeedback?
    @State private var hudHideTask: Task<Void, Never>?
    @State private var volumeBridge = SystemVolumeBridge()

    private var isAudioOnly: Bool { item?.isAudioOnly ?? false }
    private var hasSentences: Bool { !sentences.isEmpty }
    private var isCompactStage: Bool { !isFullscreen && PlayerStageHeightMath.isCompactControls(videoHeight: stageSize.height) }
    private var showOverlay: Bool { !blockerFocused && !isBoosted2x && controlsVisible }

    var body: some View {
        let width = max(1, stageSize.width)
        let height = max(1, stageSize.height)
        let topInset = isFullscreen ? max(12, safeAreaInsets.top) : max(0, safeAreaInsets.top)
        let bottomInset = isFullscreen
            ? max(12, safeAreaInsets.bottom)
            : (showSubtitles ? 0 : max(0, safeAreaInsets.bottom))
        let leadingInset = isFullscreen ? safeAreaInsets.leading : 0
        let trailingInset = isFullscreen ? safeAreaInsets.trailing : 0

        ZStack {
            Color.black

            if isFullscreen {
                HiddenSystemVolumeView(bridge: volumeBridge)
                    .frame(width: 1, height: 1)
                    .opacity(0.001)
                    .allowsHitTesting(false)
            }

            if mediaURL != nil {
                InlineAVPlayerLayerView(
                    player: player,
                    videoGravity: .resizeAspect,
                    allowsPiP: !isAudioOnly,
                    pipController: pipController,
                    pipSurface: isFullscreen ? .fullscreen : .inlineStage
                )
                .padding(.top, isFullscreen ? 0 : max(0, safeAreaInsets.top))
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
                hudFeedback: isFullscreen ? hudFeedback : nil,
                topInset: isFullscreen ? safeAreaInsets.top : max(0, safeAreaInsets.top),
                brandColor: theme.brand,
                speedBoostLabel: copy.speedBoost2x
            )

            if showOverlay && mediaURL != nil {
                VideoStageCenterControls(
                    isPlaying: isPlaying,
                    hasSentences: hasSentences,
                    isCompactStage: isCompactStage,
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
                    onRepeatCurrent: {
                        onRepeatCurrent()
                        bumpAutoHide()
                    },
                    onNextSentence: {
                        onNextSentence()
                        bumpAutoHide()
                    }
                )
                .padding(.top, isFullscreen ? 0 : max(0, safeAreaInsets.top))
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
                        isCompactStage: isCompactStage,
                        isRegularWidth: isRegularWidth,
                        isAudioOnly: isAudioOnly,
                        hasMedia: mediaURL != nil,
                        isMuted: isMuted,
                        rate: rate,
                        pipSupported: pipController.isSupported,
                        pipPossible: pipController.isPossible,
                        pipActive: pipController.isActive,
                        showLayoutToggle: showLayoutToggle,
                        layoutMode: layoutMode,
                        sentenceLength: sentenceLength,
                        brandColor: theme.brand,
                        copy: copy,
                        onBack: isFullscreen ? onToggleFullscreen : onBack,
                        onCycleRate: {
                            onCycleRate()
                            bumpAutoHide()
                        },
                        onToggleMute: {
                            onToggleMute()
                            bumpAutoHide()
                        },
                        onTogglePiP: {
                            onTogglePiP()
                            bumpAutoHide()
                        },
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
                    VideoStageBottomBar(
                        playbackTime: playbackTime,
                        durationSec: durationSec,
                        sentences: sentences,
                        maskAll: maskAll,
                        sentencePause: sentencePause,
                        showSubtitles: showSubtitles,
                        blockerEnabled: blockerEnabled,
                        isMuted: isMuted,
                        isAudioOnly: isAudioOnly,
                        hasMedia: mediaURL != nil,
                        isFullscreen: isFullscreen,
                        isCompactStage: isCompactStage,
                        isRegularWidth: isRegularWidth,
                        pipSupported: pipController.isSupported,
                        pipPossible: pipController.isPossible,
                        pipActive: pipController.isActive,
                        bottomInset: bottomInset,
                        leadingInset: leadingInset,
                        trailingInset: trailingInset,
                        brandColor: theme.brand,
                        copy: copy,
                        seekBarFrame: $seekBarFrame,
                        onSeek: { sec in
                            onSeek(sec)
                            bumpAutoHide()
                        },
                        onToggleMask: {
                            onToggleMask()
                            bumpAutoHide()
                        },
                        onToggleSentencePause: {
                            onToggleSentencePause()
                            bumpAutoHide()
                        },
                        onToggleSubtitles: {
                            onToggleSubtitles()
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
                        onToggleMute: {
                            onToggleMute()
                            bumpAutoHide()
                        },
                        onTogglePiP: {
                            onTogglePiP()
                            bumpAutoHide()
                        },
                        onToggleFullscreen: onToggleFullscreen
                    )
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
        }
        .frame(width: width, height: height)
        .clipped()
        .coordinateSpace(name: "videoStageLocal")
        .gesture(
            stageDragGesture(containerWidth: width),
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
        .onChange(of: isFullscreen) { _, entering in
            verticalControlSide = nil
            verticalControlRejected = false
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

    private func stageDragGesture(containerWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .named("videoStageLocal"))
            .onChanged { value in
                if isFullscreen {
                    handleFullscreenVerticalDragChanged(value, containerWidth: containerWidth)
                } else {
                    handlePullDownChanged(value)
                }
            }
            .onEnded { value in
                if isFullscreen {
                    handleFullscreenVerticalDragEnded()
                } else {
                    handlePullDownEnded(value)
                }
            }
    }

    private func handlePullDownChanged(_ value: DragGesture.Value) {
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

    private func handlePullDownEnded(_ value: DragGesture.Value) {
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

    private func handleFullscreenVerticalDragChanged(_ value: DragGesture.Value, containerWidth: CGFloat) {
        if verticalControlSide == nil && !verticalControlRejected {
            if seekBarFrame.contains(value.startLocation) {
                verticalControlRejected = true
                return
            }
            let dy = abs(value.translation.height)
            let dx = abs(value.translation.width)
            guard dy >= dx * 1.2 else {
                verticalControlRejected = true
                return
            }
            let side = PlayerGestureMath.fullscreenVerticalSide(
                locationX: value.startLocation.x,
                width: max(1, containerWidth)
            )
            verticalControlSide = side
            switch side {
            case .brightness:
                verticalControlStartLevel = FullscreenDeviceController.currentScreenBrightness()
            case .volume:
                verticalControlStartLevel = volumeBridge.currentVolume()
            }
        }

        guard let side = verticalControlSide else { return }
        let nextLevel = PlayerGestureMath.adjustedLevel(
            startLevel: verticalControlStartLevel,
            translationY: value.translation.height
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

    private func handleFullscreenVerticalDragEnded() {
        verticalControlSide = nil
        verticalControlRejected = false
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
        if isPlaying {
            controlsVisible = true
            scheduleAutoHide()
        }
    }

    private func scheduleAutoHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(isFullscreen ? 3.0 : 2.6))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if isPlaying {
                    controlsVisible = false
                }
            }
        }
    }
}
