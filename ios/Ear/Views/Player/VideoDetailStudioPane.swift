import AVFoundation
import SwiftUI

struct VideoDetailStudioPane: View {
    let layout: PlayerLayout
    let currentSentence: Sentence?
    let sentences: [Sentence]
    let activeIndex: Int
    let currentTimeSec: Double
    let isPlaying: Bool
    let maskAll: Bool
    let revealedIndices: Set<Int>
    let revealedWords: Set<String>
    let selectedWord: SelectedWord?
    let studyState: VideoStudyState
    @Binding var inspectorCollapsed: Bool
    let theme: EarTheme
    let copy: AppCopy

    let onWordPress: (Sentence, Int, String, Bool) -> Void
    let onClearWord: () -> Void
    let onStarWord: (String) -> Void
    let onToggleBookmark: (Int) -> Void
    let onToggleReveal: (Int) -> Void
    let onRepeatSentence: () -> Void
    let onCopySentence: (Sentence) -> Void
    let onPlaySentence: (Sentence) -> Void
    let onOpenNote: (Sentence) -> Void
    let onNoteChange: (Int, String) -> Void
    let onNoteFocusChange: (Bool) -> Void
    let onOpenRawSubtitles: () -> Void

    var body: some View {
        if let cur = currentSentence {
            if layout.isDualStudio && layout.mode == .side {
                VStack(spacing: 0) {
                    transcriptStream
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Rectangle().fill(theme.line).frame(height: 0.5)
                    inspectorView(sentence: cur, isDualStudio: true)
                }
                .frame(width: layout.subtitleWidth, height: layout.videoHeight)
                .background(theme.well)
                .overlay(alignment: .leading) {
                    Rectangle().fill(theme.line).frame(width: 0.5)
                }
            } else if layout.isDualStudio {
                HStack(spacing: 0) {
                    transcriptStream
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Rectangle().fill(theme.line).frame(width: 0.5)
                    ScrollView {
                        inspectorView(sentence: cur, isDualStudio: true)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: 1360)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(theme.well)
                .overlay(alignment: .top) {
                    Rectangle().fill(theme.line).frame(height: 0.5)
                }
            } else {
                VStack(spacing: 0) {
                    inspectorView(sentence: cur, isDualStudio: false)
                    transcriptStream
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            ContentUnavailableView(copy.noCaptions, systemImage: "captions.bubble")
                .frame(
                    width: layout.isDualStudio && layout.mode == .side ? layout.subtitleWidth : nil,
                    height: layout.isDualStudio && layout.mode == .side ? layout.videoHeight : nil
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(theme.well)
        }
    }

    private func inspectorView(sentence cur: Sentence, isDualStudio: Bool) -> some View {
        let isMasked = maskAll && !revealedIndices.contains(cur.index)
        return ActiveSentenceInspectorView(
            sentence: cur,
            totalCount: sentences.count,
            currentTimeSec: currentTimeSec,
            isPlaying: isPlaying,
            masked: isMasked,
            selectedWord: selectedWord,
            revealedWords: revealedWords,
            isBookmarked: studyState.bookmarkedIndices.contains(cur.index),
            isWordStarred: { studyState.isWordStarred($0) },
            noteText: studyState.notes[cur.index] ?? "",
            isCollapsed: $inspectorCollapsed,
            isDualStudio: isDualStudio,
            inlineNoteEditing: isDualStudio,
            theme: theme,
            copy: copy,
            onWordPress: { tokenIdx, raw in
                onWordPress(cur, tokenIdx, raw, isMasked)
            },
            onClearWord: onClearWord,
            onStarWord: onStarWord,
            onToggleBookmark: { onToggleBookmark(cur.index) },
            onToggleReveal: { onToggleReveal(cur.index) },
            onRepeatSentence: onRepeatSentence,
            onCopySentence: { onCopySentence(cur) },
            onOpenNote: { onOpenNote(cur) },
            onNoteChange: { updated in onNoteChange(cur.index, updated) },
            onNoteFocusChange: onNoteFocusChange,
            onOpenRawSubtitles: onOpenRawSubtitles
        )
    }

    private var transcriptStream: some View {
        TranscriptStreamView(
            sentences: sentences,
            activeIndex: activeIndex,
            maskAll: maskAll,
            revealedIndices: revealedIndices,
            bookmarkedIndices: studyState.bookmarkedIndices,
            notes: studyState.notes,
            theme: theme,
            copy: copy,
            onPlaySentence: onPlaySentence,
            onToggleReveal: onToggleReveal,
            onCopySentence: onCopySentence,
            onToggleBookmark: onToggleBookmark,
            onOpenNote: { idx in
                if idx >= 0, idx < sentences.count {
                    onOpenNote(sentences[idx])
                }
            }
        )
    }
}

struct PlayerKeyboardShortcutTriggers: View {
    let onTogglePlay: () -> Void
    let onPrevSentence: () -> Void
    let onNextSentence: () -> Void
    let onRepeatCurrent: () -> Void
    let onToggleMask: () -> Void
    let onToggleSentencePause: () -> Void

    var body: some View {
        Group {
            Button("") { onTogglePlay() }
                .keyboardShortcut(.space, modifiers: [])
            Button("") { onPrevSentence() }
                .keyboardShortcut(.leftArrow, modifiers: [])
            Button("") { onNextSentence() }
                .keyboardShortcut(.rightArrow, modifiers: [])
            Button("") { onRepeatCurrent() }
                .keyboardShortcut("r", modifiers: [])
            Button("") { onToggleMask() }
                .keyboardShortcut("m", modifiers: [])
            Button("") { onToggleSentencePause() }
                .keyboardShortcut("p", modifiers: [])
        }
        .labelsHidden()
        .frame(width: 0, height: 0)
        .opacity(0.001)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct VideoDetailSheetsModifier: ViewModifier {
    let player: AVPlayer
    let item: MirrorItemView?
    let captionTrack: CaptionTrackInfo?
    let mediaURL: URL?
    let rawCues: [CaptionCue]
    let sentences: [Sentence]
    let notes: [Int: String]
    let copy: AppCopy
    @Binding var infoPresented: Bool
    @Binding var rawSubsPresented: Bool
    @Binding var noteSheetSentence: Sentence?
    @Binding var fullscreenPresented: Bool
    let onSaveNote: (Int, String) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $infoPresented) {
                if let item {
                    VideoInfoSheetView(item: item, captionTrack: captionTrack, mediaURL: mediaURL, copy: copy)
                }
            }
            .sheet(isPresented: $rawSubsPresented) {
                RawSubtitlesSheetView(cues: rawCues, sentences: sentences, copy: copy)
            }
            .sheet(item: $noteSheetSentence) { sentence in
                NoteEditorSheetView(
                    sentence: sentence,
                    initialText: notes[sentence.index] ?? "",
                    copy: copy
                ) { updated in
                    onSaveNote(sentence.index, updated)
                }
            }
            .fullScreenCover(isPresented: $fullscreenPresented) {
                FullscreenAVPlayerSheet(player: player)
                    .ignoresSafeArea()
            }
    }
}
