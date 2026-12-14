import SwiftUI

/// Reads the per-sentence session state (`activeIndex`, `currentSentence`, `selectedWord`, …) inside its
/// own body, so a sentence advance re-renders only the study pane instead of the whole `VideoDetailView`
/// tree (which hosts the persistent `VideoStageView` and its UIKit gesture layer).
struct VideoDetailStudioPaneHost: View {
    let videoId: String
    let session: PlayerSession
    let showTranscript: Bool
    let showBilingual: Bool
    let engine: MirrorEngine
    let layout: PlayerLayout
    let safeAreaInsets: EdgeInsets
    let containerSize: CGSize
    let theme: EarTheme
    let copy: AppCopy

    let onCopySentence: (Sentence) -> Void
    let onToggleBilingual: () -> Void
    let onOpenNote: (Sentence) -> Void
    let onNoteFocusChange: (Bool) -> Void
    let onOpenRawSubtitles: () -> Void
    let onResizeStageChanged: (CGFloat) -> Void
    let onResizeStageEnded: (CGFloat) -> Void
    let onResizeStageReset: () -> Void
    let onSelectVideo: (String) -> Void

    var body: some View {
        let library = engine.library
        let item = library.first { $0.videoId == videoId }
        VideoDetailStudioPane(
            layout: layout,
            safeAreaInsets: safeAreaInsets,
            containerSize: containerSize,
            item: item,
            upNextItems: library.filter { $0.videoId != videoId && $0.status == .ready },
            engine: engine,
            mediaAspect: item?.mediaAspect,
            currentSentence: session.currentSentence,
            currentTokens: session.activeTokens,
            sentences: session.sentences,
            activeIndex: session.activeIndex,
            playbackTime: session.playbackTime,
            isPlaying: session.isPlaying,
            maskAll: session.maskAll,
            showBilingual: showBilingual,
            hasSecondaryCaptions: session.hasSecondaryCaptions,
            revealedIndices: session.revealedIndices,
            revealedWords: session.revealedWords,
            selectedWord: session.selectedWord,
            studyState: session.studyState,
            showTranscript: showTranscript,
            theme: theme,
            copy: copy,
            onWordPress: { cur, tokenIdx, raw, isMasked in
                session.handleWordPress(sentence: cur, tokenIdx: tokenIdx, raw: raw, sentenceMasked: isMasked)
            },
            onClearWord: { session.selectedWord = nil },
            onStarWord: { session.toggleStarWord($0) },
            onToggleBookmark: { session.toggleBookmark($0) },
            onToggleReveal: { session.toggleRevealSentence($0) },
            onToggleMask: { session.toggleMaskAll() },
            onToggleBilingual: onToggleBilingual,
            onRepeatSentence: { session.repeatCurrent() },
            onCopySentence: onCopySentence,
            onPlaySentence: { session.playSentence($0) },
            onOpenNote: onOpenNote,
            onNoteChange: { idx, updated in session.updateNote(for: idx, text: updated) },
            onNoteFocusChange: onNoteFocusChange,
            onOpenRawSubtitles: onOpenRawSubtitles,
            onResizeStageChanged: onResizeStageChanged,
            onResizeStageEnded: onResizeStageEnded,
            onResizeStageReset: onResizeStageReset,
            onSelectVideo: onSelectVideo
        )
    }
}
