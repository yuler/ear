import SwiftUI

struct SelectedWord: Equatable, Sendable {
    let sentenceIdx: Int
    let tokenIdx: Int
    let raw: String
}

struct ActiveSentenceInspectorView: View {
    let sentence: Sentence
    let tokens: [String]
    let totalCount: Int
    let playbackTime: PlaybackTimeState
    let isPlaying: Bool
    let masked: Bool
    let showBilingual: Bool
    let selectedWord: SelectedWord?
    let revealedWords: Set<String>
    let isBookmarked: Bool
    let isWordStarred: (String) -> Bool
    let noteText: String
    let isDualStudio: Bool
    let inlineNoteEditing: Bool
    var isCompactHeight: Bool = false
    var pinnedToBottom: Bool = false
    var bottomInset: CGFloat = 0
    let theme: EarTheme
    let copy: AppCopy

    let onWordPress: (Int, String) -> Void
    let onClearWord: () -> Void
    let onStarWord: (String) -> Void
    let onToggleBookmark: () -> Void
    let onToggleReveal: () -> Void
    let onRepeatSentence: () -> Void
    let onCopySentence: () -> Void
    let onOpenNote: () -> Void
    let onNoteChange: (String) -> Void
    let onNoteFocusChange: (Bool) -> Void
    let onOpenRawSubtitles: () -> Void

    @State private var draftNote: String = ""
    @FocusState private var noteFieldFocused: Bool

    private var activeSelectedWord: SelectedWord? {
        guard let sel = selectedWord, sel.sentenceIdx == sentence.index else { return nil }
        return sel
    }

    private var hasNote: Bool {
        !noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let horizontalPad: CGFloat = isDualStudio ? 14 : (isCompactHeight ? 10 : 12)
        let topPad: CGFloat = isDualStudio ? 10 : (isCompactHeight ? 6 : 8)
        let baseBottomPad: CGFloat = isDualStudio ? 10 : (isCompactHeight ? 6 : 8)
        let effectiveBottomPad: CGFloat = pinnedToBottom
            ? max(baseBottomPad, bottomInset + (isCompactHeight ? 4 : 6))
            : baseBottomPad

        studyCard
            .padding(.horizontal, horizontalPad)
            .padding(.top, topPad)
            .padding(.bottom, effectiveBottomPad)
            .background(isDualStudio ? Color.clear : theme.ground)
            .overlay(alignment: .top) {
                if pinnedToBottom && !isDualStudio {
                    Rectangle().fill(theme.line).frame(height: 0.5)
                }
            }
            .onAppear {
                draftNote = noteText
            }
            .onChange(of: sentence.index) { _, _ in
                draftNote = noteText
            }
            .onChange(of: noteText) { _, updated in
                if updated != draftNote {
                    draftNote = updated
                }
            }
            .onChange(of: noteFieldFocused) { _, focused in
                onNoteFocusChange(focused)
            }
    }

    private func selectedWordBanner(_ sel: SelectedWord) -> some View {
        let starred = isWordStarred(sel.raw)
        return HStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(cleanedWordDisplay(sel.raw))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(copy.selectedWord)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                onStarWord(sel.raw)
            } label: {
                Image(systemName: starred ? "star.fill" : "star")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(starred ? theme.amber : .secondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(starred ? copy.unstarWord : copy.starWord)

            Button(action: onClearWord) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy.done)
        }
        .padding(.horizontal, isCompactHeight ? 11 : 14)
        .padding(.vertical, 6)
        .background(theme.brandSoft)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(theme.brand.opacity(0.22))
                .frame(height: 0.5)
        }
    }

    private var studyCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            SentenceProgressHairline(playbackTime: playbackTime, theme: theme)

            if let sel = activeSelectedWord {
                selectedWordBanner(sel)
            }

            VStack(alignment: .leading, spacing: isCompactHeight ? 7 : 10) {
                WordChipsFlowSection(
                    sentence: sentence,
                    tokens: tokens,
                    playbackTime: playbackTime,
                    isPlaying: isPlaying,
                    masked: masked,
                    activeSelectedWord: activeSelectedWord,
                    revealedWords: revealedWords,
                    isCompactHeight: isCompactHeight,
                    theme: theme,
                    copy: copy,
                    onWordPress: onWordPress
                )

                if showBilingual,
                   let sec = sentence.secondaryText?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !sec.isEmpty {
                    ZStack(alignment: .leading) {
                        Text(sec)
                            .font(.system(size: isCompactHeight ? 12.5 : 13.5, weight: .regular))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .opacity(masked ? 0 : 1)
                            .animation(.easeOut(duration: 0.18), value: masked)

                        Capsule()
                            .fill(theme.well)
                            .frame(height: 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.trailing, 64)
                            .opacity(masked ? 1 : 0)
                            .animation(.easeOut(duration: 0.18), value: masked)
                            .allowsHitTesting(false)
                    }
                    .padding(.top, isCompactHeight ? 4 : 6)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(theme.line.opacity(0.65))
                            .frame(height: 0.5)
                    }
                }

                if inlineNoteEditing {
                    inlineNoteBox
                } else if hasNote {
                    Button(action: onOpenNote) {
                        HStack(spacing: 6) {
                            Image(systemName: "note.text")
                                .font(.caption2)
                                .foregroundStyle(theme.brand)
                            Text(noteText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, isCompactHeight ? 4 : 6)
                        .background(theme.well, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }

                Rectangle()
                    .fill(theme.line.opacity(0.75))
                    .frame(height: 0.5)

                microActionBar
            }
            .padding(.horizontal, isCompactHeight ? 11 : 14)
            .padding(.top, isCompactHeight ? 9 : 12)
            .padding(.bottom, isCompactHeight ? 7 : 10)
        }
        .background(theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(theme.line, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var microActionBar: some View {
        HStack(spacing: 4) {
            microButton(icon: "arrow.counterclockwise", active: false, label: copy.repeatSentence, action: onRepeatSentence)
            microButton(icon: masked ? "eye.slash" : "eye", active: !masked, label: masked ? copy.revealSentence : copy.hideSentence, action: onToggleReveal)
            microButton(icon: "doc.on.doc", active: false, label: copy.copy, action: onCopySentence)
            microButton(icon: isBookmarked ? "bookmark.fill" : "bookmark", active: isBookmarked, label: isBookmarked ? copy.unbookmark : copy.bookmark, action: onToggleBookmark)

            Button {
                if inlineNoteEditing {
                    noteFieldFocused = true
                } else {
                    onOpenNote()
                }
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "note.text")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(hasNote ? theme.brand : .secondary)
                        .frame(width: 28, height: 28)
                        .background(hasNote ? theme.brandSoft : .clear, in: RoundedRectangle(cornerRadius: 8))
                    if hasNote {
                        Circle()
                            .fill(theme.brand)
                            .frame(width: 5, height: 5)
                            .offset(x: -3, y: 4)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copy.note)

            microButton(icon: "captions.bubble", active: false, label: copy.rawSubtitles, action: onOpenRawSubtitles)

            Spacer(minLength: 4)

            Text("\(CaptionPlayback.formatTimeRange(startMs: sentence.startMs, endMs: sentence.endMs)) · \(sentence.index + 1)/\(totalCount)")
                .font(.system(size: 11, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(theme.dim)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private func microButton(icon: String, active: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(active ? theme.brand : .secondary)
                .frame(width: 28, height: 28)
                .background(active ? theme.brandSoft : .clear, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var inlineNoteBox: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "note.text")
                .font(.caption)
                .foregroundStyle(hasNote || noteFieldFocused ? theme.brand : .secondary)
                .padding(.top, 4)

            TextField(copy.notePlaceholder, text: $draftNote, axis: .vertical)
                .font(.subheadline)
                .lineLimit(1...4)
                .focused($noteFieldFocused)
                .onChange(of: draftNote) { _, newValue in
                    onNoteChange(newValue)
                }

            if !draftNote.isEmpty {
                Button {
                    draftNote = ""
                    onNoteChange("")
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copy.clearNote)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(theme.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(noteFieldFocused ? theme.brand.opacity(0.6) : theme.line.opacity(0.8), lineWidth: 1)
        )
    }

    private func cleanedWordDisplay(_ raw: String) -> String {
        raw.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:，。！？；："))
    }
}

private struct SentenceProgressHairline: View {
    let playbackTime: PlaybackTimeState
    let theme: EarTheme

    var body: some View {
        let progress = min(1, max(0, playbackTime.sentenceProgress))
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(theme.well)
                Rectangle()
                    .fill(theme.brand)
                    .frame(width: geo.size.width * progress)
                    .animation(.linear(duration: 0.1), value: progress)
            }
        }
        .frame(height: 2)
    }
}

private struct WordChipsFlowSection: View {
    let sentence: Sentence
    let tokens: [String]
    let playbackTime: PlaybackTimeState
    let isPlaying: Bool
    let masked: Bool
    let activeSelectedWord: SelectedWord?
    let revealedWords: Set<String>
    let isCompactHeight: Bool
    let theme: EarTheme
    let copy: AppCopy
    let onWordPress: (Int, String) -> Void

    var body: some View {
        let spokenIdx = playbackTime.spokenWordIndex
        let isSweeping = isPlaying && spokenIdx >= 0 && spokenIdx < tokens.count
        WordFlowLayout(horizontalSpacing: 4, verticalSpacing: isCompactHeight ? 4 : 6) {
            ForEach(Array(tokens.enumerated()), id: \.offset) { idx, tok in
                wordChip(idx: idx, token: tok, isSweeping: isSweeping, spokenIdx: spokenIdx)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func wordChip(idx: Int, token: String, isSweeping: Bool, spokenIdx: Int) -> some View {
        let wordHidden = masked && !revealedWords.contains("\(sentence.index):\(idx)")
        let isSelected = !wordHidden && activeSelectedWord?.tokenIdx == idx
        let isSpokenNow = isSweeping && spokenIdx == idx
        let isSpokenPast = isSweeping && idx < spokenIdx
        let isUpcoming = isSweeping && idx > spokenIdx

        let bg: Color = {
            if wordHidden {
                if isSpokenNow { return theme.brand.opacity(0.25) }
                if isSpokenPast { return theme.brand.opacity(0.12) }
                return theme.well
            }
            if isSelected { return theme.brandSoft }
            if isSpokenNow { return theme.brandSoft.opacity(0.9) }
            return .clear
        }()

        let border: Color = {
            if wordHidden && isSpokenNow { return theme.brand.opacity(0.4) }
            if isSelected { return theme.brand }
            return .clear
        }()

        return Button {
            onWordPress(idx, token)
        } label: {
            Text(token)
                .font(.system(size: isCompactHeight ? 16 : 18, weight: .semibold))
                .foregroundStyle(.primary)
                .opacity(wordHidden ? 0 : (isUpcoming ? 0.45 : 1.0))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(bg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(border, lineWidth: 1)
                )
                .scaleEffect(isSpokenNow ? 1.04 : 1.0)
                .animation(.easeOut(duration: 0.16), value: isSpokenNow)
                .animation(.easeOut(duration: 0.16), value: wordHidden)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(wordHidden ? copy.tapToReveal : token)
    }
}

struct WordFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 4
    var verticalSpacing: CGFloat = 6

    private func measuredSizes(subviews: Subviews, maxWidth: CGFloat) -> [CGSize] {
        subviews.map { view in
            let ideal = view.sizeThatFits(.unspecified)
            if maxWidth.isFinite && ideal.width > maxWidth {
                return view.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            }
            return ideal
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let sizes = measuredSizes(subviews: subviews, maxWidth: maxWidth)
        return WordFlowLayoutMath.arrange(
            sizes: sizes,
            maxWidth: maxWidth,
            horizontalSpacing: horizontalSpacing,
            verticalSpacing: verticalSpacing,
            fillProposedWidth: proposal.width != nil
        ).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width > 0 ? bounds.width : (proposal.width ?? .infinity)
        let sizes = measuredSizes(subviews: subviews, maxWidth: maxWidth)
        let arrangement = WordFlowLayoutMath.arrange(
            sizes: sizes,
            maxWidth: maxWidth,
            horizontalSpacing: horizontalSpacing,
            verticalSpacing: verticalSpacing,
            fillProposedWidth: true
        )
        for (view, frame) in zip(subviews, arrangement.frames) {
            view.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }
}
