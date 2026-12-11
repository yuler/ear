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

    /// Status bar / home indicator follow the controls while the player is fully expanded.
    private var hidesSystemChrome: Bool {
        !stageControlsShown && PlayerMorphTransitionMath.clamp01(morphProgress) <= 0.001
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
                    return fullH
                }
                return layout.videoHeight + safeAreaInsets.top
            }()
            let expandedStageRect = CGRect(x: 0, y: 0, width: expandedStageWidth, height: expandedStageHeight)
            let p = PlayerMorphTransitionMath.clamp01(morphProgress)
            let miniMorph = PlayerMorphTransitionMath.videoStageGeometry(
                progress: p,
                expandedStageRect: expandedStageRect
            )

            let activeStageRect: CGRect = {
                guard p > 0.001 else { return expandedStageRect }
                if isMiniPlayerMorph {
                    return miniMorph.rect
                }
                let cardRect = CGRect(x: 0, y: 0, width: max(1, geo.size.width), height: max(1, geo.size.height))
                return PlayerMorphTransitionMath.lerp(expandedStageRect, cardRect, t: p)
            }()
            let activeStageCornerRadius: CGFloat = (p > 0.001 && isMiniPlayerMorph) ? miniMorph.cornerRadius : 0
            let activeChromeOpacity: Double = p <= 0.001
                ? 1.0
                : (isMiniPlayerMorph ? miniMorph.detailChromeOpacity : Double(PlayerMorphTransitionMath.clamp01(1.0 - p * 3.5)))
            let activeStudioOpacity: Double = p <= 0.001
                ? 1.0
                : (isMiniPlayerMorph ? miniMorph.studioPaneOpacity : Double(PlayerMorphTransitionMath.clamp01(1.0 - p * 1.8)))
            let activeMiniChromeOpacity: Double = (p > 0.001 && isMiniPlayerMorph) ? miniMorph.miniChromeOpacity : 0

            let stageLeadingInset: CGFloat = safeAreaInsets.leading
            let stageTrailingInset: CGFloat = (isFullBleedStage || layout.inspectorPlacement == .belowVideo)
                ? safeAreaInsets.trailing
                : 0

            ZStack(alignment: .topLeading) {
                // Edge-to-edge opaque background: black in full-bleed video mode, theme ground under studio panes.
                (isFullBleedStage ? Color.black : theme.ground)
                    .frame(width: max(1, geo.size.width), height: max(1, geo.size.height))

                if activeMiniChromeOpacity > 0.005 {
                    MiniPlayerMorphChromeView(
                        session: session,
                        item: item,
                        theme: theme,
                        copy: copy
                    )
                    .environment(\.colorScheme, appColorScheme)
                    .frame(width: max(1, geo.size.width), height: max(1, geo.size.height), alignment: .topLeading)
                    .opacity(activeMiniChromeOpacity)
                }

                if !isFullscreen && showSubtitles && activeStudioOpacity > 0.005 {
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
                    .environment(\.colorScheme, appColorScheme)
                    .frame(width: safeW, height: fullH, alignment: .topLeading)
                    .offset(x: safeAreaInsets.leading)
                    .opacity(activeStudioOpacity)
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
                    sentenceLength: session.studyState.sentenceLength,
                    blockerEnabled: session.studyState.blockerEnabled,
                    blockerRect: session.studyState.blockerRect,
                    stageSize: activeStageRect.size,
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
                    morphProgress: p,
                    chromeOpacity: activeChromeOpacity,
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
                    onTogglePiP: { session.pipController.togglePiP() },
                    onToggleFullscreen: { toggleFullscreenByButton() },
                    onToggleLayout: { toggleLayoutMode(current: layout.mode, autoMode: autoMode) },
                    onToggleSubtitles: { toggleSubtitles() },
                    onChangeSentenceLength: { session.changeSentenceLength($0) },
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
                .clipShape(RoundedRectangle(cornerRadius: activeStageCornerRadius, style: .continuous))
                .overlay {
                    if activeMiniChromeOpacity > 0.005 {
                        RoundedRectangle(cornerRadius: activeStageCornerRadius, style: .continuous)
                            .stroke(.white.opacity(0.12 * activeMiniChromeOpacity), lineWidth: 0.5)
                            .allowsHitTesting(false)
                    }
                }
                .offset(x: activeStageRect.minX, y: activeStageRect.minY)
                .zIndex(isFullscreen ? 10 : 2)
            }
            .animation(.easeInOut(duration: 0.24), value: isFullscreen)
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
        .task(id: videoId) {
            customVideoHeight = PlayerStageHeightMath.loadPreferredHeight(isPortraitVideo: isPortraitVideo)
            await session.open(videoId: videoId, engine: engine)
        }
        .onDisappear {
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

    private func copySentence(_ sentence: Sentence) {
        UIPasteboard.general.string = sentence.text
        onToast(copy.toastCopied)
    }
}
