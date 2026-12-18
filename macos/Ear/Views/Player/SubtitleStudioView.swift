import AppKit
import SwiftUI

/// Dual-Zone Subtitle Studio (`09-desktop` 03a/03b):
/// - In `.stacked` layout: horizontal split (transcript stream left + active sentence inspector right).
/// - In `.side` layout: vertical split (transcript stream top + active sentence inspector bottom).
struct SubtitleStudioView: View {
    @Environment(\.colorScheme) private var colorScheme
    let controller: PlayerController
    let layoutMode: PlayerLayoutMode

    @State private var showRawSubtitles = false
    @State private var copiedSentenceIndex: Int?
    @State private var bookmarkedIndices: Set<Int> = []
    @State private var notesByIndex: [Int: String] = [:]
    @State private var starredWordsByIndex: [Int: Set<Int>] = [:]
    @State private var revealedWordsByIndex: [Int: Set<Int>] = [:]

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
        .onChange(of: videoId) { _, newId in
            revealedWordsByIndex = [:]
            starredWordsByIndex = [:]
            loadStudyState(for: newId)
        }
        .onChange(of: bookmarkedIndices) { _, newValue in
            saveBookmarks(newValue, for: videoId)
        }
        .onChange(of: notesByIndex) { _, newValue in
            saveNotes(newValue, for: videoId)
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
            isMasked: masked,
            showBilingual: controller.showBilingual,
            sentenceLengthPreset: controller.sentenceLengthPreset,
            hasRawCues: !controller.rawCues.isEmpty,
            bookmarkedIndices: $bookmarkedIndices,
            notesByIndex: $notesByIndex,
            starredWordsByIndex: $starredWordsByIndex,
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

    // MARK: - Local Study State Persistence

    private func loadStudyState(for id: String) {
        guard !id.isEmpty else {
            bookmarkedIndices = []
            notesByIndex = [:]
            return
        }
        let defaults = UserDefaults.standard
        if let savedBookmarks = defaults.array(forKey: "ear.bookmarks.\(id)") as? [Int] {
            bookmarkedIndices = Set(savedBookmarks)
        } else {
            bookmarkedIndices = []
        }
        if let data = defaults.data(forKey: "ear.notes.\(id)"),
           let decoded = try? JSONDecoder().decode([Int: String].self, from: data) {
            notesByIndex = decoded
        } else {
            notesByIndex = [:]
        }
    }

    private func saveBookmarks(_ set: Set<Int>, for id: String) {
        guard !id.isEmpty else { return }
        UserDefaults.standard.set(Array(set).sorted(), forKey: "ear.bookmarks.\(id)")
    }

    private func saveNotes(_ dict: [Int: String], for id: String) {
        guard !id.isEmpty else { return }
        if let data = try? JSONEncoder().encode(dict) {
            UserDefaults.standard.set(data, forKey: "ear.notes.\(id)")
        }
    }
}

private struct SentenceRowView: View {
    let sentence: Sentence
    let isActive: Bool
    let isMasked: Bool
    let isBookmarked: Bool
    let hasNote: Bool
    let showBilingual: Bool
    let justCopied: Bool
    let theme: EarTheme
    let onPlay: () -> Void
    let onToggleReveal: () -> Void
    let onCopy: () -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(CaptionPlayback.formatTime(sentence.startMs))
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundStyle(isActive ? theme.brand : theme.muted)

                if isBookmarked {
                    Image(systemName: "star.fill")
                        .font(.system(size: 9))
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
                        Image(systemName: isMasked ? "eye" : "eye.slash")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                    .help(isMasked ? String(localized: "studio.reveal_sentence") : String(localized: "studio.hide_sentence"))

                    Button(action: onCopy) {
                        Image(systemName: justCopied ? "checkmark" : "doc.on.doc")
                            .font(.caption)
                            .foregroundStyle(justCopied ? theme.ready : theme.muted)
                    }
                    .buttonStyle(.borderless)
                    .help(String(localized: "studio.copy_sentence"))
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
    let title: String
    let track: LocalCaptionTrack?
    let cues: [CaptionCue]

    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "studio.raw_subtitles"))
                        .font(.headline)
                    if let track {
                        Text("\(track.name) (\(track.lang)) · \(cues.count)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    let allText = cues.map {
                        "[\(CaptionPlayback.formatTime($0.startMs))] \($0.text)"
                    }.joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(allText, forType: .string)
                    copied = true
                } label: {
                    Label(
                        copied ? String(localized: "studio.copied") : String(localized: "studio.copy_all"),
                        systemImage: copied ? "checkmark" : "doc.on.doc"
                    )
                }
                .buttonStyle(.bordered)

                Button(String(localized: "action.dismiss")) {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(16)

            Divider()

            ScrollView {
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
        .frame(minWidth: 520, minHeight: 420)
    }
}
