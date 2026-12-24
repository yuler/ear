import AVFoundation
import SwiftUI
import UIKit

/// Renders the study panes (resize handle, active sentence inspector, transcript stream)
/// around the persistent `VideoStageView` hosted by `VideoDetailView`.
struct VideoDetailStudioPane: View {
    let layout: PlayerLayout
    let safeAreaInsets: EdgeInsets
    let containerSize: CGSize
    let item: MirrorItemView?
    let upNextItems: [MirrorItemView]
    let engine: MirrorEngine
    let mediaAspect: Double?
    let currentSentence: Sentence?
    let currentTokens: [String]
    let sentences: [Sentence]
    let activeIndex: Int
    let playbackTime: PlaybackTimeState
    let isPlaying: Bool
    let maskAll: Bool
    let showBilingual: Bool
    let hasSecondaryCaptions: Bool
    let revealedIndices: Set<Int>
    let revealedWords: Set<String>
    let selectedWord: SelectedWord?
    let studyState: VideoStudyState
    /// Transcript toggle in the stage bottom bar; off swaps inspector + transcript for video info + Up Next.
    let showTranscript: Bool
    let theme: EarTheme
    let copy: AppCopy

    let onWordPress: (Sentence, Int, String, Bool) -> Void
    let onClearWord: () -> Void
    let onStarWord: (String) -> Void
    let onToggleBookmark: (Int) -> Void
    let onToggleReveal: (Int) -> Void
    let onToggleMask: () -> Void
    let onToggleBilingual: () -> Void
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
    let onSelectVideo: (String) -> Void

    private enum ResizeGesturePhase: Equatable {
        case inactive
        case pressing
        case dragging
    }

    @State private var resizeStartHeight: CGFloat?
    @State private var isResizeActive = false
    @GestureState private var resizePhase: ResizeGesturePhase = .inactive

    private var stageReservedHeight: CGFloat {
        layout.videoHeight + safeAreaInsets.top
    }

    /// Inspector sentence; nil while the transcript is off so every layout hides the inspector.
    private var activeSentence: Sentence? { showTranscript ? currentSentence : nil }

    private var safeContentHeight: CGFloat {
        max(0, containerSize.height - safeAreaInsets.top - safeAreaInsets.bottom)
    }

    var body: some View {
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

    /// Landscape 2-column split (16:9 video):
    /// Left: Video placeholder + Inspector | Right: Full-height Transcript Stream.
    private var side169Layout: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Color.clear
                    .frame(width: layout.videoWidth, height: stageReservedHeight)
                    .allowsHitTesting(false)

                if let cur = activeSentence {
                    ScrollView {
                        inspectorView(sentence: cur, isDualStudio: true)
                            .padding(.bottom, safeAreaInsets.bottom)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.ground)
                } else if showTranscript {
                    ContentUnavailableView(copy.noCaptions, systemImage: "captions.bubble")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.ground)
                } else {
                    theme.ground
                }
            }
            .frame(width: layout.mainWidth, height: containerSize.height)

            Rectangle().fill(theme.line).frame(width: 0.5)

            transcriptOrEmpty
                .padding(.top, safeAreaInsets.top)
                .frame(width: max(0, layout.subtitleWidth - 0.5), height: containerSize.height)
                .background(theme.ground)
        }
        .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
    }

    /// Landscape 2-column split (9:16 portrait video):
    /// Left: Full-height Video placeholder | Right: Transcript Stream (top) + Inspector (bottom).
    private var side916Layout: some View {
        HStack(spacing: 0) {
            Color.clear
                .frame(width: layout.mainWidth, height: containerSize.height)
                .allowsHitTesting(false)

            Rectangle().fill(theme.line).frame(width: 0.5)

            VStack(spacing: 0) {
                transcriptOrEmpty(bottomInset: activeSentence == nil ? safeAreaInsets.bottom : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let cur = activeSentence {
                    Rectangle().fill(theme.line).frame(height: 0.5)

                    ViewThatFits(in: .vertical) {
                        inspectorView(
                            sentence: cur,
                            isDualStudio: true,
                            pinnedToBottom: true
                        )
                        .frame(maxWidth: .infinity)

                        ScrollView {
                            inspectorView(
                                sentence: cur,
                                isDualStudio: true,
                                pinnedToBottom: true
                            )
                        }
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: layout.rightInspectorMaxHeight)
                    }
                }
            }
            .padding(.top, safeAreaInsets.top)
            .frame(width: max(0, layout.subtitleWidth - 0.5), height: containerSize.height)
            .background(theme.ground)
        }
        .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
    }

    /// Portrait large screen (iPad Portrait / Duo Inner Portrait) with 9:16 portrait video:
    /// Top band: Video placeholder (left) + Inspector (right) | Bottom: Full-width Transcript.
    private var stacked916TopBandLayout: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear
                    .frame(width: layout.videoWidth, height: layout.topBandHeight + safeAreaInsets.top)
                    .allowsHitTesting(false)

                Rectangle().fill(theme.line).frame(width: 0.5)

                if let cur = activeSentence {
                    ScrollView {
                        inspectorView(sentence: cur, isDualStudio: true)
                    }
                    .padding(.top, safeAreaInsets.top)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.ground)
                } else if showTranscript {
                    ContentUnavailableView(copy.noCaptions, systemImage: "captions.bubble")
                        .padding(.top, safeAreaInsets.top)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.ground)
                } else {
                    theme.ground
                }
            }
            .frame(width: containerSize.width, height: layout.topBandHeight + safeAreaInsets.top)

            Rectangle().fill(theme.line).frame(height: 0.5)

            transcriptOrEmpty
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(theme.ground)
        }
        .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
    }

    /// Vertical flow: Video placeholder -> Resize Handle -> Transcript -> Bottom-fixed Inspector.
    private var stackedVerticalLayout: some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(width: layout.videoWidth, height: stageReservedHeight)
                .allowsHitTesting(false)

            if !layout.isDualStudio {
                videoResizeHandle
            }

            if let cur = activeSentence {
                transcriptStream(bottomInset: 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                inspectorView(
                    sentence: cur,
                    isDualStudio: layout.isDualStudio,
                    pinnedToBottom: true
                )
                .background(theme.ground)
                .overlay(alignment: .top) {
                    if layout.isDualStudio {
                        Rectangle().fill(theme.line).frame(height: 0.5)
                    }
                }
            } else {
                NoCaptionsUpNextView(
                    item: item,
                    upNextItems: upNextItems,
                    engine: engine,
                    bottomInset: safeAreaInsets.bottom,
                    showsNoCaptionsNote: sentences.isEmpty,
                    theme: theme,
                    copy: copy,
                    onSelectVideo: onSelectVideo
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
    }

    private var videoResizeHandle: some View {
        let active = isResizeActive
        let longPressThenDrag = LongPressGesture(minimumDuration: 0.2, maximumDistance: 14)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .updating($resizePhase) { value, state, _ in
                switch value {
                case .first(true):
                    state = .pressing
                case .second(true, _):
                    state = .dragging
                default:
                    state = .inactive
                }
            }
            .onChanged { value in
                guard case .second(true, let drag?) = value else { return }
                let base = resizeStartHeight ?? layout.videoHeight
                let proposed = PlayerStageHeightMath.clampHeight(
                    base + drag.translation.height,
                    containerHeight: safeContentHeight,
                    containerWidth: layout.videoWidth,
                    mediaAspect: mediaAspect
                )
                onResizeStageChanged(proposed)
            }
            .onEnded { value in
                guard case .second(true, let drag?) = value else { return }
                let base = resizeStartHeight ?? layout.videoHeight
                let finalHeight = PlayerStageHeightMath.clampHeight(
                    base + drag.translation.height,
                    containerHeight: safeContentHeight,
                    containerWidth: layout.videoWidth,
                    mediaAspect: mediaAspect
                )
                onResizeStageEnded(finalHeight)
            }

        return ZStack {
            Rectangle()
                .fill(active ? theme.brand.opacity(0.18) : theme.ground)
                .frame(height: 22)

            Capsule()
                .fill(active ? theme.brand : theme.dim.opacity(0.5))
                .frame(width: active ? 64 : 38, height: active ? 5.5 : 4)
                .scaleEffect(active ? 1.06 : 1.0)
                .shadow(color: active ? theme.brand.opacity(0.45) : .clear, radius: 5, y: 0)
        }
        .overlay(alignment: .top) {
            if active {
                Rectangle()
                    .fill(theme.brand.opacity(0.5))
                    .frame(height: 1)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(active ? theme.brand.opacity(0.5) : theme.line)
                .frame(height: active ? 1 : 0.5)
        }
        .contentShape(Rectangle())
        .accessibilityLabel(copy.resizeVideoHandle)
        .onChange(of: resizePhase) { oldPhase, newPhase in
            if newPhase == .dragging && oldPhase != .dragging {
                resizeStartHeight = layout.videoHeight
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                withAnimation(.spring(response: 0.18, dampingFraction: 0.78)) {
                    isResizeActive = true
                }
            } else if newPhase != .dragging && isResizeActive {
                resizeStartHeight = nil
                withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                    isResizeActive = false
                }
            }
        }
        .onTapGesture(count: 2) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onResizeStageReset()
        }
        .gesture(longPressThenDrag)
    }

    @ViewBuilder
    private var transcriptOrEmpty: some View {
        transcriptOrEmpty(bottomInset: safeAreaInsets.bottom)
    }

    @ViewBuilder
    private func transcriptOrEmpty(bottomInset: CGFloat) -> some View {
        if sentences.isEmpty || !showTranscript {
            NoCaptionsUpNextView(
                item: item,
                upNextItems: upNextItems,
                engine: engine,
                bottomInset: safeAreaInsets.bottom,
                showsNoCaptionsNote: sentences.isEmpty,
                theme: theme,
                copy: copy,
                onSelectVideo: onSelectVideo
            )
        } else {
            transcriptStream(bottomInset: bottomInset)
        }
    }

    private func inspectorView(
        sentence cur: Sentence,
        isDualStudio: Bool,
        pinnedToBottom: Bool = false
    ) -> some View {
        let isMasked = maskAll && !revealedIndices.contains(cur.index)
        return ActiveSentenceInspectorView(
            sentence: cur,
            tokens: currentTokens,
            totalCount: sentences.count,
            playbackTime: playbackTime,
            isPlaying: isPlaying,
            masked: isMasked,
            showBilingual: showBilingual,
            selectedWord: selectedWord,
            revealedWords: revealedWords,
            isBookmarked: studyState.bookmarkedIndices.contains(cur.index),
            isWordStarred: { studyState.isWordStarred($0) },
            noteText: studyState.notes[cur.index] ?? "",
            isDualStudio: isDualStudio,
            inlineNoteEditing: isDualStudio,
            isCompactHeight: layout.isCompactHeight,
            pinnedToBottom: pinnedToBottom,
            bottomInset: pinnedToBottom ? safeAreaInsets.bottom : 0,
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

    private func transcriptStream(bottomInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            transcriptHeader
            transcriptList(bottomInset: bottomInset)
        }
    }

    /// Thin header above the transcript list; hosts the pane-wide blind mask icon button.
    private var transcriptHeader: some View {
        HStack(spacing: 8) {
            Text(copy.transcript)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if hasSecondaryCaptions {
                Button {
                    onToggleBilingual()
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    Image("languages")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 14, height: 14)
                        .foregroundStyle(showBilingual ? theme.brand : .secondary)
                        .frame(width: 28, height: 24)
                        .background(
                            showBilingual ? theme.brandSoft : .clear,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copy.toggleBilingual)
                .accessibilityValue(showBilingual ? Text(verbatim: "bilingual") : Text(verbatim: "primary"))
            }
            Button {
                onToggleMask()
                UISelectionFeedbackGenerator().selectionChanged()
            } label: {
                Image(systemName: maskAll ? "eye.slash.fill" : "eye")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(maskAll ? theme.brand : .secondary)
                    .frame(width: 28, height: 24)
                    .background(maskAll ? theme.brandSoft : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy.blindMask)
            .accessibilityValue(maskAll ? Text(verbatim: "on") : Text(verbatim: "off"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .frame(minHeight: 32)
        .background(theme.ground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.line).frame(height: 0.5)
        }
    }

    private func transcriptList(bottomInset: CGFloat) -> some View {
        TranscriptStreamView(
            sentences: sentences,
            activeIndex: activeIndex,
            maskAll: maskAll,
            showBilingual: showBilingual,
            revealedIndices: revealedIndices,
            bookmarkedIndices: studyState.bookmarkedIndices,
            notes: studyState.notes,
            bottomInset: bottomInset,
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
    let onToggleBilingual: () -> Void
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
            Button("") { onToggleBilingual() }
                .keyboardShortcut("b", modifiers: [])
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
    let appColorScheme: ColorScheme
    let copy: AppCopy
    @Binding var infoPresented: Bool
    @Binding var rawSubsPresented: Bool
    @Binding var noteSheetSentence: Sentence?
    let onSaveNote: (Int, String) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $infoPresented) {
                if let item {
                    VideoInfoSheetView(item: item, captionTrack: captionTrack, mediaURL: mediaURL, copy: copy)
                        .environment(\.colorScheme, appColorScheme)
                        .preferredColorScheme(appColorScheme)
                }
            }
            .sheet(isPresented: $rawSubsPresented) {
                RawSubtitlesSheetView(cues: rawCues, sentences: sentences, copy: copy)
                    .environment(\.colorScheme, appColorScheme)
                    .preferredColorScheme(appColorScheme)
            }
            .sheet(item: $noteSheetSentence) { sentence in
                NoteEditorSheetView(
                    sentence: sentence,
                    initialText: notes[sentence.index] ?? "",
                    copy: copy
                ) { updated in
                    onSaveNote(sentence.index, updated)
                }
                .environment(\.colorScheme, appColorScheme)
                .preferredColorScheme(appColorScheme)
            }
    }
}
