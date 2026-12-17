import AppKit
import SwiftUI

/// Intensive listening Subtitle Studio panel with Blind Flow, Loop Dojo,
/// single-sentence pause, sentence segmentation picker, bilingual toggle, and Raw Subtitles modal.
struct SubtitleStudioView: View {
    @Environment(\.colorScheme) private var colorScheme
    let controller: PlayerController

    @State private var showRawSubtitles = false
    @State private var copiedSentenceIndex: Int?

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(spacing: 0) {
            studioHeader(theme: theme)

            if controller.sentences.isEmpty {
                ContentUnavailableView {
                    Label(String(localized: "studio.no_subtitles_title"), systemImage: "captions.bubble")
                } description: {
                    Text(String(localized: "studio.no_subtitles_subtitle"))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                sentenceList(theme: theme)
            }
        }
        .background(theme.groupedGround)
        .sheet(isPresented: $showRawSubtitles) {
            RawSubtitlesSheet(
                title: controller.entry?.title ?? "",
                track: controller.captionTrack,
                cues: controller.rawCues
            )
        }
    }

    private func studioHeader(theme: EarTheme) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                // Blind Flow toggle
                TogglePillButton(
                    title: String(localized: "studio.blind_flow"),
                    systemImage: controller.maskAll ? "eye.slash.fill" : "eye",
                    isActive: controller.maskAll,
                    tint: theme.brand
                ) {
                    controller.toggleMaskAll()
                }
                .help(String(localized: "studio.blind_flow_hint"))

                // Single-sentence pause
                TogglePillButton(
                    title: String(localized: "studio.sentence_pause"),
                    systemImage: "pause.circle",
                    isActive: controller.sentencePause,
                    tint: theme.amber
                ) {
                    controller.toggleSentencePause()
                }
                .help(String(localized: "studio.sentence_pause_hint"))

                // Loop Dojo
                TogglePillButton(
                    title: String(localized: "studio.loop_dojo"),
                    systemImage: "repeat.1",
                    isActive: controller.loopSentence,
                    tint: theme.ready
                ) {
                    controller.toggleLoopSentence()
                }
                .help(String(localized: "studio.loop_dojo_hint"))

                Spacer()

                // Raw subtitles modal button
                Button {
                    showRawSubtitles = true
                } label: {
                    Image(systemName: "doc.plaintext")
                }
                .buttonStyle(.borderless)
                .disabled(controller.rawCues.isEmpty)
                .help(String(localized: "studio.raw_subtitles"))
            }

            HStack(spacing: 8) {
                Picker(
                    String(localized: "studio.sentence_length"),
                    selection: Binding(
                        get: { controller.sentenceLengthPreset },
                        set: { controller.setSentenceLengthPreset($0) }
                    )
                ) {
                    Text(String(localized: "studio.length.short")).tag(SentenceLengthPreset.short)
                    Text(String(localized: "studio.length.medium")).tag(SentenceLengthPreset.medium)
                    Text(String(localized: "studio.length.long")).tag(SentenceLengthPreset.long)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)

                if controller.hasSecondaryCaptions {
                    TogglePillButton(
                        title: String(localized: "studio.bilingual"),
                        systemImage: "character.book.closed",
                        isActive: controller.showBilingual,
                        tint: theme.brand
                    ) {
                        controller.toggleBilingual()
                    }
                }

                Spacer(minLength: 0)

                if !controller.sentences.isEmpty {
                    Text("\(controller.activeIndex + 1) / \(controller.sentences.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(theme.well)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.line).frame(height: 1)
        }
    }

    private func sentenceList(theme: EarTheme) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(controller.sentences) { sentence in
                        let isActive = sentence.index == controller.activeIndex
                        let isMasked = controller.isSentenceMasked(sentence)

                        SentenceRowView(
                            sentence: sentence,
                            isActive: isActive,
                            isMasked: isMasked,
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
}

private struct SentenceRowView: View {
    let sentence: Sentence
    let isActive: Bool
    let isMasked: Bool
    let showBilingual: Bool
    let justCopied: Bool
    let theme: EarTheme
    let onPlay: () -> Void
    let onToggleReveal: () -> Void
    let onCopy: () -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(CaptionPlayback.formatTime(sentence.startMs))
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundStyle(isActive ? theme.brand : .secondary)

                Text(sentence.difficulty.rawValue)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(difficultyColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(difficultyColor.opacity(0.14), in: Capsule())

                Text("\(sentence.wpm) wpm")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)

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
                            .foregroundStyle(justCopied ? theme.ready : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .help(String(localized: "studio.copy_sentence"))
                }
            }

            if isMasked {
                Text(CaptionPlayback.displaySentenceText(sentence.text, isMasked: true, isRevealed: false))
                    .font(.body)
                    .foregroundStyle(.secondary.opacity(0.55))
                    .lineSpacing(3)
                    .textSelection(.disabled)
            } else {
                Text(sentence.text)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .lineSpacing(3)
                    .textSelection(.enabled)

                if showBilingual, let secondary = sentence.secondaryText, !secondary.isEmpty {
                    Text(secondary)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineSpacing(2)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isActive ? theme.brandSoft : (isHovered ? theme.well : theme.card))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isActive ? theme.brand.opacity(0.6) : theme.line, lineWidth: isActive ? 1.5 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onPlay)
        .onHover { isHovered = $0 }
    }

    private var difficultyColor: Color {
        switch sentence.difficulty {
        case .easy: return theme.ready
        case .optimal: return theme.brand
        case .hard: return theme.amber
        }
    }
}

private struct TogglePillButton: View {
    let title: String
    let systemImage: String
    let isActive: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
                Text(title)
                    .font(.caption.weight(.medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(isActive ? .white : .secondary)
            .background(
                Capsule().fill(isActive ? tint : Color.primary.opacity(0.08))
            )
        }
        .buttonStyle(.plain)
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
