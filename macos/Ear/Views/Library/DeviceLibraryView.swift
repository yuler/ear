import AppKit
import SwiftUI

/// Full paired iOS device library view matching `desktop/views/DeviceLibraryView.tsx`.
struct DeviceLibraryView: View {
    @Environment(\.colorScheme) private var colorScheme

    let device: MirrorDevice
    let searchText: String
    let backfillService: SubtitleBackfillService
    let wantBilingual: Bool

    @State private var onlyMissingSubtitles = false

    private let gridColumns = [
        GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 14),
    ]

    private var allItems: [MirrorDeviceVideo] {
        device.inventory ?? []
    }

    private var missingItems: [MirrorDeviceVideo] {
        allItems.filter {
            SubtitleBackfillService.needsSubtitles(
                for: $0,
                stagedMeta: backfillService.stagedMap[$0.videoId],
                wantBilingual: wantBilingual
            )
        }
    }

    private var filteredItems: [MirrorDeviceVideo] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return allItems.filter { item in
            if onlyMissingSubtitles,
               !SubtitleBackfillService.needsSubtitles(
                for: item,
                stagedMeta: backfillService.stagedMap[item.videoId],
                wantBilingual: wantBilingual
               ) {
                return false
            }
            guard !q.isEmpty else { return true }
            return item.title.localizedCaseInsensitiveContains(q)
                || item.videoId.localizedCaseInsensitiveContains(q)
                || (item.subtitleLabel?.localizedCaseInsensitiveContains(q) ?? false)
                || (item.secondarySubtitleLabel?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(alignment: .leading, spacing: 14) {
            // Device status + filter + batch backfill toolbar
            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    EarIcon(.smartphone, size: 18)
                        .foregroundStyle(theme.brand)
                        .frame(width: 34, height: 34)
                        .background(theme.brandSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(device.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(theme.foreground)
                            Circle()
                                .fill(device.online ? theme.ready : theme.dim)
                                .frame(width: 7, height: 7)
                            Text(device.online ? L("mirror.device.online") : L("mirror.device.offline"))
                                .font(.caption)
                                .foregroundStyle(device.online ? theme.ready : theme.muted)
                        }
                        Text("\(device.syncedCount) / \(device.totalCount) \(L("mirror.device.synced_suffix"))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(theme.muted)
                    }
                }

                Spacer(minLength: 0)

                // "Only missing subtitles" filter toggle pill
                Button {
                    onlyMissingSubtitles.toggle()
                } label: {
                    HStack(spacing: 6) {
                        EarIcon(.subtitles, size: 13)
                        Text(L("device.only_missing_subtitles"))
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .foregroundStyle(onlyMissingSubtitles ? theme.brand : theme.muted)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(onlyMissingSubtitles ? theme.brandSoft : theme.well)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(onlyMissingSubtitles ? theme.brand.opacity(0.5) : theme.line, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                if !missingItems.isEmpty {
                    Button {
                        let targets = missingItems.map {
                            BackfillVideoTarget(videoId: $0.videoId, url: $0.url, title: $0.title)
                        }
                        Task { await backfillService.refetchMany(targets) }
                    } label: {
                        HStack(spacing: 6) {
                            if backfillService.isBusy {
                                ProgressView().controlSize(.mini)
                            } else {
                                EarIcon(.sparkles, size: 13)
                            }
                            Text(L("device.refetch_missing", missingItems.count))
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .foregroundStyle(.white)
                        .background(theme.brand, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(backfillService.isBusy)
                }
            }
            .padding(14)
            .background(theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))

            if filteredItems.isEmpty {
                VStack(spacing: 8) {
                    EarIcon(.smartphone, size: 26)
                        .foregroundStyle(theme.dim)
                    Text(allItems.isEmpty ? L("device.empty_videos") : L("device.empty_filtered"))
                        .font(.system(size: 13))
                        .foregroundStyle(theme.muted)
                }
                .frame(maxWidth: .infinity, minHeight: 220)
            } else {
                LazyVGrid(columns: gridColumns, spacing: 16) {
                    ForEach(filteredItems) { item in
                        DeviceVideoCard(
                            item: item,
                            stagedMeta: backfillService.stagedMap[item.videoId],
                            isBusy: backfillService.busyVideoIds.contains(item.videoId),
                            errorText: backfillService.errorByVideoId[item.videoId],
                            onRefetch: {
                                Task {
                                    await backfillService.refetchMany([
                                        BackfillVideoTarget(videoId: item.videoId, url: item.url, title: item.title),
                                    ])
                                }
                            }
                        )
                    }
                }
            }
        }
        .onAppear {
            backfillService.refreshStaged()
        }
    }
}

private struct DeviceVideoCard: View {
    @Environment(\.colorScheme) private var colorScheme

    let item: MirrorDeviceVideo
    let stagedMeta: StagedCaptionMeta?
    let isBusy: Bool
    let errorText: String?
    let onRefetch: () -> Void

    @State private var isHovered = false

    private var status: DeviceSubtitleStatus {
        SubtitleBackfillService.resolveStatus(for: item, stagedMeta: stagedMeta)
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        let badge = badgeStyle(theme: theme)

        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                PosterThumbnailView(url: item.resolvedThumbnailURL, cornerRadius: 10)

                VStack {
                    HStack {
                        Text(badge.label)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(badge.text)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(badge.bg, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        Spacer(minLength: 0)
                    }

                    Spacer(minLength: 0)

                    if let duration = item.formattedDuration {
                        HStack {
                            Spacer(minLength: 0)
                            Text(duration)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                    }
                }
                .padding(7)

                if isBusy {
                    ZStack {
                        Color.black.opacity(0.55)
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(L("action.refetching_subtitles"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.8), in: Capsule())
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isHovered ? theme.brand.opacity(0.55) : theme.line, lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.foreground)
                    .lineLimit(2)

                HStack(spacing: 6) {
                    let subtitleSummary = [item.subtitleLabel, item.secondarySubtitleLabel]
                        .compactMap { $0?.isEmpty == false ? $0 : nil }
                        .joined(separator: " · ")
                    Text(subtitleSummary.isEmpty ? L("device.subtitle.none") : subtitleSummary)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.muted)
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    if !isBusy {
                        Button(action: onRefetch) {
                            Text(L("action.refetch_subtitles"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(theme.foreground)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(theme.well, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let errorText, !errorText.isEmpty {
                    Text(errorText)
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.danger)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            if !isBusy { onRefetch() }
        }
        .contextMenu {
            Button(action: onRefetch) {
                Label(L("action.refetch_subtitles"), systemImage: "captions.bubble")
            }
            .disabled(isBusy)

            Button {
                let watchURL = item.url?.isEmpty == false ? item.url! : YouTubeURLParser.canonicalWatchURL(videoId: item.videoId)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(watchURL, forType: .string)
            } label: {
                Label(L("action.copy_url"), systemImage: "link")
            }
        }
    }

    private func badgeStyle(theme: EarTheme) -> (label: String, bg: Color, text: Color) {
        switch status {
        case .bilingual:
            return (L("device.subtitle.bilingual"), theme.readySoft, theme.ready)
        case .pendingSync:
            return (L("device.subtitle.pending_sync"), theme.brandSoft, theme.brand)
        case .single:
            return (L("device.subtitle.single"), theme.well, theme.muted)
        case .none:
            return (L("device.subtitle.none"), theme.dangerSoft, theme.danger)
        }
    }
}
