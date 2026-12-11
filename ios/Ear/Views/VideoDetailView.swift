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

    @State private var inspectorCollapsed = false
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
    @State private var noteSheetSentence: Sentence?
    @State private var stageControlsShown = true
    @State private var topInsetMemory = StableTopInsetMemory()

    private var copy: AppCopy { AppCopy(engine.settings.language) }
    private var theme: EarTheme { EarTheme(colorScheme: appColorScheme) }
    private var showSubtitles: Bool { engine.settings.showSubtitles }
    private var showFullscreenSubtitles: Bool { engine.settings.showFullscreenSubtitles }
    private var item: MirrorItemView? { engine.library.first { $0.videoId == videoId } }
    private var upNextItems: [MirrorItemView] {
        engine.library.filter { $0.videoId != videoId && $0.status == .ready }
    }
    private var isPortraitVideo: Bool { PlayerLayoutMath.isPortraitMedia(item?.mediaAspect) }
    private var isAudioOnly: Bool { item?.isAudioOnly ?? false }
    private var isRegularWidth: Bool { horizontalSizeClass == .regular }
    private var shortcutsDisabled: Bool {
        isEditingInlineNote || infoPresented || rawSubsPresented || noteSheetSentence != nil || isFullscreen
    }

    /// Top inset kept stable while the status bar toggles (see StableTopInsetMemory).
    private var stableSafeAreaInsets: EdgeInsets {
        var insets = safeAreaInsets
        insets.top = topInsetMemory.resolvedTop(current: safeAreaInsets.top, size: fullScreenSize)
        return insets
    }

    /// Hide status bar during fullscreen playback or when full-bleed controls auto-hide;
    /// keep it visible on the themed top safe area during normal study mode.
    private var hidesSystemChrome: Bool {
        guard PlayerMorphTransitionMath.clamp01(morphProgress) <= 0.001 else { return false }
        if isFullscreen { return true }
        return !showSubtitles && !stageControlsShown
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
                showSubtitles: showSubtitles
            )
            let autoMode = PlayerLayoutMath.defaultMode(for: layout.posture)

            let isFullBleedStage = isFullscreen || !showSubtitles
            let usesDarkTopSafeArea = isFullBleedStage || layout.inspectorPlacement == .belowVideo
            let expandedStageOriginY: CGFloat = isFullBleedStage ? 0 : safeAreaInsets.top
            let expandedStageWidth: CGFloat = {
                if isFullBleedStage || layout.inspectorPlacement == .belowVideo {
                    return fullW
                }
                return layout.videoWidth + safeAreaInsets.leading
            }()
            let expandedStageHeight: CGFloat = {
                if isFullBleedStage {
                    return fullH
                }
                if layout.inspectorPlacement == .rightAboveTranscript {
                    return max(1, fullH - safeAreaInsets.top)
                }
                return layout.videoHeight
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
                // - Stacked full-width-video-top layout: black top safe area + themed ground below
                // - Side-by-side / split-top layouts: themed ground edge-to-edge
                Group {
                    if isFullBleedStage {
                        Color.black
                    } else if usesDarkTopSafeArea {
                        VStack(spacing: 0) {
                            Color.black
                                .frame(height: safeAreaInsets.top)
                            theme.ground
                        }
                    } else {
                        theme.ground
                    }
                }
                .frame(width: fullW, height: fullH, alignment: .top)
                .animation(fastFade) { $0.opacity(morph.studioPaneOpacity) }
                .offset(x: -cardOrigin.x, y: -cardOrigin.y)

                if !isFullscreen && showSubtitles && studioMounted {
                    VideoDetailStudioPane(
                        layout: layout,
                        safeAreaInsets: safeAreaInsets,
                        containerSize: CGSize(width: safeW, height: fullH),
                        item: item,
                        upNextItems: upNextItems,
                        engine: engine,
                        mediaAspect: item?.mediaAspect,
                        currentSentence: session.currentSentence,
                        currentTokens: session.activeTokens,
                        sentences: session.sentences,
                        activeIndex: session.activeIndex,
                        playbackTime: session.playbackTime,
                        isPlaying: session.isPlaying,
                        maskAll: session.maskAll,
                        revealedIndices: session.revealedIndices,
                        revealedWords: session.revealedWords,
                        selectedWord: session.selectedWord,
                        studyState: session.studyState,
                        inspectorCollapsed: $inspectorCollapsed,
                        theme: theme,
                        copy: copy,
                        onWordPress: { cur, tokenIdx, raw, isMasked in
                            session.handleWordPress(sentence: cur, tokenIdx: tokenIdx, raw: raw, sentenceMasked: isMasked)
                        },
                        onClearWord: { session.selectedWord = nil },
                        onStarWord: { session.toggleStarWord($0) },
                        onToggleBookmark: { session.toggleBookmark($0) },
                        onToggleReveal: { session.toggleRevealSentence($0) },
                        onRepeatSentence: { session.repeatCurrent() },
                        onCopySentence: { copySentence($0) },
                        onPlaySentence: { session.playSentence($0) },
                        onOpenNote: { noteSheetSentence = $0 },
                        onNoteChange: { idx, updated in session.updateNote(for: idx, text: updated) },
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
                    thumbURL: session.thumbURL,
                    mediaLoadFailed: session.mediaLoadFailed,
                    isPlaying: session.isPlaying,
                    isMuted: session.isMuted,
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
                        top: isFullBleedStage ? safeAreaInsets.top : 0,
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
                    showFullscreenSubtitles: showFullscreenSubtitles,
                    morphProgress: p,
                    chromeOpacity: morph.detailChromeOpacity,
                    theme: theme,
                    copy: copy,
                    onBack: { onDismiss() },
                    onTogglePlay: { session.togglePlay() },
                    onPrevSentence: { session.prevSentence() },
                    onNextSentence: { session.nextSentence() },
                    onToggleMask: { session.toggleMaskAll() },
                    onToggleSentencePause: { session.toggleSentencePause() },
                    onCycleRate: { session.cycleRate() },
                    onSeek: { session.seek(to: $0) },
                    onSeekBy: { session.seek(by: $0) },
                    onSetSpeedBoost: { session.setTempSpeedBoost($0) },
                    onToggleMute: { session.toggleMute() },
                    onToggleFullscreen: { toggleFullscreenByButton() },
                    onToggleLayout: { toggleLayoutMode(current: layout.mode, autoMode: autoMode) },
                    onToggleSubtitles: { toggleSubtitles() },
                    onToggleFullscreenSubtitles: { toggleFullscreenSubtitles() },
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
                .zIndex(isFullscreen ? 10 : 2)
            }
            .animation(.easeInOut(duration: 0.24), value: isFullscreen)
            .onChange(of: wantsLightStatusBar, initial: true) { _, wants in
                if session.prefersLightStatusBar != wants {
                    session.prefersLightStatusBar = wants
                }
            }
        }
        .statusBarHidden(hidesSystemChrome)
        .persistentSystemOverlays(isFullscreen && hidesSystemChrome ? .hidden : .automatic)
        .onChange(of: [safeAreaInsets.top, fullScreenSize.width, fullScreenSize.height], initial: true) { _, _ in
            topInsetMemory.record(top: safeAreaInsets.top, size: fullScreenSize)
        }
        .modifier(PlayerDismissModifier(pullDown: pullDown, onDismiss: {
            if isFullscreen {
                exitFullscreen(requestPortrait: true)
            } else {
                onDismiss()
            }
        }))
        .background {
            if !shortcutsDisabled {
                PlayerKeyboardShortcutTriggers(
                    onTogglePlay: { session.togglePlay() },
                    onPrevSentence: { session.prevSentence() },
                    onNextSentence: { session.nextSentence() },
                    onRepeatCurrent: { session.repeatCurrent() },
                    onToggleMask: { session.toggleMaskAll() },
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

    private func toggleFullscreenSubtitles() {
        withAnimation(.easeInOut(duration: 0.18)) {
            engine.updateShowFullscreenSubtitles(!showFullscreenSubtitles)
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func copySentence(_ sentence: Sentence) {
        UIPasteboard.general.string = sentence.text
        onToast(copy.toastCopied)
    }
}
