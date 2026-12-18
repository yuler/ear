import SwiftUI

/// Fixed bottom horizontal Discover strip on the Library page (`09-desktop` 01a).
/// Automatically hidden while searching or in batch selection mode.
struct LibraryDiscoverStrip: View {
    @Environment(\.colorScheme) private var colorScheme

    let items: [DiscoverItem]
    let isLoading: Bool
    let libraryStore: LibraryStore
    let downloadManager: DownloadManager
    let onBrowseAll: () -> Void
    let onSelectItem: (DiscoverItem) -> Void
    let onOpenEntry: (LibraryEntry) -> Void

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "safari")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.brand)

                Text(String(localized: "sidebar.discover"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.foreground)

                Text("· \(String(localized: "discover.strip_subtitle"))")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.muted)

                Spacer()

                Button(action: onBrowseAll) {
                    HStack(spacing: 3) {
                        Text(String(localized: "discover.browse_all"))
                            .font(.system(size: 11.5, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(theme.brand)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)

            if isLoading && items.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(String(localized: "discover.loading"))
                        .font(.caption)
                        .foregroundStyle(theme.muted)
                }
                .padding(.horizontal, 20)
                .frame(height: 118, alignment: .center)
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    LazyHStack(spacing: 12) {
                        ForEach(Array(items.prefix(12))) { item in
                            stripCard(item, theme: theme)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)
                }
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(theme.raised)
        .overlay(alignment: .top) {
            Rectangle().fill(theme.line).frame(height: 1)
        }
    }

    private func stripCard(_ item: DiscoverItem, theme: EarTheme) -> some View {
        let existing = libraryStore.entry(for: item.videoId)
        let activeTask = downloadManager.tasks[item.videoId]
        let isDownloaded = existing?.state == .ready
        let isDownloading = activeTask.map {
            $0.stage == .starting || $0.stage == .downloading || $0.stage == .merging
        } ?? false

        return Button {
            if let existing, existing.state == .ready {
                onOpenEntry(existing)
            } else {
                onSelectItem(item)
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                ZStack {
                    PosterThumbnailView(url: URL(string: item.thumbnailUrl), cornerRadius: 8)

                    VStack {
                        HStack {
                            Spacer(minLength: 0)
                            if isDownloaded {
                                Text(String(localized: "discover.badge.downloaded"))
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 2)
                                    .background(theme.ready, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            } else if isDownloading, let task = activeTask {
                                Text("\(Int(task.percent.rounded()))%")
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 2)
                                    .background(theme.brand, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            } else {
                                Text(item.level)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 2)
                                    .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                        }

                        Spacer(minLength: 0)

                        HStack {
                            Spacer(minLength: 0)
                            Text(item.formattedDuration)
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                    }
                    .padding(6)

                    if isDownloading, let task = activeTask {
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
                .frame(width: 176, height: 99)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(theme.line, lineWidth: 1)
                )

                Text(item.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.foreground)
                    .lineLimit(1)
                    .frame(width: 176, alignment: .leading)

                Text("\(item.author ?? item.language.uppercased()) · \(item.level)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.muted)
                    .lineLimit(1)
                    .frame(width: 176, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }
}
