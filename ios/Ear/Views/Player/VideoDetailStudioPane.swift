import AVFoundation
import SwiftUI
import UIKit

struct VideoDetailStudioPane<Stage: View, Dock: View>: View {
    let layout: PlayerLayout
    let containerSize: CGSize
    let currentSentence: Sentence?
    let currentTokens: [String]
    let sentences: [Sentence]
    let activeIndex: Int
    let playbackTime: PlaybackTimeState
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
    let onResizeStageChanged: (CGFloat) -> Void
    let onResizeStageEnded: (CGFloat) -> Void
    let onResizeStageReset: () -> Void

    @ViewBuilder let stage: () -> Stage
    @ViewBuilder let dock: () -> Dock

    @State private var resizeStartHeight: CGFloat?
    @State private var isResizeActive = false
    @GestureState private var resizeGestureAlive = false

    var body: some View {
        if !layout.showSubtitles {
            videoOnlyLayout
        } else {
            switch layout.inspectorPlacement {
            case .leftBelowVideo:
                side169Layout
            case .rightAboveTranscript:
                side916Layout
            case .besideVideoTopBand:
                stacked916TopBandLayout
            case .belowVideo:
                stackedVerticalLayout
            }
        }
    }

    /// Video-only mode when subtitles are hidden: full-bleed stage + bottom dock,
    /// unmounting both the active sentence card and transcript stream for zero rendering cost.
    private var videoOnlyLayout: some View {
        VStack(spacing: 0) {
            stage()
            dock()
        }
        .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
    }

    /// Landscape 2-column split (16:9 video):
    /// Left: Video + Inspector + Dock | Right: Full-height Transcript Stream.
    private var side169Layout: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                stage()

                if let cur = currentSentence {
                    ScrollView {
                        inspectorView(sentence: cur, isDualStudio: true)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.well)
                } else {
                    ContentUnavailableView(copy.noCaptions, systemImage: "captions.bubble")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.well)
                }

                dock()
            }
            .frame(width: layout.mainWidth, height: containerSize.height)

            Rectangle().fill(theme.line).frame(width: 0.5)

            transcriptOrEmpty
                .frame(width: max(0, layout.subtitleWidth - 0.5), height: containerSize.height)
                .background(theme.well)
        }
        .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
    }

    /// Landscape 2-column split (9:16 portrait video):
    /// Left: Tall Video + Dock | Right: Inspector (top) + Transcript Stream (bottom).
    private var side916Layout: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                stage()
                dock()
            }
            .frame(width: layout.mainWidth, height: containerSize.height)

            Rectangle().fill(theme.line).frame(width: 0.5)

            VStack(spacing: 0) {
                if let cur = currentSentence {
                    ScrollView {
                        inspectorView(sentence: cur, isDualStudio: true)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(maxHeight: layout.rightInspectorMaxHeight)

                    Rectangle().fill(theme.line).frame(height: 0.5)
                }

                transcriptOrEmpty
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: max(0, layout.subtitleWidth - 0.5), height: containerSize.height)
            .background(theme.well)
        }
        .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
    }

    /// Portrait large screen (iPad Portrait / Duo Inner Portrait) with 9:16 portrait video:
    /// Top band: Video (left) + Inspector (right) | Bottom: Full-width Transcript + Dock.
    private var stacked916TopBandLayout: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                stage()

                Rectangle().fill(theme.line).frame(width: 0.5)

                if let cur = currentSentence {
                    ScrollView {
                        inspectorView(sentence: cur, isDualStudio: true)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.well)
                } else {
                    ContentUnavailableView(copy.noCaptions, systemImage: "captions.bubble")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.well)
                }
            }
            .frame(width: containerSize.width, height: layout.topBandHeight)

            Rectangle().fill(theme.line).frame(height: 0.5)

            transcriptOrEmpty
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(theme.well)

            dock()
        }
        .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
    }

    /// Vertical flow: Video -> Inspector -> Transcript -> Full-width Dock.
    /// Used by iPad Portrait (16:9), Duo Inner Portrait (16:9), Split View, Duo Outer, iPhone, and manual stacked override.
    private var stackedVerticalLayout: some View {
        VStack(spacing: 0) {
            stage()

            if !layout.isDualStudio {
                videoResizeHandle
            }

            if let cur = currentSentence {
                inspectorView(sentence: cur, isDualStudio: layout.isDualStudio)
                    .background(layout.isDualStudio ? theme.well : Color.clear)
                    .overlay(alignment: .bottom) {
                        if layout.isDualStudio {
                            Rectangle().fill(theme.line).frame(height: 0.5)
                        }
                    }

                transcriptStream
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(copy.noCaptions, systemImage: "captions.bubble")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.well)
            }

            dock()
        }
        .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
    }

    private var videoResizeHandle: some View {
        let active = isResizeActive
        let longPressThenDrag = LongPressGesture(minimumDuration: 0.5, maximumDistance: 12)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .updating($resizeGestureAlive) { value, state, _ in
                if case .second(true, _) = value {
                    state = true
                }
            }
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                if !isResizeActive {
                    resizeStartHeight = layout.videoHeight
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                        isResizeActive = true
                    }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }
                if let drag {
                    let base = resizeStartHeight ?? layout.videoHeight
                    let proposed = PlayerStageHeightMath.clampHeight(
                        base + drag.translation.height,
                        containerHeight: containerSize.height
                    )
                    onResizeStageChanged(proposed)
                }
            }
            .onEnded { value in
                if case .second(true, let drag) = value, let drag {
                    let base = resizeStartHeight ?? layout.videoHeight
                    let finalHeight = PlayerStageHeightMath.clampHeight(
                        base + drag.translation.height,
                        containerHeight: containerSize.height
                    )
                    onResizeStageEnded(finalHeight)
                }
                resizeStartHeight = nil
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    isResizeActive = false
                }
            }

        return ZStack {
            Rectangle()
                .fill(active ? theme.brand.opacity(0.16) : theme.ground)
                .frame(height: active ? 22 : 18)

            Capsule()
                .fill(active ? theme.brand : theme.dim.opacity(0.48))
                .frame(width: active ? 56 : 38, height: active ? 5.5 : 4)
                .scaleEffect(active ? 1.06 : 1.0)
                .shadow(color: active ? theme.brand.opacity(0.42) : .clear, radius: 5, y: 0)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(active ? theme.brand.opacity(0.45) : theme.line)
                .frame(height: active ? 1 : 0.5)
        }
        .contentShape(Rectangle())
        .accessibilityLabel(copy.resizeVideoHandle)
        .onTapGesture(count: 2) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onResizeStageReset()
        }
        .gesture(longPressThenDrag)
        .onChange(of: resizeGestureAlive) { _, alive in
            if !alive && isResizeActive {
                resizeStartHeight = nil
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    isResizeActive = false
                }
            }
        }
    }

    @ViewBuilder
    private var transcriptOrEmpty: some View {
        if sentences.isEmpty {
            ContentUnavailableView(copy.noCaptions, systemImage: "captions.bubble")
        } else {
            transcriptStream
        }
    }

    private func inspectorView(sentence cur: Sentence, isDualStudio: Bool) -> some View {
        let isMasked = maskAll && !revealedIndices.contains(cur.index)
        return ActiveSentenceInspectorView(
            sentence: cur,
            tokens: currentTokens,
            totalCount: sentences.count,
            playbackTime: playbackTime,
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
            isCompactHeight: layout.isCompactHeight,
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
    let onToggleSubtitles: () -> Void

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
            Button("") { onToggleSubtitles() }
                .keyboardShortcut("c", modifiers: [])
        }
        .labelsHidden()
        .frame(width: 0, height: 0)
        .opacity(0.001)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct VideoDetailSheetsModifier: ViewModifier {
    let session: PlayerSession
    let item: MirrorItemView?
    let captionTrack: CaptionTrackInfo?
    let mediaURL: URL?
    let rawCues: [CaptionCue]
    let sentences: [Sentence]
    let notes: [Int: String]
    let theme: EarTheme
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
                FullscreenPlayerView(
                    session: session,
                    item: item,
                    theme: theme,
                    copy: copy
                )
            }
    }
}
