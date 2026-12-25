// Active download row lives in `DownloadTaskRowView.swift`.
import AppKit
import SwiftUI

public enum LibraryVideoOrientation: String, Sendable, Equatable {
    case portrait
    case landscape
}

public enum LibrarySubtitleIssue: String, Sendable, Equatable {
    case auto
    case none
}

/// Pure formatting & classification helpers matching `desktop/views/libraryViewHelpers.ts`.
public enum LibraryCardHelpers {
    public static func isAudioEntry(_ entry: LibraryEntry) -> Bool {
        if let q = entry.quality?.lowercased(), q.contains("audio") || q.contains("m4a") {
            return true
        }
        if let a = entry.audioPath, !a.isEmpty, (entry.videoPath ?? "").isEmpty {
            return true
        }
        return false
    }

    public static func videoOrientation(_ entry: LibraryEntry) -> LibraryVideoOrientation? {
        guard !isAudioEntry(entry),
              let w = entry.videoWidth,
              let h = entry.videoHeight,
              w > 0, h > 0 else {
            return nil
        }
        let aspect = Double(w) / Double(h)
        return aspect < 0.9 ? .portrait : .landscape
    }

    /// One meta line matching Desktop: `"YouTube · 720p · 9.3 MB"`.
    public static func formatEntryDescription(_ entry: LibraryEntry) -> String {
        var parts: [String] = []
        parts.append(entry.site.isEmpty ? "YouTube" : entry.site)
        if let quality = entry.quality, !quality.isEmpty {
            parts.append(quality)
        } else if let v = entry.videoPath, !v.isEmpty {
            parts.append("video")
        } else if let a = entry.audioPath, !a.isEmpty {
            parts.append("audio")
        }
        if let size = entry.formattedSize {
            parts.append(size)
        }
        return parts.joined(separator: " · ")
    }

    /// Subtitle status worth showing on a card: only abnormal cases (`auto` or `none`).
    public static func subtitleIssue(_ entry: LibraryEntry) -> LibrarySubtitleIssue? {
        if (entry.captionsPath ?? "").isEmpty && (entry.subtitleLabel ?? "").isEmpty {
            return .none
        }
        if entry.subtitleIsAuto == true {
            return .auto
        }
        return nil
    }
}

/// Strict 16:9 poster thumbnail that never overflows its proposed container width.
struct PosterThumbnailView: View {
    @Environment(\.colorScheme) private var colorScheme
    let url: URL?
    let cornerRadius: CGFloat

    init(url: URL?, cornerRadius: CGFloat = 8) {
        self.url = url
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                ZStack {
                    theme.well
                    if let url {
                        if url.isFileURL, let nsImage = NSImage(contentsOf: url) {
                            Image(nsImage: nsImage)
                                .resizable()
                                .scaledToFill()
                        } else {
                            AsyncImage(url: url) { phase in
                                switch phase {
                                case .success(let image):
                                    image
                                        .resizable()
                                        .scaledToFill()
                                default:
                                    Color.clear
                                }
                            }
                        }
                    }
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// 16:9 poster card matching `desktop/views/LibraryCards.tsx` 1:1.
struct LibraryGridCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: LibraryEntry
    let posterURL: URL?
    let selectionMode: Bool
    let isSelected: Bool
    var isKeyboardFocused: Bool = false
    var mergePhase: CardMergePhase? = nil
    var heroNamespace: Namespace.ID? = nil
    var onToggleSelect: (() -> Void)? = nil

    @State private var isHovered = false

    private var isAudio: Bool { LibraryCardHelpers.isAudioEntry(entry) }
    private var orientation: LibraryVideoOrientation? { LibraryCardHelpers.videoOrientation(entry) }
    private var subtitleIssue: LibrarySubtitleIssue? { LibraryCardHelpers.subtitleIssue(entry) }
    private var metaLine: String { LibraryCardHelpers.formatEntryDescription(entry) }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        let isChecked = selectionMode && isSelected
        let isLandingGlow = mergePhase == .landing
        let isHiddenForFlight = mergePhase == .flying

        ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    PosterThumbnailView(url: posterURL, cornerRadius: 8)
                        .opacity(isHiddenForFlight ? 0 : 1)
                        .modifier(OptionalHeroGeometry(id: "hero-\(entry.videoId)", namespace: heroNamespace))

                    if !isHiddenForFlight {
                        if isAudio {
                            VStack {
                                HStack {
                                    EarIcon(.headphones, size: 13)
                                        .foregroundStyle(.white)
                                        .frame(width: 24, height: 24)
                                        .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        .help(L("library.audio"))
                                    Spacer(minLength: 0)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(6)
                        }

                        if let duration = entry.formattedDuration {
                            VStack {
                                Spacer(minLength: 0)
                                HStack {
                                    Spacer(minLength: 0)
                                    Text(duration)
                                        .font(.system(size: 11, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                }
                            }
                            .padding(6)
                        }
                    }
                }
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: MergeAnchorPreferenceKey.self,
                            value: ["card:\(entry.videoId)": geo.frame(in: .named("ear.library.stage"))]
                        )
                    }
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title)
                        .font(.system(size: 14, weight: .medium))
                        .lineSpacing(2)
                        .foregroundStyle(theme.foreground)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 6) {
                        if !isAudio, let orientation {
                            EarIcon(orientation == .portrait ? .videoPortrait : .videoLandscape, size: 14)
                                .foregroundStyle(theme.muted)
                                .help(orientation == .portrait ? L("library.video.portrait") : L("library.video.landscape"))
                        }

                        Text(metaLine)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.muted)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 0)

                        if let issue = subtitleIssue {
                            Text(issue == .auto ? L("library.badge.auto_subtitles") : L("library.badge.no_subtitles"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(theme.brand)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(theme.brandSoft, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .fixedSize()
                        }
                    }
                }
                .padding(.horizontal, 2)
                .opacity(isHiddenForFlight ? 0 : 1)
                .offset(y: isHiddenForFlight ? 6 : 0)
                .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.22), value: isHiddenForFlight)
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(cardBackground(theme: theme, isChecked: isChecked, isLandingGlow: isLandingGlow))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isKeyboardFocused
                            ? theme.foreground
                            : (isLandingGlow ? theme.brand.opacity(0.45) : Color.clear),
                        lineWidth: (isKeyboardFocused || isLandingGlow) ? 2 : 0
                    )
            )
            .animation(.easeOut(duration: 0.2), value: isLandingGlow)

            if selectionMode {
                Button {
                    onToggleSelect?()
                } label: {
                    ZStack {
                        Circle()
                            .fill(isChecked ? theme.brand : Color.black.opacity(0.45))
                            .frame(width: 22, height: 22)
                            .overlay(
                                Circle()
                                    .strokeBorder(isChecked ? Color.clear : Color.white.opacity(0.85), lineWidth: 2)
                            )
                        if isChecked {
                            EarIcon(.check, size: 12)
                                .foregroundStyle(.white)
                        }
                    }
                    .shadow(color: Color.black.opacity(0.25), radius: 2, y: 1)
                }
                .buttonStyle(.plain)
                .padding(.top, 12)
                .padding(.trailing, 12)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }

    private func cardBackground(theme: EarTheme, isChecked: Bool, isLandingGlow: Bool) -> Color {
        if isChecked {
            return isHovered ? theme.brandSoft : theme.brandSoft.opacity(0.7)
        }
        if isLandingGlow {
            return isHovered ? theme.well : theme.brandSoft.opacity(0.35)
        }
        return isHovered ? theme.well : Color.clear
    }
}

private struct OptionalHeroGeometry: ViewModifier {
    let id: String
    let namespace: Namespace.ID?

    func body(content: Content) -> some View {
        if let namespace {
            content.matchedGeometryEffect(id: id, in: namespace)
        } else {
            content
        }
    }
}

struct MetaBadge: View {
    let text: String
    let tint: Color
    let background: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(background, in: Capsule())
            .lineLimit(1)
    }
}
