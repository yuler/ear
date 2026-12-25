// Selector rows live in `ClipboardCardSelectors.swift`.
import SwiftUI

enum PreviewSource: Sendable, Equatable {
    case clipboard
    case discover
    case link
}

/// Anchored URL preview & download configuration popover positioned directly below the Omnibar.
/// Matches `desktop/ui/ClipboardCard.tsx` 1:1.
struct ClipboardCardPopover: View {
    @Environment(\.colorScheme) private var colorScheme

    let source: PreviewSource
    let rawURL: String
    let videoId: String
    let parsed: ParsedVideoPayload?
    let isParsing: Bool
    let parseStatus: String
    let parseError: String?
    let existingEntry: LibraryEntry?
    let isDownloading: Bool

    @Binding var selectedQuality: String
    @Binding var selectedCaptionTrack: String
    @Binding var selectedSecondaryLang: String

    let onRetryParse: () -> Void
    let onDownload: (Bool) -> Void // force redownload flag
    let onOpenExisting: (LibraryEntry) -> Void
    let onDismiss: () -> Void

    private var sourceLabel: String {
        switch source {
        case .clipboard: return L("clipboard.source.clipboard")
        case .discover: return L("clipboard.source.discover")
        case .link: return L("clipboard.source.link")
        }
    }

    private var sourceIcon: EarIconName {
        switch source {
        case .discover: return .compass
        case .clipboard, .link: return .clipboard
        }
    }

    private var manualTrackCount: Int {
        (parsed?.captionTracks ?? []).filter { !$0.isAuto }.count
    }

    private var ccTrackCount: Int {
        (parsed?.captionTracks ?? []).filter { $0.isAuto }.count
    }

    private var readyEntry: LibraryEntry? {
        guard let entry = existingEntry, entry.state == .ready else { return nil }
        return entry
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(alignment: .leading, spacing: 14) {
            statusHeader(theme: theme)
            videoSummaryRow(theme: theme)

            if !isParsing, let parseError, !parseError.isEmpty {
                parseErrorBanner(theme: theme)
            }

            ClipboardCardSelectors(
                parsed: parsed,
                isParsing: isParsing,
                selectedQuality: $selectedQuality,
                selectedCaptionTrack: $selectedCaptionTrack,
                selectedSecondaryLang: $selectedSecondaryLang
            )
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .frame(maxWidth: TopBarView.omnibarMaxWidth, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(theme.popover)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(theme.line, lineWidth: 1)
        )
        .shadow(color: theme.shadow, radius: 24, y: 12)
    }

    // MARK: - 1. Top status header

    private func statusHeader(theme: EarTheme) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                if isParsing {
                    ProgressView().controlSize(.mini)
                } else {
                    EarIcon(sourceIcon, size: 13)
                        .foregroundStyle(theme.muted)
                }

                Text(sourceLabel)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.muted)

                Text(videoId)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.dim)
                    .textSelection(.enabled)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.well, in: RoundedRectangle(cornerRadius: 4, style: .continuous))

                if let entry = readyEntry {
                    HStack(spacing: 4) {
                        EarIcon(.check, size: 11)
                            .foregroundStyle(theme.ready)
                        Text(entry.quality.map { "\(L("clipboard.in_library")) · \($0)" } ?? L("clipboard.in_library"))
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(theme.ready)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(theme.readySoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(theme.ready.opacity(0.35), lineWidth: 1)
                    )
                }

                if isParsing {
                    HStack(spacing: 6) {
                        Text("❯")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(theme.brand)
                        Text("ear parse: \(parseStatus.isEmpty ? L("import.inspecting") : parseStatus)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(theme.muted)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(theme.well.opacity(0.9), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(theme.line, lineWidth: 1)
                    )
                }
            }

            Spacer(minLength: 8)

            Button(action: onDismiss) {
                EarIcon(.x, size: 14)
                    .foregroundStyle(theme.muted)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("action.dismiss"))
        }
    }

    // MARK: - 2. Video summary & CTA

    private func videoSummaryRow(theme: EarTheme) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                PosterThumbnailView(
                    url: URL(string: parsed?.thumbnailUrl ?? YouTubeURLParser.defaultThumbnailURL(videoId: videoId)),
                    cornerRadius: 8
                )
                .frame(width: 144, height: 81)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(theme.line, lineWidth: 1)
                )

                if let durationMs = parsed?.durationMs, durationMs > 0 {
                    Text(MediaFormatters.formatDuration(ms: durationMs))
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .padding(4)
                }
            }
            .frame(width: 144, height: 81)

            VStack(alignment: .leading, spacing: 4) {
                Text(parsed?.title ?? rawURL)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.foreground)
                    .lineLimit(2)
                    .textSelection(.enabled)

                if let author = parsed?.author, !author.isEmpty {
                    Text(author)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.muted)
                        .lineLimit(1)
                        .textSelection(.enabled)
                }

                HStack(spacing: 6) {
                    Text(selectedQuality == "audio" ? "M4A Audio" : "\(selectedQuality) MP4")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(theme.muted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(theme.well, in: RoundedRectangle(cornerRadius: 4, style: .continuous))

                    if isParsing || parsed == nil {
                        HStack(spacing: 4) {
                            ProgressView().controlSize(.mini)
                            Text(L("clipboard.parsing_subtitles"))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(theme.muted)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(theme.well, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    } else {
                        Text(L("clipboard.subtitle_counts", manualTrackCount, ccTrackCount))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(theme.muted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(theme.well, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            primaryActionColumn(theme: theme)
        }
    }

    @ViewBuilder
    private func primaryActionColumn(theme: EarTheme) -> some View {
        VStack(alignment: .trailing, spacing: 6) {
            if let entry = readyEntry {
                Button {
                    onOpenExisting(entry)
                } label: {
                    HStack(spacing: 6) {
                        EarIcon(.play, size: 14)
                            .foregroundStyle(.white)
                        Text(L("action.play"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(theme.brand, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(theme.brand.opacity(0.6), lineWidth: 2)
                    )
                    .shadow(color: theme.brand.opacity(0.4), radius: 7)
                }
                .buttonStyle(.plain)

                HStack(spacing: 8) {
                    returnHint(L("clipboard.return_to_play"), theme: theme)

                    Button {
                        onDownload(true)
                    } label: {
                        HStack(spacing: 4) {
                            EarIcon(.repeat, size: 11)
                                .foregroundStyle(theme.muted)
                            Text(L("action.redownload"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(theme.muted)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(theme.well, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(theme.line, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            } else if isDownloading {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(L("download.stage.downloading"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(theme.muted)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(theme.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(theme.line, lineWidth: 1)
                )
            } else {
                Button {
                    onDownload(false)
                } label: {
                    HStack(spacing: 6) {
                        EarIcon(.download, size: 14)
                            .foregroundStyle(.white)
                        Text(L("action.download"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(theme.brand, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(theme.brand.opacity(0.6), lineWidth: 2)
                    )
                    .shadow(color: theme.brand.opacity(0.4), radius: 7)
                }
                .buttonStyle(.plain)

                returnHint(L("clipboard.return_to_download"), theme: theme)
            }
        }
    }

    private func returnHint(_ text: String, theme: EarTheme) -> some View {
        HStack(spacing: 4) {
            Text("↵")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(theme.foreground)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(theme.well, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(theme.line, lineWidth: 1)
                )
            Text(text)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(theme.dim)
        }
    }

    // MARK: - 2.5 Parse Error Banner

    private func parseErrorBanner(theme: EarTheme) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("clipboard.parse_failed"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.foreground)
                Text(L("clipboard.parse_retry_hint"))
                    .font(.system(size: 11))
                    .foregroundStyle(theme.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(action: onRetryParse) {
                HStack(spacing: 5) {
                    EarIcon(.repeat, size: 12)
                        .foregroundStyle(theme.foreground)
                    Text(L("action.retry"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.foreground)
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(theme.popover, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(theme.line, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.amberSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(theme.amber.opacity(0.35), lineWidth: 1)
        )
    }
}
