import SwiftUI

/// Anchored URL preview & download configuration popover positioned directly below the Omnibar.
/// Replaces the standalone sheet for both clipboard auto-detect, manual URL paste, and Discover clicks.
struct ClipboardCardPopover: View {
    @Environment(\.colorScheme) private var colorScheme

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

    private static let secondaryLanguageOptions: [(code: String, label: String)] = [
        ("", "None"),
        ("zh-Hans", "简体中文"),
        ("zh-Hant", "繁體中文"),
        ("en", "English"),
        ("ja", "日本語"),
        ("ko", "한국어"),
    ]

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(alignment: .leading, spacing: 12) {
            // Header: thumbnail + title/meta + close
            HStack(alignment: .top, spacing: 12) {
                PosterThumbnailView(
                    url: URL(string: parsed?.thumbnailUrl ?? YouTubeURLParser.defaultThumbnailURL(videoId: videoId)),
                    cornerRadius: 8
                )
                .frame(width: 124, height: 70)

                VStack(alignment: .leading, spacing: 4) {
                    Text(parsed?.title ?? rawURL)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                        .lineLimit(2)

                    HStack(spacing: 8) {
                        if let author = parsed?.author, !author.isEmpty {
                            Text(author)
                                .lineLimit(1)
                        }
                        if let durationMs = parsed?.durationMs, durationMs > 0 {
                            Text(MediaFormatters.formatDuration(ms: durationMs))
                                .monospacedDigit()
                        }
                        if parsed == nil && isParsing {
                            HStack(spacing: 5) {
                                ProgressView().controlSize(.mini)
                                Text(parseStatus.isEmpty ? String(localized: "import.inspecting") : parseStatus)
                            }
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(theme.muted)

                    if let parseError {
                        HStack(spacing: 8) {
                            Text(parseError)
                                .font(.caption)
                                .foregroundStyle(theme.danger)
                                .lineLimit(2)
                            Button(String(localized: "action.retry"), action: onRetryParse)
                                .font(.caption.weight(.medium))
                                .buttonStyle(.plain)
                                .foregroundStyle(theme.brand)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.muted)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(theme.well))
                }
                .buttonStyle(.plain)
                .help(String(localized: "action.dismiss"))
            }

            Divider().overlay(theme.line)

            // Quality selector pills
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "import.quality"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(theme.muted)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if let parsed, !parsed.qualities.isEmpty {
                            ForEach(parsed.qualities) { option in
                                pillButton(
                                    title: qualityOptionTitle(option),
                                    isSelected: selectedQuality == option.id,
                                    theme: theme
                                ) {
                                    selectedQuality = option.id
                                }
                            }
                        } else {
                            ForEach(VideoQualityPreset.allCases) { preset in
                                pillButton(
                                    title: preset.label,
                                    isSelected: selectedQuality == preset.rawValue,
                                    theme: theme
                                ) {
                                    selectedQuality = preset.rawValue
                                }
                            }
                        }
                    }
                }
            }

            // Primary subtitle track pills (when available)
            if let parsed, !parsed.captionTracks.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(localized: "import.subtitles"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(theme.muted)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            pillButton(
                                title: String(localized: "import.subtitles_auto"),
                                isSelected: selectedCaptionTrack.isEmpty,
                                theme: theme
                            ) {
                                selectedCaptionTrack = ""
                            }

                            ForEach(parsed.captionTracks.prefix(8)) { track in
                                pillButton(
                                    title: track.displayLabel,
                                    isSelected: selectedCaptionTrack == track.trackId,
                                    theme: theme
                                ) {
                                    selectedCaptionTrack = track.trackId
                                }
                            }
                        }
                    }
                }
            }

            // Secondary subtitle language pills
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "settings.subtitles.secondary_lang"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(theme.muted)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Self.secondaryLanguageOptions, id: \.code) { opt in
                            let label = opt.code.isEmpty
                                ? String(localized: "settings.subtitles.none")
                                : opt.label
                            pillButton(
                                title: label,
                                isSelected: selectedSecondaryLang == opt.code,
                                theme: theme
                            ) {
                                selectedSecondaryLang = opt.code
                            }
                        }
                    }
                }
            }

            // Action row
            HStack(spacing: 8) {
                if let entry = existingEntry, entry.state == .ready {
                    HStack(spacing: 5) {
                        Circle().fill(theme.ready).frame(width: 7, height: 7)
                        Text(String(localized: "discover.badge.downloaded"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(theme.ready)
                    }
                } else if isDownloading {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text(String(localized: "download.stage.downloading"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(theme.brand)
                    }
                }

                Spacer()

                if let entry = existingEntry, entry.state == .ready {
                    Button {
                        onDownload(true)
                    } label: {
                        Text(String(localized: "action.redownload"))
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .foregroundStyle(theme.foreground)
                            .background(theme.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(theme.line, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        onOpenExisting(entry)
                    } label: {
                        Label(String(localized: "action.open"), systemImage: "play.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .foregroundStyle(.white)
                            .background(theme.ready, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        onDownload(false)
                    } label: {
                        Label(String(localized: "action.download"), systemImage: "arrow.down.circle.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .foregroundStyle(.white)
                            .background(
                                isDownloading ? theme.dim : theme.brand,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(isDownloading)
                }
            }
            .padding(.top, 2)
        }
        .padding(14)
        .frame(maxWidth: 620)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(theme.popover)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.line, lineWidth: 1)
        )
        .shadow(color: theme.shadow, radius: 22, y: 10)
    }

    private func pillButton(
        title: String,
        isSelected: Bool,
        theme: EarTheme,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .foregroundStyle(isSelected ? theme.brand : theme.muted)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isSelected ? theme.brandSoft : theme.well)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(isSelected ? theme.brand.opacity(0.6) : theme.line, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func qualityOptionTitle(_ option: VideoQualityOption) -> String {
        if let size = option.sizeBytes, size > 0 {
            return "\(option.label) · \(MediaFormatters.formatBytes(size))"
        }
        return option.label
    }
}
