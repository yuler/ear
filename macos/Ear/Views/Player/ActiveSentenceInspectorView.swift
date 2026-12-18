import SwiftUI

/// Active sentence inspector card for the Dual-Zone Subtitle Studio (`09-desktop` 03a/03b).
/// Supports word-level reveal in blind-listen mode, word starring, sentence bookmarks, notes, and raw subtitles.
struct ActiveSentenceInspectorView: View {
    @Environment(\.colorScheme) private var colorScheme

    let videoId: String
    let sentence: Sentence?
    let totalCount: Int
    let isMasked: Bool
    let showBilingual: Bool
    let sentenceLengthPreset: SentenceLengthPreset
    let hasRawCues: Bool

    @Binding var bookmarkedIndices: Set<Int>
    @Binding var notesByIndex: [Int: String]
    @Binding var starredWordsByIndex: [Int: Set<Int>]
    @Binding var revealedWordsByIndex: [Int: Set<Int>]

    let onSelectLength: (SentenceLengthPreset) -> Void
    let onToggleRevealSentence: () -> Void
    let onRepeatSentence: () -> Void
    let onOpenRawSubtitles: () -> Void

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(alignment: .leading, spacing: 10) {
            if let sentence {
                inspectorHeader(sentence, theme: theme)

                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        wordTokensView(sentence, theme: theme)

                        if showBilingual, !isMasked,
                           let secondary = sentence.secondaryText,
                           !secondary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(secondary)
                                .font(.system(size: 13))
                                .foregroundStyle(theme.muted)
                                .lineSpacing(3)
                                .padding(.top, 2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Spacer(minLength: 0)

                noteField(for: sentence.index, theme: theme)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "text.quote")
                        .font(.title3)
                        .foregroundStyle(theme.dim)
                    Text(String(localized: "studio.no_subtitles_title"))
                        .font(.caption)
                        .foregroundStyle(theme.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(12)
        .background(theme.raised)
    }

    private func inspectorHeader(_ sentence: Sentence, theme: EarTheme) -> some View {
        let isBookmarked = bookmarkedIndices.contains(sentence.index)

        return HStack(spacing: 8) {
            Text("#\(sentence.index + 1) / \(totalCount)")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(theme.brand)

            Text(sentence.difficulty.rawValue)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(difficultyColor(sentence.difficulty, theme: theme))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(difficultyColor(sentence.difficulty, theme: theme).opacity(0.14), in: Capsule())

            Text("\(sentence.wpm) wpm")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(theme.dim)

            Spacer(minLength: 4)

            // Sentence length segmented control
            HStack(spacing: 1) {
                ForEach(SentenceLengthPreset.allCases, id: \.self) { preset in
                    let isOn = sentenceLengthPreset == preset
                    Button {
                        onSelectLength(preset)
                    } label: {
                        Text(lengthShortLabel(preset))
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .foregroundStyle(isOn ? theme.foreground : theme.muted)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(isOn ? theme.card : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(theme.well, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(theme.line, lineWidth: 1))

            Button(action: onRepeatSentence) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.muted)
                    .frame(width: 24, height: 24)
                    .background(theme.well, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(String(localized: "player.repeat_sentence"))

            Button(action: onToggleRevealSentence) {
                Image(systemName: isMasked ? "eye" : "eye.slash")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isMasked ? theme.brand : theme.muted)
                    .frame(width: 24, height: 24)
                    .background(isMasked ? theme.brandSoft : theme.well, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(isMasked ? String(localized: "studio.reveal_sentence") : String(localized: "studio.hide_sentence"))

            Button {
                if isBookmarked {
                    bookmarkedIndices.remove(sentence.index)
                } else {
                    bookmarkedIndices.insert(sentence.index)
                }
            } label: {
                Image(systemName: isBookmarked ? "star.fill" : "star")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isBookmarked ? theme.amber : theme.muted)
                    .frame(width: 24, height: 24)
                    .background(isBookmarked ? theme.amberSoft : theme.well, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(String(localized: "studio.bookmark_sentence"))

            Button(action: onOpenRawSubtitles) {
                Image(systemName: "doc.plaintext")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.muted)
                    .frame(width: 24, height: 24)
                    .background(theme.well, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!hasRawCues)
            .help(String(localized: "studio.raw_subtitles"))
        }
    }

    private func wordTokensView(_ sentence: Sentence, theme: EarTheme) -> some View {
        let words = sentence.text.split(separator: " ").map(String.init)
        let revealedSet = revealedWordsByIndex[sentence.index] ?? []
        let starredSet = starredWordsByIndex[sentence.index] ?? []

        return WordWrapLayout(horizontalSpacing: 5, verticalSpacing: 6) {
            ForEach(Array(words.enumerated()), id: \.offset) { offset, word in
                let isWordHidden = isMasked && !revealedSet.contains(offset)
                let isStarred = starredSet.contains(offset)

                Button {
                    if isWordHidden {
                        var set = revealedWordsByIndex[sentence.index] ?? []
                        set.insert(offset)
                        revealedWordsByIndex[sentence.index] = set
                    } else {
                        var set = starredWordsByIndex[sentence.index] ?? []
                        if set.contains(offset) {
                            set.remove(offset)
                        } else {
                            set.insert(offset)
                        }
                        starredWordsByIndex[sentence.index] = set
                    }
                } label: {
                    if isWordHidden {
                        Text(String(repeating: "•", count: max(3, min(word.count, 8))))
                            .font(.system(size: 14, weight: .medium, design: .monospaced))
                            .foregroundStyle(theme.dim)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(theme.well, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(theme.line, lineWidth: 1)
                            )
                    } else {
                        Text(word)
                            .font(.system(size: 14.5, weight: isStarred ? .semibold : .regular))
                            .foregroundStyle(isStarred ? theme.brand : theme.foreground)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2.5)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(isStarred ? theme.brandSoft : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(isStarred ? theme.brand.opacity(0.45) : Color.clear, lineWidth: 1)
                            )
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func noteField(for index: Int, theme: EarTheme) -> some View {
        let binding = Binding<String>(
            get: { notesByIndex[index] ?? "" },
            set: { newValue in
                if newValue.isEmpty {
                    notesByIndex.removeValue(forKey: index)
                } else {
                    notesByIndex[index] = newValue
                }
            }
        )

        return HStack(spacing: 6) {
            Image(systemName: "note.text")
                .font(.system(size: 11))
                .foregroundStyle(theme.dim)
            TextField(String(localized: "studio.note_placeholder"), text: binding)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(theme.foreground)
        }
        .padding(.horizontal, 9)
        .frame(height: 30)
        .background(theme.well, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
    }

    private func difficultyColor(_ difficulty: SentenceDifficulty, theme: EarTheme) -> Color {
        switch difficulty {
        case .easy: return theme.ready
        case .optimal: return theme.brand
        case .hard: return theme.amber
        }
    }

    private func lengthShortLabel(_ preset: SentenceLengthPreset) -> String {
        switch preset {
        case .short: return String(localized: "studio.length.short")
        case .medium: return String(localized: "studio.length.medium")
        case .long: return String(localized: "studio.length.long")
        }
    }
}

/// Simple wrapping flow layout for interactive sentence word tokens.
struct WordWrapLayout: Layout {
    var horizontalSpacing: CGFloat = 5
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += lineHeight + verticalSpacing
                lineHeight = 0
            }
            x += size.width + horizontalSpacing
            lineHeight = max(lineHeight, size.height)
        }

        return CGSize(width: maxWidth.isFinite ? maxWidth : x, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + verticalSpacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + horizontalSpacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
