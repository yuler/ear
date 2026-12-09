// Dual-zone studio pane and keyboard shortcut triggers: ios/Ear/Views/Player/VideoDetailStudioPane.swift
import AVFoundation
import SwiftUI
import UIKit

struct VideoDetailView: View {
    let videoId: String
    let engine: MirrorEngine
    let session: PlayerSession
    let pullDown: PlayerPullDownState
    let onDismiss: () -> Void
    let onToast: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var inspectorCollapsed = false
    @State private var layoutOverride: PlayerLayoutMode?
    @State private var customVideoHeight: CGFloat?
    @State private var isEditingInlineNote = false

    @State private var fullscreenPresented = false
    @State private var infoPresented = false
    @State private var rawSubsPresented = false
    @State private var noteSheetSentence: Sentence?

    private var copy: AppCopy { AppCopy(engine.settings.language) }
    private var theme: EarTheme { EarTheme(colorScheme: colorScheme) }
    private var showSubtitles: Bool { engine.settings.showSubtitles }
    private var item: MirrorItemView? { engine.library.first { $0.videoId == videoId } }
    private var isPortraitVideo: Bool { PlayerLayoutMath.isPortraitMedia(item?.mediaAspect) }
    private var isRegularWidth: Bool { horizontalSizeClass == .regular }
    private var shortcutsDisabled: Bool {
        isEditingInlineNote || infoPresented || rawSubsPresented || noteSheetSentence != nil || fullscreenPresented
    }

    var body: some View {
        GeometryReader { geo in
            let layout = PlayerLayoutMath.computeLayout(
                width: geo.size.width,
                height: geo.size.height,
                topSafeArea: geo.safeAreaInsets.top,
                bottomSafeArea: geo.safeAreaInsets.bottom,
                isRegularHorizontal: isRegularWidth,
                isCompactVertical: verticalSizeClass == .compact,
                mediaAspect: item?.mediaAspect,
                modeOverride: layoutOverride,
                customVideoHeight: customVideoHeight,
                showSubtitles: showSubtitles
            )
            let autoMode = PlayerLayoutMath.defaultMode(for: layout.posture)

            VideoDetailStudioPane(
                layout: layout,
                containerSize: geo.size,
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
                stage: {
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
                        playbackTime: session.playbackTime,
                        durationSec: session.durationSec,
                        sentences: session.sentences,
                        sentenceLength: session.studyState.sentenceLength,
                        blockerEnabled: session.studyState.blockerEnabled,
                        blockerRect: session.studyState.blockerRect,
                        stageSize: CGSize(width: layout.videoWidth, height: layout.videoHeight),
                        topSafeArea: geo.safeAreaInsets.top,
                        pipController: session.pipController,
                        showLayoutToggle: layout.canToggleLayout,
                        layoutMode: layout.mode,
                        showSubtitles: showSubtitles,
                        theme: theme,
                        copy: copy,
                        onBack: { onDismiss() },
                        onTogglePlay: { session.togglePlay() },
                        onSeek: { session.seek(to: $0) },
                        onSeekBy: { session.seek(by: $0) },
                        onSetSpeedBoost: { session.setTempSpeedBoost($0) },
                        onToggleMute: { session.toggleMute() },
                        onTogglePiP: { session.pipController.togglePiP() },
                        onFullscreen: { fullscreenPresented = true },
                        onToggleLayout: { toggleLayoutMode(current: layout.mode, autoMode: autoMode) },
                        onToggleSubtitles: { toggleSubtitles() },
                        onChangeSentenceLength: { session.changeSentenceLength($0) },
                        onToggleBlocker: { session.setBlockerEnabled($0) },
                        onCommitBlockerRect: { session.commitBlockerRect($0) },
                        onOpenRawSubtitles: { rawSubsPresented = true },
                        onOpenVideoInfo: { infoPresented = true },
                        pullDown: pullDown
                    )
                },
                dock: {
                    PlayerBottomDockView(
                        isPlaying: session.isPlaying,
                        hasMedia: session.mediaURL != nil,
                        hasSentences: !session.sentences.isEmpty,
                        maskAll: session.maskAll,
                        sentencePause: session.sentencePause,
                        rate: session.rate,
                        isRegularWidth: isRegularWidth,
                        isCompactHeight: layout.isCompactHeight,
                        theme: theme,
                        copy: copy,
                        onToggleMask: { session.toggleMaskAll() },
                        onPrevSentence: { session.prevSentence() },
                        onTogglePlay: { session.togglePlay() },
                        onRepeatCurrent: { session.repeatCurrent() },
                        onNextSentence: { session.nextSentence() },
                        onToggleSentencePause: { session.toggleSentencePause() },
                        onCycleRate: { session.cycleRate() }
                    )
                }
            )
        }
        .background(theme.well)
        .modifier(PlayerDismissModifier(pullDown: pullDown, onDismiss: onDismiss))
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
            theme: theme,
            copy: copy,
            infoPresented: $infoPresented,
            rawSubsPresented: $rawSubsPresented,
            noteSheetSentence: $noteSheetSentence,
            fullscreenPresented: $fullscreenPresented,
            onSaveNote: { idx, updated in session.updateNote(for: idx, text: updated) }
        ))
        .task(id: videoId) {
            customVideoHeight = PlayerStageHeightMath.loadPreferredHeight(isPortraitVideo: isPortraitVideo)
            await session.open(videoId: videoId, engine: engine)
        }
        .onDisappear {
            if session.isDetailPresented {
                session.handleDetailDismissed(for: videoId)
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
