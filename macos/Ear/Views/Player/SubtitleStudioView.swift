import AppKit
import SwiftUI

/// Dual-Zone Subtitle Studio (`09-desktop` 03a/03b):
/// - In `.stacked` layout: horizontal split (transcript stream left + active sentence inspector right).
/// - In `.side` layout: vertical split (transcript stream top + active sentence inspector bottom).
struct SubtitleStudioView: View {
    @Environment(\.colorScheme) private var colorScheme
    let controller: PlayerController
    let settings: AppSettings
    let layoutMode: PlayerLayoutMode
    var isCompact: Bool = false

    @State private var showRawSubtitles = false
    @State private var copiedSentenceIndex: Int?
    @State private var bookmarkedIndices: Set<Int> = []
    @State private var notesByIndex: [Int: String] = [:]
    @State private var starredWords: Set<String> = []
    @State private var revealedWordsByIndex: [Int: Set<Int>] = [:]
    @State private var isHydratingStudyState = false
    @State private var lastPersistedNotes: [Int: String] = [:]
    @State private var noteSaveTask: Task<Void, Never>?

    private var videoId: String {
        controller.entry?.videoId ?? ""
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        Group {
            if controller.sentences.isEmpty {
                ContentUnavailableView {
                    Label(String(localized: "studio.no_subtitles_title"), systemImage: "captions.bubble")
                } description: {
                    Text(String(localized: "studio.no_subtitles_subtitle"))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(theme.ground)
            } else if layoutMode == .stacked {
                stackedSplit(theme: theme)
            } else {
                sideSplit(theme: theme)
            }
        }
        .background(theme.ground)
        .onAppear {
            loadStudyState(for: videoId)
        }
        .onChange(of: videoId) { oldId, newId in
            flushPendingNoteSave(for: oldId)
            revealedWordsByIndex = [:]
            starredWords = []
            loadStudyState(for: newId)
        }
        .onDisappear {
            flushPendingNoteSave(for: videoId)
        }
        .onChange(of: bookmarkedIndices) { oldValue, newValue in
            guard !isHydratingStudyState, !videoId.isEmpty else { return }
            _ = controller.resolvedStudyStore.updateBookmarks(
                videoId: videoId,
                previous: oldValue,
                current: newValue
            )
        }
        .onChange(of: notesByIndex) { _, newValue in
            guard !isHydratingStudyState, !videoId.isEmpty else { return }
            scheduleDebouncedNoteSave(newValue, for: videoId)
        }
        .onChange(of: starredWords) { oldValue, newValue in
            guard !isHydratingStudyState, !videoId.isEmpty else { return }
            _ = controller.resolvedStudyStore.updateStarredWords(
                videoId: videoId,
                previous: oldValue,
                current: newValue
            )
        }
        .sheet(isPresented: $showRawSubtitles) {
            RawSubtitlesSheet(
                title: controller.entry?.title ?? "",
                track: controller.captionTrack,
                cues: controller.rawCues
            )
        }
    }

    private func stackedSplit(theme: EarTheme) -> some View {
        HSplitView {
            transcriptStream(theme: theme)
                .frame(minWidth: 260, maxWidth: .infinity, maxHeight: .infinity)
            inspectorPane
                .frame(minWidth: 280, idealWidth: 380, maxWidth: 540, maxHeight: .infinity)
        }
    }

    private func sideSplit(theme: EarTheme) -> some View {
        VSplitView {
            transcriptStream(theme: theme)
                .frame(maxWidth: .infinity, minHeight: 180, maxHeight: .infinity)
            inspectorPane
                .frame(minHeight: 180, idealHeight: 240, maxHeight: 360)
        }
    }

    private var inspectorPane: some View {
        let cur = controller.currentSentence
        let masked = cur.map { controller.isSentenceMasked($0) } ?? false

        return ActiveSentenceInspectorView(
            videoId: videoId,
            sentence: cur,
            totalCount: controller.sentences.count,
            currentTimeMs: Int64(controller.currentTimeSec * 1000),
            isPlaying: controller.isPlaying,
            isCompact: isCompact,
            isMasked: masked,
            showBilingual: controller.showBilingual,
            sentenceLengthPreset: controller.sentenceLengthPreset,
            hasRawCues: !controller.rawCues.isEmpty,
            bookmarkedIndices: $bookmarkedIndices,
            notesByIndex: $notesByIndex,
            starredWords: $starredWords,
            revealedWordsByIndex: $revealedWordsByIndex,
            onSelectLength: { controller.setSentenceLengthPreset($0) },
            onToggleRevealSentence: {
                if let cur {
                    controller.toggleRevealSentence(cur.index)
                }
            },
            onRepeatSentence: { controller.repeatCurrentSentence() },
            onOpenRawSubtitles: { showRawSubtitles = true }
        )
    }

    private func transcriptStream(theme: EarTheme) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(controller.sentences) { sentence in
                        let isActive = sentence.index == controller.activeIndex
                        let isMasked = controller.isSentenceMasked(sentence)

                        SentenceRowView(
                            sentence: sentence,
                            isActive: isActive,
                            isMasked: isMasked,
                            isBookmarked: bookmarkedIndices.contains(sentence.index),
                            hasNote: !(notesByIndex[sentence.index]?.isEmpty ?? true),
                            showBilingual: controller.showBilingual,
                            isCompact: isCompact,
                            justCopied: copiedSentenceIndex == sentence.index,
                            theme: theme,
                            onPlay: { controller.playSentence(sentence) },
                            onToggleReveal: { controller.toggleRevealSentence(sentence.index) },
                            onCopy: { copySentence(sentence) }
                        )
                        .id(sentence.index)
                    }
                }
                .padding(10)
            }
            .background(theme.ground)
            .onChange(of: controller.activeIndex) { _, newIndex in
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(newIndex, anchor: .center)
                }
            }
        }
    }

    private func copySentence(_ sentence: Sentence) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(sentence.text, forType: .string)
        copiedSentenceIndex = sentence.index
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            if copiedSentenceIndex == sentence.index {
                copiedSentenceIndex = nil
            }
        }
    }

    // MARK: - Unified Study State Persistence

    private func loadStudyState(for id: String) {
        isHydratingStudyState = true
        defer { isHydratingStudyState = false }

        guard !id.isEmpty else {
            bookmarkedIndices = []
            notesByIndex = [:]
            lastPersistedNotes = [:]
            starredWords = []
            return
        }
        let state = controller.resolvedStudyStore.load(videoId: id)
        bookmarkedIndices = state.activeBookmarkIndices
        let loadedNotes = state.activeNotes
        notesByIndex = loadedNotes
        lastPersistedNotes = loadedNotes
        starredWords = state.activeStarredWords
    }

    private func scheduleDebouncedNoteSave(_ currentNotes: [Int: String], for id: String) {
        noteSaveTask?.cancel()
        noteSaveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            let prev = lastPersistedNotes
            lastPersistedNotes = currentNotes
            _ = controller.resolvedStudyStore.updateNotes(
                videoId: id,
                previous: prev,
                current: currentNotes
            )
        }
    }

    private func flushPendingNoteSave(for id: String) {
        guard noteSaveTask != nil else { return }
        noteSaveTask?.cancel()
        noteSaveTask = nil
        guard !id.isEmpty, notesByIndex != lastPersistedNotes else { return }
        let prev = lastPersistedNotes
        lastPersistedNotes = notesByIndex
        _ = controller.resolvedStudyStore.updateNotes(
            videoId: id,
            previous: prev,
            current: notesByIndex
        )
    }
}

private struct SentenceRowView: View {
    let sentence: Sentence
    let isActive: Bool
    let isMasked: Bool
    let isBookmarked: Bool
    let hasNote: Bool
    let showBilingual: Bool
    let isCompact: Bool
    let justCopied: Bool
    let theme: EarTheme
    let onPlay: () -> Void
    let onToggleReveal: () -> Void
    let onCopy: () -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if !isCompact || isHovered || isActive || isBookmarked || hasNote {
                HStack(spacing: 6) {
                    if !isCompact {
                        Text(CaptionPlayback.formatTime(sentence.startMs))
                            .font(.caption2.monospacedDigit().weight(.medium))
                            .foregroundStyle(isActive ? theme.brand : theme.muted)
                    }

                    if isBookmarked {
                        EarIcon(.bookmark, size: 10)
                            .foregroundStyle(theme.amber)
                    }

                    if hasNote {
                        Image(systemName: "note.text")
                            .font(.system(size: 9))
                            .foregroundStyle(theme.brand)
                    }

                    Spacer()

                    if isHovered || isActive {
                        Button(action: onToggleReveal) {
                            EarIcon(isMasked ? .eye : .eyeOff, size: 12)
                                .foregroundStyle(theme.muted)
                        }
                        .buttonStyle(.borderless)
                        .help(isMasked ? L("studio.reveal_sentence") : L("studio.hide_sentence"))

                        Button(action: onCopy) {
                            EarIcon(justCopied ? .check : .clipboard, size: 12)
                                .foregroundStyle(justCopied ? theme.ready : theme.muted)
                        }
                        .buttonStyle(.borderless)
                        .help(L("studio.copy_sentence"))
                    }
                }
            }

            if isMasked {
                Text(CaptionPlayback.displaySentenceText(sentence.text, isMasked: true, isRevealed: false))
                    .font(.system(size: 13))
                    .foregroundStyle(theme.dim)
                    .lineSpacing(2)
                    .textSelection(.disabled)
            } else {
                Text(sentence.text)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.foreground)
                    .lineSpacing(2)
                    .textSelection(.enabled)

                if showBilingual, let secondary = sentence.secondaryText, !secondary.isEmpty {
                    Text(secondary)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.muted)
                        .lineSpacing(2)
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isActive ? theme.brandSoft : (isHovered ? theme.well : theme.card))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isActive ? theme.brand.opacity(0.6) : theme.line, lineWidth: isActive ? 1.2 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onPlay)
        .onHover { isHovered = $0 }
    }
}

private struct RawSubtitlesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let track: LocalCaptionTrack?
    let cues: [CaptionCue]

    @State private var mode: RawMode = .cues
    @State private var copied = false

    private enum RawMode: String, CaseIterable {
        case cues
        case json
    }

    private var jsonText: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(cues),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "[]"
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("studio.raw_subtitles"))
                        .font(.headline)
                    if let track {
                        Text("\(track.name) (\(track.lang)) · \(cues.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                // Cues / JSON segmented switcher (`desktop/views/RawSubtitlesModal.tsx`)
                HStack(spacing: 2) {
                    ForEach(RawMode.allCases, id: \.self) { tab in
                        let isOn = mode == tab
                        Button {
                            mode = tab
                            copied = false
                        } label: {
                            Text(tab == .cues ? L("player.raw.cues") : L("player.raw.json"))
                                .font(.system(size: 11.5, weight: .medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .foregroundStyle(isOn ? theme.foreground : theme.muted)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(isOn ? theme.card : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(theme.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.line, lineWidth: 1))

                Button {
                    let payload: String = mode == .json
                        ? jsonText
                        : cues.map { "[\(CaptionPlayback.formatTime($0.startMs))] \($0.text)" }.joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(payload, forType: .string)
                    copied = true
                } label: {
                    HStack(spacing: 5) {
                        EarIcon(copied ? .check : .clipboard, size: 12)
                        Text(copied ? L("studio.copied") : L("studio.copy_all"))
                    }
                }
                .buttonStyle(.bordered)

                Button(L("action.dismiss")) {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(16)

            Divider()

            ScrollView {
                if mode == .json {
                    Text(jsonText)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(theme.foreground)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(16)
                } else {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(cues) { cue in
                            HStack(alignment: .top, spacing: 10) {
                                Text(CaptionPlayback.formatTime(cue.startMs))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 44, alignment: .trailing)
                                Text(cue.text)
                                    .font(.callout)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(minWidth: 680, minHeight: 480)
    }
}
