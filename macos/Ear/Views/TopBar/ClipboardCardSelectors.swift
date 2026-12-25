import SwiftUI

/// Quality, primary subtitle (max 3 inline + `...` overflow menu), and secondary subtitle rows
/// for `ClipboardCardPopover`.
struct ClipboardCardSelectors: View {
    @Environment(\.colorScheme) private var colorScheme

    let parsed: ParsedVideoPayload?
    let isParsing: Bool

    @Binding var selectedQuality: String
    @Binding var selectedCaptionTrack: String
    @Binding var selectedSecondaryLang: String

    private static let maxInlineSubtitles = 3

    private static let secondaryLanguageOptions: [(code: String, label: String)] = [
        ("", "None"),
        ("zh-Hans", "简体中文"),
        ("zh-Hant", "繁體中文"),
        ("en", "English"),
        ("ja", "日本語"),
        ("ko", "한국어"),
    ]

    private var partitionedTracks: (primary: [CaptionTrackInfo], overflow: [CaptionTrackInfo]) {
        let tracks = parsed?.captionTracks ?? []
        guard tracks.count > Self.maxInlineSubtitles else {
            return (tracks, [])
        }
        let selectedIdx = selectedCaptionTrack.isEmpty
            ? -1
            : (tracks.firstIndex { $0.trackId == selectedCaptionTrack } ?? -1)
        if selectedIdx < Self.maxInlineSubtitles {
            return (
                Array(tracks.prefix(Self.maxInlineSubtitles)),
                Array(tracks.dropFirst(Self.maxInlineSubtitles))
            )
        }
        var primary = Array(tracks.prefix(Self.maxInlineSubtitles - 1))
        primary.append(tracks[selectedIdx])
        let overflow = tracks.enumerated().compactMap { idx, track -> CaptionTrackInfo? in
            (idx >= Self.maxInlineSubtitles - 1 && idx != selectedIdx) ? track : nil
        }
        return (primary, overflow)
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(alignment: .leading, spacing: 10) {
            qualityRow(theme: theme)
            primarySubtitleRow(theme: theme)
            if !isParsing || parsed != nil {
                secondarySubtitleRow(theme: theme)
            }
        }
        .padding(.top, 10)
        .overlay(alignment: .top) {
            Rectangle().fill(theme.line).frame(height: 1)
        }
    }

    private func qualityRow(theme: EarTheme) -> some View {
        HStack(alignment: .top, spacing: 8) {
            rowLabel(L("import.quality"), theme: theme)

            if isParsing && parsed == nil {
                HStack(spacing: 6) {
                    ForEach(0..<4, id: \.self) { idx in
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(theme.well.opacity(0.7))
                            .frame(width: idx == 3 ? 72 : 56, height: 24)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(theme.line, lineWidth: 1)
                            )
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if let parsed, !parsed.qualities.isEmpty {
                            ForEach(parsed.qualities) { option in
                                qualityPill(
                                    label: option.label,
                                    size: option.sizeBytes.flatMap { $0 > 0 ? MediaFormatters.formatBytes($0) : nil },
                                    isSelected: selectedQuality == option.id,
                                    theme: theme
                                ) {
                                    selectedQuality = option.id
                                }
                            }
                        } else {
                            ForEach(VideoQualityPreset.allCases) { preset in
                                qualityPill(
                                    label: preset.label,
                                    size: nil,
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
        }
    }

    private func primarySubtitleRow(theme: EarTheme) -> some View {
        HStack(alignment: .top, spacing: 8) {
            rowLabel(L("clipboard.primary_subtitle"), theme: theme)

            if isParsing && parsed == nil {
                HStack(spacing: 6) {
                    ForEach([80, 96, 80], id: \.self) { w in
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(theme.well.opacity(0.7))
                            .frame(width: CGFloat(w), height: 24)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(theme.line, lineWidth: 1)
                            )
                    }
                }
            } else {
                let tracks = partitionedTracks
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if tracks.primary.isEmpty {
                            Text(L("settings.subtitles.none"))
                                .font(.system(size: 12))
                                .foregroundStyle(theme.muted)
                                .padding(.vertical, 4)
                        } else {
                            ForEach(tracks.primary) { track in
                                let isSelected = selectedCaptionTrack == track.trackId
                                    || (selectedCaptionTrack.isEmpty && track.trackId == tracks.primary.first?.trackId)
                                subtitlePill(track: track, isSelected: isSelected, theme: theme) {
                                    selectedCaptionTrack = track.trackId
                                }
                            }

                            if !tracks.overflow.isEmpty {
                                Menu {
                                    ForEach(tracks.overflow) { track in
                                        Button {
                                            selectedCaptionTrack = track.trackId
                                        } label: {
                                            Text(track.displayLabel)
                                        }
                                    }
                                } label: {
                                    Text("...")
                                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                                        .foregroundStyle(theme.muted)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(theme.well.opacity(0.6), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .strokeBorder(theme.line, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                                        )
                                }
                                .menuStyle(.borderlessButton)
                                .fixedSize()
                            }
                        }
                    }
                }
            }
        }
    }

    private func secondarySubtitleRow(theme: EarTheme) -> some View {
        HStack(alignment: .top, spacing: 8) {
            rowLabel(L("clipboard.secondary_subtitle"), theme: theme)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Self.secondaryLanguageOptions, id: \.code) { opt in
                        let label = opt.code.isEmpty ? L("settings.subtitles.none") : opt.label
                        let isSelected = selectedSecondaryLang == opt.code
                        Button {
                            selectedSecondaryLang = opt.code
                        } label: {
                            Text(label)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? theme.foreground : theme.muted)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(isSelected ? theme.brandSoft : theme.well)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(isSelected ? theme.brand : theme.line, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func rowLabel(_ text: String, theme: EarTheme) -> some View {
        Text(text.uppercased())
            .font(.system(size: 11, design: .monospaced))
            .tracking(0.6)
            .foregroundStyle(theme.dim)
            .frame(width: 88, alignment: .leading)
            .padding(.top, 4)
    }

    private func qualityPill(
        label: String,
        size: String?,
        isSelected: Bool,
        theme: EarTheme,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(label)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular, design: .monospaced))
                    .foregroundStyle(isSelected ? theme.foreground : theme.muted)
                if let size {
                    Text(size)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(theme.dim)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? theme.brandSoft : theme.well)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isSelected ? theme.brand : theme.line, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func subtitlePill(
        track: CaptionTrackInfo,
        isSelected: Bool,
        theme: EarTheme,
        action: @escaping () -> Void
    ) -> some View {
        let cleanName = track.name
            .replacingOccurrences(of: "(auto-generated)", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let title = cleanName.isEmpty ? track.languageCode : cleanName
        let isManual = !track.isAuto

        return Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? theme.foreground : theme.muted)

                Text(isManual ? L("clipboard.track.manual") : L("clipboard.track.cc"))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(isManual ? theme.brand : theme.muted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(isManual ? theme.brandSoft : theme.well)
                    )
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? theme.brandSoft : theme.well)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isSelected ? theme.brand : theme.line, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
