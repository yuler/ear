import AppKit
import SwiftUI

/// Shell loading placeholder matching `DiscoverCardSkeleton` in `desktop/views/discover/DiscoverCard.tsx`.
struct DiscoverCardSkeletonView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    ZStack {
                        theme.well
                        VStack {
                            HStack {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(theme.accent)
                                    .frame(width: 28, height: 16)
                                Spacer(minLength: 0)
                            }
                            Spacer(minLength: 0)
                            HStack {
                                Spacer(minLength: 0)
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(theme.accent)
                                    .frame(width: 40, height: 16)
                            }
                        }
                        .padding(6)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(theme.line.opacity(0.6), lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(theme.well)
                    .frame(height: 14)
                    .frame(maxWidth: .infinity)
                    .padding(.trailing, 16)

                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(theme.well)
                    .frame(height: 14)
                    .frame(maxWidth: .infinity)
                    .padding(.trailing, 64)
            }
            .padding(.horizontal, 2)
            .padding(.top, 2)
        }
        .padding(6)
    }
}

/// Shared Discover recommendation card matching `desktop/views/discover/DiscoverCard.tsx` 1:1:
/// 16:9 poster (CEFR top-left, duration bottom-right, blue check circle top-right if downloaded,
/// dimmed + centered % + bottom bar when downloading) + 2-line title below (no author line, no rest border).
struct DiscoverCardView: View {
    @Environment(\.colorScheme) private var colorScheme

    let item: DiscoverItem
    let existingEntry: LibraryEntry?
    let activeTask: DownloadTaskItem?
    var isKeyboardFocused: Bool = false
    let onPress: () -> Void
    var onOpenFolder: ((LibraryEntry) -> Void)? = nil

    @State private var isHovered = false

    private var readyEntry: LibraryEntry? {
        guard let entry = existingEntry, entry.state == .ready else { return nil }
        return entry
    }

    private var isDownloaded: Bool { readyEntry != nil }

    private var isDownloading: Bool {
        guard let task = activeTask else { return false }
        return task.stage == .starting || task.stage == .downloading || task.stage == .merging
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        Button {
            guard !isDownloading else { return }
            onPress()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    PosterThumbnailView(url: URL(string: item.thumbnailUrl), cornerRadius: 8)
                        .saturation(isDownloading ? 0.4 : 1.0)
                        .brightness(isDownloading ? -0.18 : 0)

                    // Top-left CEFR/JLPT level + top-right downloaded check + bottom-right duration
                    VStack {
                        HStack(alignment: .top) {
                            Text(item.level)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4, style: .continuous))

                            Spacer(minLength: 0)

                            if isDownloaded && !isDownloading {
                                EarIcon(.check, size: 12)
                                    .foregroundStyle(.white)
                                    .frame(width: 24, height: 24)
                                    .background(theme.brand, in: Circle())
                                    .help(L("discover.badge.downloaded"))
                            }
                        }

                        Spacer(minLength: 0)

                        HStack {
                            Spacer(minLength: 0)
                            if !item.formattedDuration.isEmpty {
                                Text(item.formattedDuration)
                                    .font(.system(size: 11, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                        }
                    }
                    .padding(6)

                    if isDownloading, let task = activeTask {
                        Text("\(Int(task.percent.rounded()))%")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.6), in: Capsule())

                        VStack {
                            Spacer(minLength: 0)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Rectangle().fill(Color.black.opacity(0.45))
                                    Rectangle()
                                        .fill(theme.brand)
                                        .frame(width: geo.size.width * CGFloat(min(max(task.percent, 0), 100) / 100.0))
                                }
                            }
                            .frame(height: 3)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                Text(item.title)
                    .font(.system(size: 14, weight: .medium))
                    .lineSpacing(2)
                    .foregroundStyle(theme.foreground)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovered || isKeyboardFocused ? theme.well : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isKeyboardFocused ? theme.brand : Color.clear, lineWidth: isKeyboardFocused ? 2 : 0)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            if let entry = readyEntry {
                Button {
                    onPress()
                } label: {
                    Label(L("action.play"), systemImage: "play.circle")
                }

                if let onOpenFolder {
                    Button {
                        onOpenFolder(entry)
                    } label: {
                        Label(L("action.open_folder"), systemImage: "folder")
                    }
                }
            } else {
                Button {
                    onPress()
                } label: {
                    Label(L("discover.configure_download"), systemImage: "arrow.down.circle")
                }
            }

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.youtubeURL, forType: .string)
                ToastCenter.shared.show(L("toast.link_copied"))
            } label: {
                Label(L("action.copy_url"), systemImage: "link")
            }
        }
    }
}

private struct HorizontalScrollMetrics: Equatable {
    var offset: CGFloat = 0
    var contentWidth: CGFloat = 1
    var containerWidth: CGFloat = 1
}

/// Fixed bottom horizontal Discover strip on the Library page.
/// Matches `desktop/views/LibraryDiscoverStrip.tsx` 1:1.
struct LibraryDiscoverStrip: View {
    @Environment(\.colorScheme) private var colorScheme

    let items: [DiscoverItem]
    let isLoading: Bool
    let libraryStore: LibraryStore
    let downloadManager: DownloadManager
    let settings: AppSettings
    let onBrowseAll: () -> Void
    let onSelectItem: (DiscoverItem) -> Void
    let onOpenEntry: (LibraryEntry) -> Void

    @State private var browseHovered = false
    @State private var scrollPosition = ScrollPosition(edge: .leading)
    @State private var scrollMetrics = HorizontalScrollMetrics()
    @State private var thumbHovered = false
    @State private var thumbDragging = false

    private static let cardWidth: CGFloat = 220
    private static let stripHeight: CGFloat = 184
    private static let previewLimit = 12
    private static let skeletonCount = 6

    private var previewItems: [DiscoverItem] {
        Array(items.prefix(Self.previewLimit))
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                // Header row: compass + Discover · Curated picks — click to configure & download | Browse all >
                HStack(spacing: 8) {
                    HStack(spacing: 8) {
                        EarIcon(.compass, size: 14)
                            .foregroundStyle(theme.muted)

                        Text(L("sidebar.discover"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.muted)

                        Text("· \(L("discover.strip_subtitle"))")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.dim)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Button(action: onBrowseAll) {
                        HStack(spacing: 4) {
                            Text(L("discover.browse_all"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.muted)
                            EarIcon(.chevronRight, size: 12)
                                .foregroundStyle(theme.muted)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(browseHovered ? theme.well : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                    .onHover { browseHovered = $0 }
                }
                .padding(.horizontal, 4)

                if isLoading && previewItems.isEmpty {
                    HStack(spacing: 12) {
                        ForEach(0..<Self.skeletonCount, id: \.self) { _ in
                            DiscoverCardSkeletonView()
                                .frame(width: Self.cardWidth)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: Self.stripHeight, alignment: .top)
                    .clipped()
                } else if !previewItems.isEmpty {
                    VStack(spacing: 6) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 12) {
                                ForEach(previewItems) { item in
                                    let existing = libraryStore.entry(for: item.videoId)
                                    DiscoverCardView(
                                        item: item,
                                        existingEntry: existing,
                                        activeTask: downloadManager.tasks[item.videoId],
                                        onPress: {
                                            if let existing, existing.state == .ready {
                                                onOpenEntry(existing)
                                            } else {
                                                onSelectItem(item)
                                            }
                                        },
                                        onOpenFolder: { entry in
                                            if let url = libraryStore.resolvedMediaURL(
                                                for: entry,
                                                downloadFolder: settings.downloadFolder.isEmpty ? nil : settings.downloadFolder
                                            ) {
                                                NSWorkspace.shared.activateFileViewerSelecting([url])
                                            } else {
                                                NSWorkspace.shared.open(settings.effectiveDownloadFolder(paths: libraryStore.paths))
                                            }
                                        }
                                    )
                                    .frame(width: Self.cardWidth)
                                }
                            }
                        }
                        .scrollPosition($scrollPosition)
                        .onScrollGeometryChange(for: HorizontalScrollMetrics.self) { geo in
                            HorizontalScrollMetrics(
                                offset: geo.contentOffset.x,
                                contentWidth: geo.contentSize.width,
                                containerWidth: geo.containerSize.width
                            )
                        } action: { _, newMetrics in
                            scrollMetrics = newMetrics
                        }
                        .frame(height: Self.stripHeight)

                        // Persistent rounded pill scrollbar track matching Desktop `Scrollbar mode="always"`
                        persistentScrollbar(theme: theme)
                    }
                }
            }
            .frame(maxWidth: 1440, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)
        }
        .background(theme.ground)
        .overlay(alignment: .top) {
            Rectangle().fill(theme.line.opacity(0.6)).frame(height: 1)
        }
    }

    private func persistentScrollbar(theme: EarTheme) -> some View {
        GeometryReader { geo in
            let trackW = max(1, geo.size.width - 4)
            let contentW = max(scrollMetrics.contentWidth, 1)
            let containerW = max(scrollMetrics.containerWidth, 1)
            let maxScroll = max(0, contentW - containerW)
            let fraction = min(1, containerW / contentW)
            let thumbW = max(36, trackW * fraction)
            let availableTravel = max(0, trackW - thumbW)
            let progress = maxScroll > 0 ? min(1, max(0, scrollMetrics.offset / maxScroll)) : 0
            let thumbOffset = availableTravel * progress

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(theme.well.opacity(0.6))

                Capsule()
                    .fill(
                        thumbDragging
                            ? theme.foreground.opacity(0.7)
                            : (thumbHovered ? theme.muted : theme.dim.opacity(0.7))
                    )
                    .frame(width: thumbW, height: 6)
                    .offset(x: 2 + thumbOffset)
            }
            .contentShape(Rectangle())
            .onHover { thumbHovered = $0 }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        thumbDragging = true
                        guard maxScroll > 0, availableTravel > 0 else { return }
                        let targetCenter = value.location.x - 2 - thumbW / 2
                        let clampedRatio = min(1, max(0, targetCenter / availableTravel))
                        scrollPosition.scrollTo(x: clampedRatio * maxScroll)
                    }
                    .onEnded { _ in
                        thumbDragging = false
                    }
            )
        }
        .frame(height: 10)
    }
}
