// Dual-zone studio pane and keyboard shortcut triggers: ios/Ear/Views/Player/VideoDetailStudioPane.swift
import AVFoundation
import SwiftUI
import UIKit

struct VideoDetailView: View {
    let videoId: String
    let engine: MirrorEngine
    let session: PlayerSession
    let pullDown: PlayerPullDownState
    let safeAreaInsets: EdgeInsets
    let fullScreenSize: CGSize
    let morphProgress: CGFloat
    let isMiniPlayerMorph: Bool
    /// Origin of the morphing overlay card; the backdrop and studio pane counter-offset by it to stay in place.
    let cardOrigin: CGPoint
    /// Expand spring settled: mounts the studio pane and starts deferred media loading.
    let isSettled: Bool
    /// Home/window scheme shared by the detail studio pane and sheets.
    let appColorScheme: ColorScheme
    let onSelectVideo: (String) -> Void
    let onDismiss: () -> Void
    let onToast: (String) -> Void

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var layoutOverride: PlayerLayoutMode?
    @State private var customVideoHeight: CGFloat?
    @State private var isEditingInlineNote = false
    /// Becomes true once the first expand settles and stays true for this overlay's lifetime, so a
    /// collapse fades the pane in place instead of unmounting it mid-animation.
    @State private var studioMounted = false

    @State private var isFullscreen = false
    @State private var fullscreenLockedByButton = false
    @State private var infoPresented = false
    @State private var rawSubsPresented = false
    @State private var castSheetPresented = false
    @State private var noteSheetSentence: Sentence?
    @State private var stageControlsShown = true
    @State private var topInsetMemory = StableTopInsetMemory()

    private var copy: AppCopy { AppCopy(engine.settings.language) }
    private var theme: EarTheme { EarTheme(colorScheme: appColorScheme) }
    private var showSubtitles: Bool { engine.settings.showSubtitles }
    private var showVideoCaptions: Bool { engine.settings.showVideoCaptions }
    private var showBilingual: Bool { engine.settings.showBilingualSubtitles }
    private var item: MirrorItemView? { engine.library.first { $0.videoId == videoId } }
    private var isPortraitVideo: Bool { PlayerLayoutMath.isPortraitMedia(item?.mediaAspect) }
    private var isAudioOnly: Bool { item?.isAudioOnly ?? false }
    private var isRegularWidth: Bool { horizontalSizeClass == .regular }
    private var shortcutsDisabled: Bool {
        isEditingInlineNote || infoPresented || rawSubsPresented || castSheetPresented || noteSheetSentence != nil || isFullscreen
    }

    /// Top inset kept stable while the status bar toggles (see StableTopInsetMemory).
    private var stableSafeAreaInsets: EdgeInsets {
        var insets = safeAreaInsets
        insets.top = topInsetMemory.resolvedTop(current: safeAreaInsets.top, size: fullScreenSize)
        return insets
    }

    /// Hide status bar during fullscreen playback; keep it visible (light text on the black
    /// top safe area) otherwise, since the study pane is always below or beside the video.
    private var hidesSystemChrome: Bool {
        guard PlayerMorphTransitionMath.clamp01(morphProgress) <= 0.001 else { return false }
        return isFullscreen
    }

    var body: some View {
        GeometryReader { geo in
            // Shadows the raw insets for the layout below.
            let safeAreaInsets = stableSafeAreaInsets
            let fullW = max(1, fullScreenSize.width)
            let fullH = max(1, fullScreenSize.height)
            let safeW = max(1, fullW - safeAreaInsets.leading - safeAreaInsets.trailing)
            let safeH = max(1, fullH - safeAreaInsets.top - safeAreaInsets.bottom)

            let layout = PlayerLayoutMath.computeLayout(
                width: safeW,
                height: safeH,
                topSafeArea: safeAreaInsets.top,
                bottomSafeArea: safeAreaInsets.bottom,
                isRegularHorizontal: isRegularWidth,
                isCompactVertical: verticalSizeClass == .compact,
                mediaAspect: item?.mediaAspect,
                modeOverride: layoutOverride,
                customVideoHeight: customVideoHeight,
                // The pane stays mounted with the transcript off (it shows video info + Up Next instead).
                showSubtitles: true
            )
            let autoMode = PlayerLayoutMath.defaultMode(for: layout.posture)

            let isFullBleedStage = isFullscreen
            let usesDarkTopSafeArea = isFullBleedStage || layout.inspectorPlacement == .belowVideo
            let expandedStageOriginY: CGFloat = 0
            let expandedStageWidth: CGFloat = {
                if isFullBleedStage || layout.inspectorPlacement == .belowVideo {
                    return fullW
                }
                return layout.videoWidth + safeAreaInsets.leading
            }()
            let expandedStageHeight: CGFloat = {
                if isFullBleedStage || layout.inspectorPlacement == .rightAboveTranscript {
                    return fullH
                }
                return layout.videoHeight + safeAreaInsets.top
            }()
            let expandedStageRect = CGRect(
                x: 0,
                y: expandedStageOriginY,
                width: expandedStageWidth,
                height: expandedStageHeight
            )
            let p = PlayerMorphTransitionMath.clamp01(morphProgress)
            let wantsLightStatusBar = usesDarkTopSafeArea && isSettled && !pullDown.isDragging && p <= 0.01
            // Spring-driven `p` is the target value (0 or 1); only frame/offset/opacity endpoints animate.
            let morph = PlayerMorphTransitionMath.detailMorphGeometry(
                progress: p,
                isMiniPlayerMorph: isMiniPlayerMorph,
                expandedStageRect: expandedStageRect,
                cardSize: geo.size
            )
            let fastFade: Animation? = pullDown.isDragging ? nil : .easeOut(duration: 0.1)

            let stageLeadingInset: CGFloat = safeAreaInsets.leading
            let stageTrailingInset: CGFloat = (isFullBleedStage || layout.inspectorPlacement == .belowVideo)
                ? safeAreaInsets.trailing
                : 0

            ZStack(alignment: .topLeading) {
                // Edge-to-edge backdrop pinned to the screen (not the shrinking card):
                // - Full-bleed stage: all black
                // - Stacked full-width-video-top layout: black behind top video stage + themed ground below
                // - Side-by-side / split-top layouts: themed ground edge-to-edge
                Group {
                    if isFullBleedStage {
                        Color.black
                    } else if usesDarkTopSafeArea {
                        VStack(spacing: 0) {
                            Color.black
                                .frame(width: fullW, height: expandedStageHeight)
                            theme.ground
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    } else {
                        theme.ground
                    }
                }
                .frame(width: fullW, height: fullH, alignment: .top)
                .animation(fastFade) { $0.opacity(morph.studioPaneOpacity) }
                .offset(x: -cardOrigin.x, y: -cardOrigin.y)

                if !isFullscreen && studioMounted {
                    VideoDetailStudioPaneHost(
                        videoId: videoId,
                        session: session,
                        showTranscript: showSubtitles,
                        showBilingual: showBilingual,
                        engine: engine,
                        layout: layout,
                        safeAreaInsets: safeAreaInsets,
                        containerSize: CGSize(width: safeW, height: fullH),
                        theme: theme,
                        copy: copy,
                        onCopySentence: { copySentence($0) },
                        onToggleBilingual: { toggleBilingual() },
                        onOpenNote: { noteSheetSentence = $0 },
                        onNoteFocusChange: { isEditingInlineNote = $0 },
                        onOpenRawSubtitles: { rawSubsPresented = true },
                        onResizeStageChanged: { proposed in
                            customVideoHeight = proposed
                        },
                        onResizeStageEnded: { finalHeight in
                            customVideoHeight = finalHeight
                            PlayerStageHeightMath.savePreferredHeight(finalHeight, isPortraitVideo: isPortraitVideo)
                        },
                        onResizeStageReset: {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                customVideoHeight = nil
                            }
                            PlayerStageHeightMath.clearPreferredHeight(isPortraitVideo: isPortraitVideo)
                        },
                        onSelectVideo: onSelectVideo
                    )
                    .frame(width: safeW, height: fullH, alignment: .topLeading)
                    .animation(fastFade) { $0.opacity(morph.studioPaneOpacity) }
                    .offset(x: safeAreaInsets.leading - cardOrigin.x, y: -cardOrigin.y)
                    .transition(.opacity)
                }

                // Single persistent VideoStageView: never unmounted across fullscreen or layout toggles.
                VideoStageView(
                    player: session.player,
                    item: item,
                    mediaURL: session.mediaURL,
                    thumbURL: session.thumbURL ?? engine.cachedThumbnailURL(for: videoId),
                    mediaLoadFailed: session.mediaLoadFailed,
                    isPlaying: session.isPlaying,
                    isPlaybackEnded: session.isPlaybackEnded,
                    isReadyForVideoPresentation: session.isReadyForVideoPresentation,
                    canGoPrevSentence: session.canGoPrevSentence,
                    canGoNextSentence: session.canGoNextSentence,
                    isMuted: session.isMuted,
                    isExternalPlaybackActive: session.isCastingActive,
                    isDLNACasting: session.dlnaController.isCasting,
                    externalPlaybackDeviceName: session.castingDeviceName,
                    isBoosted2x: session.isBoosted2x,
                    maskAll: session.maskAll,
                    sentencePause: session.sentencePause,
                    rate: session.rate,
                    playbackTime: session.playbackTime,
                    durationSec: session.durationSec,
                    sentences: session.sentences,
                    blockerEnabled: session.studyState.blockerEnabled,
                    blockerRect: session.studyState.blockerRect,
                    stageSize: morph.rect.size,
                    safeAreaInsets: EdgeInsets(
                        top: safeAreaInsets.top,
                        leading: stageLeadingInset,
                        bottom: safeAreaInsets.bottom,
                        trailing: stageTrailingInset
                    ),
                    isFullscreen: isFullscreen,
                    isRegularWidth: isRegularWidth,
                    pipController: session.pipController,
                    showLayoutToggle: layout.canToggleLayout,
                    layoutMode: layout.mode,
                    showSubtitles: showSubtitles,
                    showVideoCaptions: showVideoCaptions,
                    showBilingual: showBilingual,
                    hasSecondaryCaptions: session.hasSecondaryCaptions,
                    morphProgress: p,
                    chromeOpacity: morph.detailChromeOpacity,
                    theme: theme,
                    copy: copy,
                    onBack: { onDismiss() },
                    onTogglePlay: { session.togglePlay() },
                    onPrevSentence: { session.prevSentence() },
                    onNextSentence: { session.nextSentence() },
                    onToggleSentencePause: { session.toggleSentencePause() },
                    onCycleRate: { session.cycleRate() },
                    onSeek: { session.seek(to: $0) },
                    onSeekBy: { session.seek(by: $0) },
                    onSetSpeedBoost: { session.setTempSpeedBoost($0) },
                    onToggleMute: { session.toggleMute() },
                    onOpenCastSheet: { castSheetPresented = true },
                    onStopCasting: { session.stopCasting() },
                    onToggleFullscreen: { toggleFullscreenByButton() },
                    onToggleLayout: { toggleLayoutMode(current: layout.mode, autoMode: autoMode) },
                    onToggleSubtitles: { toggleSubtitles() },
                    onToggleVideoCaptions: { toggleVideoCaptions() },
                    onToggleBilingual: { toggleBilingual() },
                    onToggleBlocker: { session.setBlockerEnabled($0) },
                    onCommitBlockerRect: { session.commitBlockerRect($0) },
                    onOpenRawSubtitles: { rawSubsPresented = true },
                    onOpenVideoInfo: { infoPresented = true },
                    onControlsVisibilityChange: { shown in
                        guard shown != stageControlsShown else { return }
                        withAnimation(.easeInOut(duration: 0.2)) {
                            stageControlsShown = shown
                        }
                    }
                )
                .clipShape(RoundedRectangle(cornerRadius: morph.cornerRadius, style: .continuous))
                .overlay {
                    if morph.miniChromeOpacity > 0.005 {
                        RoundedRectangle(cornerRadius: morph.cornerRadius, style: .continuous)
                            .stroke(.white.opacity(0.12 * morph.miniChromeOpacity), lineWidth: 0.5)
                            .allowsHitTesting(false)
                    }
                }
                .offset(x: morph.rect.minX, y: morph.rect.minY)
            }
            .onChange(of: wantsLightStatusBar, initial: true) { _, wants in
                if session.prefersLightStatusBar != wants {
                    session.prefersLightStatusBar = wants
                }
            }
        }
        .statusBarHidden(hidesSystemChrome)
        .persistentSystemOverlays(isFullscreen && !stageControlsShown ? .hidden : .automatic)
        .onChange(of: isFullscreen) { _, _ in
            pullDown.resetImmediate()
        }
        .onChange(of: [safeAreaInsets.top, fullScreenSize.width, fullScreenSize.height], initial: true) { _, _ in
            topInsetMemory.record(top: safeAreaInsets.top, size: fullScreenSize)
        }
        .modifier(PlayerDismissModifier(
            pullDown: pullDown,
            isEnabled: !isFullscreen,
            onDismiss: { onDismiss() }
        ))
        .modifier(FullscreenEscapeModifier(
            isFullscreen: isFullscreen,
            leadingSafeArea: safeAreaInsets.leading,
            allowEscapeKey: !infoPresented && !rawSubsPresented && !castSheetPresented && noteSheetSentence == nil,
            onExitFullscreen: { exitFullscreen(requestPortrait: true) }
        ))
        .background {
            if !shortcutsDisabled {
                PlayerKeyboardShortcutTriggers(
                    onTogglePlay: { session.togglePlay() },
                    onPrevSentence: { session.prevSentence() },
                    onNextSentence: { session.nextSentence() },
                    onRepeatCurrent: { session.repeatCurrent() },
                    onToggleMask: { session.toggleMaskAll() },
                    onToggleBilingual: { toggleBilingual() },
                    onToggleSentencePause: { session.toggleSentencePause() },
                    onToggleSubtitles: { toggleSubtitles() }
                )
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .modifier(VideoDetailSheetsModifier(
            session: session,
            item: item,
            captionTrack: session.captionTrack,
            mediaURL: session.mediaURL,
            rawCues: session.rawCues,
            sentences: session.sentences,
            notes: session.studyState.notes,
            appColorScheme: appColorScheme,
            copy: copy,
            infoPresented: $infoPresented,
            rawSubsPresented: $rawSubsPresented,
            noteSheetSentence: $noteSheetSentence,
            onSaveNote: { idx, updated in session.updateNote(for: idx, text: updated) }
        ))
        .sheet(isPresented: $castSheetPresented) {
            CastDeviceSheetView(
                dlnaController: session.dlnaController,
                isAirPlayActive: session.isExternalPlaybackActive,
                airPlayDeviceName: session.externalPlaybackDeviceName,
                isCastingActive: session.isCastingActive,
                castingDeviceName: session.castingDeviceName,
                brandColor: theme.brand,
                copy: copy,
                onSelectDLNADevice: { device in
                    try await session.castToDLNA(device)
                },
                onEnableAirPlay: {
                    session.enableAirPlayExternalPlayback()
                },
                onStopCasting: {
                    session.stopCasting()
                }
            )
            .preferredColorScheme(appColorScheme)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            handlePhysicalOrientationChange()
        }
        .onChange(of: videoId, initial: true) {
            // Synchronous so the stage height is final on the first frame (no mid-morph layout jump).
            customVideoHeight = PlayerStageHeightMath.loadPreferredHeight(isPortraitVideo: isPortraitVideo)
        }
        .onChange(of: isSettled, initial: true) { _, settled in
            guard settled, !studioMounted else { return }
            withAnimation(.easeOut(duration: 0.22)) { studioMounted = true }
        }
        .task(id: videoId) {
            await session.open(
                videoId: videoId,
                engine: engine,
                loadDelay: isSettled ? .zero : PlayerPresentationCoordinator.settleDelay
            )
        }
        .onDisappear {
            session.prefersLightStatusBar = false
            if isFullscreen {
                isFullscreen = false
                fullscreenLockedByButton = false
                FullscreenDeviceController.requestOrientation(enteringFullscreen: false, isPortraitVideo: isPortraitVideo)
            }
            if session.isDetailPresented {
                session.handleDetailDismissed(for: videoId)
            }
        }
    }

    private func toggleFullscreenByButton() {
        if isFullscreen {
            exitFullscreen(requestPortrait: true)
        } else {
            enterFullscreen(triggeredByRotation: false)
        }
    }

    private func enterFullscreen(triggeredByRotation: Bool) {
        guard !isFullscreen else { return }
        fullscreenLockedByButton = !triggeredByRotation
        withAnimation(.easeInOut(duration: 0.24)) {
            isFullscreen = true
        }
        if !triggeredByRotation {
            FullscreenDeviceController.requestOrientation(enteringFullscreen: true, isPortraitVideo: isPortraitVideo)
        }
    }

    private func exitFullscreen(requestPortrait: Bool) {
        guard isFullscreen else { return }
        fullscreenLockedByButton = false
        withAnimation(.easeInOut(duration: 0.24)) {
            isFullscreen = false
        }
        if requestPortrait {
            FullscreenDeviceController.requestOrientation(enteringFullscreen: false, isPortraitVideo: isPortraitVideo)
        } else {
            FullscreenDeviceController.releaseOrientationLock()
        }
    }

    private func handlePhysicalOrientationChange() {
        guard UIDevice.current.userInterfaceIdiom == .phone,
              !isPortraitVideo,
              !isAudioOnly,
              session.mediaURL != nil,
              !infoPresented,
              !rawSubsPresented,
              noteSheetSentence == nil else {
            return
        }

        let orientation = UIDevice.current.orientation
        if orientation.isLandscape {
            if isFullscreen {
                if fullscreenLockedByButton {
                    fullscreenLockedByButton = false
                    FullscreenDeviceController.releaseOrientationLock()
                }
            } else {
                enterFullscreen(triggeredByRotation: true)
            }
        } else if orientation == .portrait {
            if isFullscreen && !fullscreenLockedByButton {
                exitFullscreen(requestPortrait: false)
            }
        }
    }

    private func toggleLayoutMode(current: PlayerLayoutMode, autoMode: PlayerLayoutMode) {
        let next: PlayerLayoutMode = current == .side ? .stacked : .side
        withAnimation(.easeInOut(duration: 0.24)) {
            layoutOverride = (next == autoMode) ? nil : next
        }
    }

    private func toggleSubtitles() {
        let nextShow = !showSubtitles
        withAnimation(.easeInOut(duration: 0.22)) {
            engine.updateShowSubtitles(nextShow)
        }
        session.refreshPlaybackTime(showSubtitles: nextShow)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func toggleVideoCaptions() {
        withAnimation(.easeInOut(duration: 0.18)) {
            engine.updateShowVideoCaptions(!showVideoCaptions)
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func toggleBilingual() {
        guard session.hasSecondaryCaptions else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            engine.updateShowBilingualSubtitles(!showBilingual)
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func copySentence(_ sentence: Sentence) {
        UIPasteboard.general.string = sentence.text
        onToast(copy.toastCopied)
    }
}
