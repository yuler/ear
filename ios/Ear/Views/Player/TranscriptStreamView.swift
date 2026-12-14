import SwiftUI

struct TranscriptStreamView: View {
    let sentences: [Sentence]
    let activeIndex: Int
    let maskAll: Bool
    let showBilingual: Bool
    let revealedIndices: Set<Int>
    let bookmarkedIndices: Set<Int>
    let notes: [Int: String]
    var bottomInset: CGFloat = 0
    let theme: EarTheme
    let copy: AppCopy

    let onPlaySentence: (Sentence) -> Void
    let onToggleReveal: (Int) -> Void
    let onCopySentence: (Sentence) -> Void
    let onToggleBookmark: (Int) -> Void
    let onOpenNote: (Int) -> Void

    @State private var hasPerformedInitialScroll = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(sentences) { sentence in
                        let isActive = sentence.index == activeIndex
                        let isMasked = maskAll && !revealedIndices.contains(sentence.index)
                        let isBookmarked = bookmarkedIndices.contains(sentence.index)
                        let hasNote = !(notes[sentence.index]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)

                        TranscriptSentenceRow(
                            sentence: sentence,
                            isActive: isActive,
                            isMasked: isMasked,
                            showBilingual: showBilingual,
                            isBookmarked: isBookmarked,
                            hasNote: hasNote,
                            theme: theme,
                            copy: copy,
                            onTap: {
                                if maskAll && isActive {
                                    onToggleReveal(sentence.index)
                                }
                                onPlaySentence(sentence)
                            },
                            onPlay: { onPlaySentence(sentence) },
                            onCopy: { onCopySentence(sentence) },
                            onToggleBookmark: { onToggleBookmark(sentence.index) },
                            onOpenNote: { onOpenNote(sentence.index) }
                        )
                        .id(sentence.index)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, max(120, bottomInset + 120))
            }
            .contentMargins(.top, 8, for: .scrollContent)
            .background(theme.ground)
            .onAppear {
                guard !sentences.isEmpty, !hasPerformedInitialScroll else { return }
                hasPerformedInitialScroll = true
                proxy.scrollTo(activeIndex, anchor: .top)
            }
            .onChange(of: sentences.count) { _, count in
                guard count > 0 else {
                    hasPerformedInitialScroll = false
                    return
                }
                if !hasPerformedInitialScroll {
                    hasPerformedInitialScroll = true
                    proxy.scrollTo(activeIndex, anchor: .top)
                }
            }
            .onChange(of: activeIndex) { _, idx in
                guard !sentences.isEmpty else { return }
                if !hasPerformedInitialScroll {
                    hasPerformedInitialScroll = true
                    proxy.scrollTo(idx, anchor: .top)
                    return
                }
                withAnimation(.snappy(duration: 0.28, extraBounce: 0)) {
                    proxy.scrollTo(idx, anchor: .top)
                }
            }
        }
    }
}

private struct TranscriptSentenceRow: View {
    let sentence: Sentence
    let isActive: Bool
    let isMasked: Bool
    let showBilingual: Bool
    let isBookmarked: Bool
    let hasNote: Bool
    let theme: EarTheme
    let copy: AppCopy

    let onTap: () -> Void
    let onPlay: () -> Void
    let onCopy: () -> Void
    let onToggleBookmark: () -> Void
    let onOpenNote: () -> Void

    private let firstLineHeight: CGFloat = 20

    var body: some View {
        let secondaryText: String? = {
            guard showBilingual,
                  let raw = sentence.secondaryText?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else { return nil }
            return raw
        }()
        let multiLineMask = secondaryText != nil || sentence.wordCount > 7

        HStack(alignment: .top, spacing: 10) {
            Capsule()
                .fill(theme.brand)
                .frame(width: 3, height: 14)
                .scaleEffect(y: isActive ? 1.0 : 0.4)
                .opacity(isActive ? 1.0 : 0.0)
                .frame(width: 3, height: firstLineHeight, alignment: .center)
                .animation(.easeOut(duration: 0.2), value: isActive)

            Text(CaptionPlayback.formatTime(sentence.startMs))
                .font(.system(size: 11, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(isActive ? theme.brand.opacity(0.85) : theme.dim)
                .frame(width: 36, height: firstLineHeight, alignment: .leading)

            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(sentence.text)
                        .font(.system(size: 14, weight: isActive ? .semibold : .medium))
                        .foregroundStyle(isActive ? Color.primary : Color.primary.opacity(0.78))
                        .frame(maxWidth: .infinity, minHeight: firstLineHeight, alignment: .leading)

                    if let secondaryText {
                        Text(secondaryText)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(isActive ? Color.secondary : Color.secondary.opacity(0.75))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .opacity(isMasked ? 0 : 1)
                .animation(.easeOut(duration: 0.18), value: isMasked)

                VStack(alignment: .leading, spacing: 6) {
                    Capsule()
                        .fill(isActive ? theme.brand.opacity(0.25) : Color.primary.opacity(0.10))
                        .frame(height: 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.trailing, 32)

                    if multiLineMask {
                        Capsule()
                            .fill(isActive ? theme.brand.opacity(0.18) : Color.primary.opacity(0.10))
                            .frame(height: 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.trailing, 84)
                    }
                }
                .padding(.top, multiLineMask ? (firstLineHeight - 10) / 2 : 0)
                .frame(
                    maxWidth: .infinity,
                    minHeight: firstLineHeight,
                    alignment: multiLineMask ? .topLeading : .leading
                )
                .opacity(isMasked ? 1 : 0)
                .animation(.easeOut(duration: 0.18), value: isMasked)
                .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if hasNote || isBookmarked {
                HStack(spacing: 5) {
                    if hasNote {
                        Image(systemName: "note.text")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.dim)
                    }
                    if isBookmarked {
                        Circle()
                            .fill(theme.brand)
                            .frame(width: 6, height: 6)
                    }
                }
                .frame(height: firstLineHeight, alignment: .center)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isActive ? theme.brandSoft.opacity(0.85) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .contextMenu {
            Button(action: onPlay) {
                Label(copy.play, systemImage: "play.fill")
            }
            Button(action: onCopy) {
                Label(copy.copy, systemImage: "doc.on.doc")
            }
            Button(action: onToggleBookmark) {
                Label(isBookmarked ? copy.unbookmark : copy.bookmark, systemImage: isBookmarked ? "bookmark.slash" : "bookmark")
            }
            Button(action: onOpenNote) {
                Label(copy.note, systemImage: "note.text")
            }
        }
    }
}
