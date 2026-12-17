// Top bar & center chrome: VideoStageChromeViews.swift. Bottom bar: VideoStageBottomBar.swift.
// Gesture, auto-hide and brightness/volume handlers: VideoStageView+Interactions.swift.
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
    let isPlaybackEnded: Bool
    let isReadyForVideoPresentation: Bool
    let canGoPrevSentence: Bool
    let canGoNextSentence: Bool
    let isMuted: Bool
    let isExternalPlaybackActive: Bool
    let isDLNACasting: Bool
    let externalPlaybackDeviceName: String?
    let isBoosted2x: Bool
    let maskAll: Bool
    let sentencePause: Bool
    let rate: PlaybackRate
    let playbackTime: PlaybackTimeState
    let durationSec: Double
    let sentences: [Sentence]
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
    let showVideoCaptions: Bool
    let showBilingual: Bool
    let hasSecondaryCaptions: Bool
    var morphProgress: CGFloat = 0
    var chromeOpacity: Double = 1
    let theme: EarTheme
    let copy: AppCopy

    let onBack: () -> Void
    let onTogglePlay: () -> Void
    let onPrevSentence: () -> Void
    let onNextSentence: () -> Void
    let onToggleSentencePause: () -> Void
    let onCycleRate: () -> Void
    let onSeek: (Double) -> Void
    let onSeekBy: (Double) -> Void
    let onSetSpeedBoost: (Bool) -> Void
    let onToggleMute: () -> Void
    let onOpenCastSheet: () -> Void
    let onStopCasting: () -> Void
    let onToggleFullscreen: () -> Void
    let onToggleLayout: () -> Void
    let onToggleSubtitles: () -> Void
    let onToggleVideoCaptions: () -> Void
    let onToggleBilingual: () -> Void
    let onToggleBlocker: (Bool) -> Void
    let onCommitBlockerRect: (SubtitleBlockerRect) -> Void
    let onOpenRawSubtitles: () -> Void
    let onOpenVideoInfo: () -> Void
    /// Reports whether the custom controls overlay is on screen (drives status bar / home indicator).
    var onControlsVisibilityChange: (Bool) -> Void = { _ in }

    @Environment(\.scenePhase) private var scenePhase

    @State var controlsVisible = true
    @State var hideTask: Task<Void, Never>?
    @State var seekBurst: SeekBurstFeedback?
    @State var seekBurstTask: Task<Void, Never>?
    @State var blockerFocused = false
    @State var captionFocused = false
    @State var gestureResetToken = 0
    @State private var blockerIntensity = SubtitleBlockerIntensity.load()
    @State private var seekBarFrame: CGRect = .zero
    @State private var topBarFrame: CGRect = .zero
    @State private var bottomBarFrame: CGRect = .zero
    @State var isScrubbing = false
    @State var isMoreMenuOpen = false
    @State private var playerLayerReady = false
    @State private var posterImage: UIImage?
    @State private var showSlowLoadSpinner = false

    // Fullscreen brightness/volume vertical pan state
    @State var verticalControlStartLevel: Float = 0.5
    @State var hudFeedback: FullscreenHUDFeedback?
    @State var hudHideTask: Task<Void, Never>?
    @State var volumeBridge = SystemVolumeBridge()

    // Inline pinch-out to enter fullscreen state
    @GestureState private var isPinchEnterActive = false
    @State private var pinchEnterScale: CGFloat = 1.0
    @State private var pinchEnterHapticFired = false

    private var isAudioOnly: Bool { item?.isAudioOnly ?? false }
    private var hasSentences: Bool { !sentences.isEmpty }
    private var visibleVideoHeight: CGFloat {
        isFullscreen ? stageSize.height : max(0, stageSize.height - max(0, safeAreaInsets.top))
    }
    private var isCompactStage: Bool {
        !isFullscreen && PlayerStageHeightMath.isCompactControls(videoHeight: visibleVideoHeight)
    }
    private var isVideoFrameVisible: Bool {
        mediaURL != nil && isReadyForVideoPresentation && playerLayerReady
    }
    private var showVideoPoster: Bool {
        !isAudioOnly && !mediaLoadFailed && !isVideoFrameVisible
    }
    var showOverlay: Bool { isExternalPlaybackActive || (!blockerFocused && !captionFocused && !isBoosted2x && controlsVisible) }
    private var isChromeInteractive: Bool { showOverlay && chromeOpacity > 0.05 }
    private var canPinchEnterFullscreen: Bool {
        !isFullscreen && !isAudioOnly && mediaURL != nil && !blockerFocused && !captionFocused && morphProgress <= 0.001
    }
    /// CC over the video: in fullscreen, or inline while the transcript pane is off.
    private var showsCaptionLayer: Bool {
        showVideoCaptions && hasSentences && morphProgress <= 0.001 && (isFullscreen || !showSubtitles)
    }

    var body: some View {
        let width = max(1, stageSize.width)
        let height = max(1, stageSize.height)
        let topInset = isFullscreen ? max(12, safeAreaInsets.top) : max(0, safeAreaInsets.top)
        let bottomInset = isFullscreen
            ? max(12, safeAreaInsets.bottom)
            : 0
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
                    pipSurface: isFullscreen ? .fullscreen : .inlineStage,
                    onReadyForDisplayChange: { ready in
                        if playerLayerReady != ready {
                            playerLayerReady = ready
                        }
                    }
                )
                .allowsHitTesting(false)
                .padding(.top, mediaTopPad)
                .padding(.leading, mediaLeadingPad)
                .padding(.trailing, mediaTrailingPad)
            } else if mediaLoadFailed {
                ContentUnavailableView(copy.mediaUnavailable, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.white)
                    .padding(.top, isFullscreen ? 0 : max(0, safeAreaInsets.top))
            }

            if !isAudioOnly && !mediaLoadFailed {
                videoPosterOverlay(isFill: morphProgress > 0.45)
                    .padding(.top, mediaTopPad)
                    .padding(.leading, mediaLeadingPad)
                    .padding(.trailing, mediaTrailingPad)
                    .opacity(showVideoPoster ? 1 : 0)
                    .animation(.easeOut(duration: 0.18), value: showVideoPoster)
                    .allowsHitTesting(false)

                if showVideoPoster && showSlowLoadSpinner {
                    ProgressView()
                        .tint(.white)
                        .padding(12)
                        .background(.black.opacity(0.45), in: Circle())
                        .padding(.top, isFullscreen ? 0 : max(0, safeAreaInsets.top))
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }

            if isAudioOnly {
                VideoStageAudioArtworkView(
                    thumbURL: thumbURL,
                    remoteThumbnailURL: item?.thumbnailUrl,
                    audioBadgeText: copy.audioBadge
                )
                .allowsHitTesting(false)
            } else if isExternalPlaybackActive {
                AirPlayStageCard(
                    thumbURL: thumbURL,
                    remoteThumbnailURL: item?.thumbnailUrl
                )
                .allowsHitTesting(false)
            }

            Color.black
                .opacity(showOverlay ? 0.22 * chromeOpacity : 0)
                .allowsHitTesting(false)
                .animation(.easeOut(duration: 0.2), value: showOverlay)

            VideoStageGestureLayer(
                enabled: !blockerFocused && !captionFocused && mediaURL != nil,
                verticalPanEnabled: true,
                resetToken: gestureResetToken,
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
            .zIndex(2)

            if !isAudioOnly && !isExternalPlaybackActive && blockerEnabled {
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
                .zIndex(blockerFocused ? 20 : 4)
            }

            VideoStageFeedbackOverlay(
                seekBurst: seekBurst,
                isBoosted2x: isBoosted2x,
                hudFeedback: hudFeedback,
                topInset: isFullscreen ? safeAreaInsets.top : max(0, safeAreaInsets.top),
                leadingInset: max(0, leadingInset),
                trailingInset: max(0, trailingInset),
                brandColor: theme.brand,
                speedBoostLabel: copy.speedBoost2x
            )
            .zIndex(6)

            if showsCaptionLayer {
                VideoCaptionLayer(
                    playbackTime: playbackTime,
                    sentences: sentences,
                    showBilingual: showBilingual,
                    surface: isFullscreen ? .fullscreen : .inline,
                    stageSize: CGSize(width: width, height: height),
                    topInset: isFullscreen ? topInset : 0,
                    bottomInset: isFullscreen ? bottomInset : 0,
                    leadingInset: leadingInset,
                    trailingInset: trailingInset,
                    isRegularWidth: isRegularWidth,
                    isFocused: $captionFocused,
                    brandColor: theme.brand,
                    copy: copy,
                    onTap: handleStageTap,
                    onClose: {
                        captionFocused = false
                        onToggleVideoCaptions()
                    }
                )
                .id(isFullscreen)
                .zIndex(captionFocused ? 20 : 8)
            }

            if isExternalPlaybackActive || (mediaURL != nil && !isCompactStage) {
                VStack(spacing: isCompactStage ? 8 : 14) {
                    if isExternalPlaybackActive {
                        CastingStatusBanner(
                            deviceName: externalPlaybackDeviceName,
                            isDLNA: isDLNACasting,
                            brandColor: theme.brand,
                            copy: copy,
                            onSwitchDevice: onOpenCastSheet,
                            onStopCasting: onStopCasting
                        )
                    }

                    if mediaURL != nil && !isCompactStage {
                        VideoStageCenterControls(
                            isPlaying: isPlaying,
                            isPlaybackEnded: isPlaybackEnded,
                            hasSentences: hasSentences,
                            canGoPrevSentence: canGoPrevSentence,
                            canGoNextSentence: canGoNextSentence,
                            isFullscreen: isFullscreen,
                            isInteractive: isChromeInteractive,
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
                    }
                }
                .padding(.top, isFullscreen ? 0 : max(0, safeAreaInsets.top))
                .scaleEffect(showOverlay ? 1.0 : 0.92)
                .opacity(showOverlay ? chromeOpacity : 0)
                .allowsHitTesting(isChromeInteractive)
                .animation(.easeOut(duration: 0.2), value: showOverlay)
                .zIndex(10)
            }

            if !isFullscreen {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    CollapsedProgressHairline(
                        playbackTime: playbackTime,
                        durationSec: durationSec,
                        sentences: sentences,
                        brandColor: theme.brand
                    )
                    .padding(.bottom, bottomInset)
                    .opacity(showOverlay ? 0 : chromeOpacity)
                    .animation(.easeOut(duration: 0.2), value: showOverlay)
                }
                .allowsHitTesting(false)
                .zIndex(11)
            }

            VStack(spacing: 0) {
                // Keep top & bottom chrome mounted and toggle opacity/hit-testing instead of
                // structurally unmounting Liquid Glass + Menu views on every auto-hide cycle.
                VideoStageTopBar(
                    title: item?.title ?? copy.videoInfo,
                    isVisible: isChromeInteractive,
                    topInset: topInset,
                    leadingInset: leadingInset,
                    trailingInset: trailingInset,
                    isFullscreen: isFullscreen,
                    hasSentences: hasSentences,
                    isMuted: isMuted,
                    sentencePause: sentencePause,
                    showLayoutToggle: showLayoutToggle,
                    layoutMode: layoutMode,
                    copy: copy,
                    onBack: isFullscreen ? onToggleFullscreen : onBack,
                    onToggleMute: {
                        onToggleMute()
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
                    onOpenRawSubtitles: onOpenRawSubtitles,
                    onOpenVideoInfo: onOpenVideoInfo,
                    onBarInteraction: { bumpAutoHide() },
                    onMenuOpenChanged: { open in
                        isMoreMenuOpen = open
                        if open {
                            hideTask?.cancel()
                            controlsVisible = true
                        } else {
                            bumpAutoHide()
                        }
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
                .opacity(showOverlay ? 1 : 0)
                .allowsHitTesting(isChromeInteractive)
                .animation(.easeOut(duration: 0.2), value: showOverlay)

                Spacer(minLength: 0)

                VideoStageBottomBar(
                    playbackTime: playbackTime,
                    durationSec: durationSec,
                    sentences: sentences,
                    rate: rate,
                    maskAll: maskAll,
                    showSubtitles: showSubtitles,
                    showVideoCaptions: showVideoCaptions,
                    showBilingual: showBilingual,
                    hasSecondaryCaptions: hasSecondaryCaptions,
                    blockerEnabled: blockerEnabled,
                    isAudioOnly: isAudioOnly,
                    hasMedia: mediaURL != nil,
                    isExternalPlaybackActive: isExternalPlaybackActive,
                    isFullscreen: isFullscreen,
                    isCompactStage: isCompactStage,
                    isInteractive: isChromeInteractive,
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
                    onToggleSubtitles: {
                        onToggleSubtitles()
                        bumpAutoHide()
                    },
                    onToggleVideoCaptions: {
                        onToggleVideoCaptions()
                        bumpAutoHide()
                    },
                    onToggleBilingual: {
                        onToggleBilingual()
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
                    onOpenCastSheet: onOpenCastSheet,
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
                .opacity(showOverlay ? 1 : 0)
                .allowsHitTesting(isChromeInteractive)
                .animation(.easeOut(duration: 0.2), value: showOverlay)
            }
            .opacity(chromeOpacity)
            .allowsHitTesting(isChromeInteractive)
            .zIndex(12)
        }
        .frame(width: width, height: height)
        .scaleEffect(canPinchEnterFullscreen ? FullscreenEscapeMath.visualEnterScale(forPinchScale: pinchEnterScale) : 1.0)
        .clipped()
        .coordinateSpace(name: "videoStageLocal")
        .simultaneousGesture(
            MagnifyGesture()
                .updating($isPinchEnterActive) { _, state, _ in
                    state = true
                }
                .onChanged { value in
                    pinchEnterScale = value.magnification
                    let reached = FullscreenEscapeMath.shouldEnterFullscreenForPinch(scale: value.magnification)
                    if reached {
                        if !pinchEnterHapticFired {
                            pinchEnterHapticFired = true
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                    } else {
                        pinchEnterHapticFired = false
                    }
                }
                .onEnded { value in
                    let shouldEnter = FullscreenEscapeMath.shouldEnterFullscreenForPinch(scale: value.magnification)
                    pinchEnterHapticFired = false
                    if shouldEnter {
                        PlayerGestureLog.logger.debug(
                            "inline pinch-out enter fullscreen magnification=\(Double(value.magnification))"
                        )
                        pinchEnterScale = 1.0
                        onToggleFullscreen()
                    } else {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            pinchEnterScale = 1.0
                        }
                    }
                },
            including: canPinchEnterFullscreen ? .all : .none
        )
        .onChange(of: isPinchEnterActive) { _, active in
            if !active && (pinchEnterScale != 1.0 || pinchEnterHapticFired) {
                pinchEnterHapticFired = false
                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                    pinchEnterScale = 1.0
                }
            }
        }
        .onChange(of: isExternalPlaybackActive) { _, casting in
            if casting {
                hideTask?.cancel()
                controlsVisible = true
            } else if isPlaying {
                scheduleAutoHide()
            }
        }
        .onChange(of: showOverlay, initial: true) { _, shown in
            onControlsVisibilityChange(shown)
        }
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
        .onChange(of: isAudioOnly) { _, audioOnly in
            if audioOnly && blockerFocused {
                blockerFocused = false
            }
        }
        .onChange(of: blockerFocused) { _, focused in
            if focused {
                captionFocused = false
            }
        }
        .onChange(of: captionFocused) { _, focused in
            if focused {
                blockerFocused = false
                hideTask?.cancel()
            }
        }
        .onChange(of: showsCaptionLayer) { _, visible in
            if !visible && captionFocused {
                captionFocused = false
            }
        }
        .onChange(of: isFullscreen) { _, entering in
            resetTransientInteractionState(revealControls: false, reason: entering ? "enter-fullscreen" : "exit-fullscreen")
            if entering && isPlaying {
                scheduleAutoHide()
            }
        }
        .onChange(of: stageSize.width > stageSize.height) { _, _ in
            gestureResetToken &+= 1
        }
        .onChange(of: scenePhase) { _, phase in
            handleScenePhaseChange(phase)
        }
        .onChange(of: item?.videoId) { _, _ in
            resetTransientInteractionState(revealControls: false, reason: "switch-video")
            if mediaURL == nil || !isReadyForVideoPresentation {
                playerLayerReady = false
            }
            showSlowLoadSpinner = false
        }
        .onChange(of: mediaURL) { _, newURL in
            if newURL == nil {
                playerLayerReady = false
            }
        }
        .task(id: thumbURL?.path ?? item?.videoId ?? "") {
            guard let thumbURL else {
                posterImage = nil
                return
            }
            if let hit = ThumbnailImageCache.shared.cachedImage(for: thumbURL) {
                posterImage = hit
            }
            if let hiRes = await ThumbnailImageCache.shared.loadImage(from: thumbURL, maxPixelSize: 1280) {
                posterImage = hiRes
            }
        }
        .task(id: "\(item?.videoId ?? "")-\(showVideoPoster)") {
            guard showVideoPoster else {
                showSlowLoadSpinner = false
                return
            }
            try? await Task.sleep(for: .milliseconds(860))
            guard !Task.isCancelled, showVideoPoster else { return }
            withAnimation(.easeIn(duration: 0.2)) {
                showSlowLoadSpinner = true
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

    @ViewBuilder
    private func videoPosterOverlay(isFill: Bool) -> some View {
        let syncImage = posterImage ?? thumbURL.flatMap { ThumbnailImageCache.shared.cachedImage(for: $0) }
        if let syncImage {
            if isFill {
                Image(uiImage: syncImage)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else {
                Image(uiImage: syncImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if let raw = item?.thumbnailUrl, let remote = URL(string: raw), !raw.isEmpty {
            AsyncImage(url: remote) { phase in
                if case .success(let image) = phase {
                    if isFill {
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                    } else {
                        image
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
    }
}
