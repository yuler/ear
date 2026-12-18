import SwiftUI

/// Curated language-learning material browser aligned with `09-desktop` (02a/02b).
struct DiscoverView: View {
    @Environment(\.colorScheme) private var colorScheme

    let discoverService: DiscoverService
    let libraryStore: LibraryStore
    let downloadManager: DownloadManager
    let searchText: String
    let onBackToLibrary: () -> Void
    let onSelectItem: (DiscoverItem) -> Void
    let onOpenEntry: (LibraryEntry) -> Void

    @State private var selectedLanguage: String? = nil
    @State private var selectedLevel: String? = nil

    private let columns = [
        GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 14),
    ]

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        let languages = DiscoverCatalog.availableLanguages(in: discoverService.items)
        let levels = DiscoverCatalog.availableLevels(in: discoverService.items, language: selectedLanguage)
        let filtered = DiscoverCatalog.filter(
            items: discoverService.items,
            language: selectedLanguage,
            level: selectedLevel,
            searchQuery: searchText
        )

        VStack(spacing: 0) {
            controlBar(theme: theme, languages: languages, levels: levels)

            if discoverService.isLoading && discoverService.items.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(String(localized: "discover.loading"))
                        .font(.callout)
                        .foregroundStyle(theme.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = discoverService.errorMessage, discoverService.items.isEmpty {
                ContentUnavailableView {
                    Label(String(localized: "discover.error_title"), systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button(String(localized: "action.retry")) {
                        Task { await discoverService.load(refresh: true) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.brand)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filtered.isEmpty {
                ContentUnavailableView {
                    Label(String(localized: "discover.empty_title"), systemImage: "safari")
                } description: {
                    Text(String(localized: "discover.empty_subtitle"))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(filtered) { item in
                            DiscoverPosterCard(
                                item: item,
                                existingEntry: libraryStore.entry(for: item.videoId),
                                activeTask: downloadManager.tasks[item.videoId],
                                theme: theme,
                                onTap: {
                                    if let entry = libraryStore.entry(for: item.videoId), entry.state == .ready {
                                        onOpenEntry(entry)
                                    } else {
                                        onSelectItem(item)
                                    }
                                }
                            )
                        }
                    }
                    .padding(20)
                }
            }
        }
        .background(theme.ground)
        .task {
            await discoverService.loadIfNeeded()
        }
    }

    private func controlBar(theme: EarTheme, languages: [String], levels: [String]) -> some View {
        let activeDownloads = downloadManager.activeCount

        return HStack(spacing: 10) {
            // Back to Library button with blue active-download badge
            Button(action: onBackToLibrary) {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                    Text(String(localized: "sidebar.library"))
                        .font(.system(size: 12, weight: .medium))
                    if activeDownloads > 0 {
                        Text("\(activeDownloads)")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1)
                            .background(theme.brand, in: Capsule())
                    }
                }
                .foregroundStyle(theme.foreground)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(theme.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Rectangle()
                .fill(theme.line)
                .frame(width: 1, height: 18)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    // Language segmented pills
                    HStack(spacing: 2) {
                        segPill(
                            title: String(localized: "discover.filter.all"),
                            isSelected: selectedLanguage == nil,
                            theme: theme
                        ) {
                            selectedLanguage = nil
                            selectedLevel = nil
                        }
                        ForEach(languages, id: \.self) { lang in
                            segPill(
                                title: DiscoverCatalog.languageLabel(for: lang),
                                isSelected: selectedLanguage == lang,
                                theme: theme
                            ) {
                                selectedLanguage = lang
                                if let lvl = selectedLevel,
                                   !DiscoverCatalog.availableLevels(in: discoverService.items, language: lang).contains(lvl) {
                                    selectedLevel = nil
                                }
                            }
                        }
                    }
                    .padding(2)
                    .background(theme.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.line, lineWidth: 1))

                    // CEFR / JLPT difficulty segmented pills
                    if !levels.isEmpty {
                        HStack(spacing: 2) {
                            segPill(
                                title: String(localized: "discover.filter.all_levels"),
                                isSelected: selectedLevel == nil,
                                theme: theme
                            ) {
                                selectedLevel = nil
                            }
                            ForEach(levels, id: \.self) { level in
                                segPill(
                                    title: level,
                                    isSelected: selectedLevel == level,
                                    theme: theme
                                ) {
                                    selectedLevel = (selectedLevel == level) ? nil : level
                                }
                            }
                        }
                        .padding(2)
                        .background(theme.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                    }
                }
            }

            Spacer(minLength: 4)

            Button {
                Task { await discoverService.load(refresh: true) }
            } label: {
                Group {
                    if discoverService.isLoading {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .medium))
                    }
                }
                .foregroundStyle(theme.muted)
                .frame(width: 28, height: 28)
                .background(theme.well, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(discoverService.isLoading)
            .help(String(localized: "action.refresh"))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(theme.ground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.line).frame(height: 1)
        }
    }

    private func segPill(
        title: String,
        isSelected: Bool,
        theme: EarTheme,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .foregroundStyle(isSelected ? theme.foreground : theme.muted)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? theme.card : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(isSelected ? theme.line : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

private struct DiscoverPosterCard: View {
    let item: DiscoverItem
    let existingEntry: LibraryEntry?
    let activeTask: DownloadTaskItem?
    let theme: EarTheme
    let onTap: () -> Void

    @State private var isHovered = false

    private var isDownloaded: Bool {
        existingEntry?.state == .ready
    }

    private var isDownloading: Bool {
        guard let task = activeTask else { return false }
        return task.stage == .starting || task.stage == .downloading || task.stage == .merging
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 7) {
                ZStack {
                    PosterThumbnailView(url: URL(string: item.thumbnailUrl), cornerRadius: 10)

                    VStack {
                        HStack {
                            Spacer(minLength: 0)
                            if isDownloaded {
                                Text(String(localized: "discover.badge.downloaded"))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 2.5)
                                    .background(theme.ready, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            } else if isDownloading, let task = activeTask {
                                Text("\(String(localized: "download.stage.downloading")) \(Int(task.percent.rounded()))%")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 2.5)
                                    .background(theme.brand, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            } else {
                                Text(item.language.uppercased())
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2.5)
                                    .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }
                        }

                        Spacer(minLength: 0)

                        HStack {
                            Spacer(minLength: 0)
                            Text(item.formattedDuration)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                    }
                    .padding(7)

                    // In-place download progress bar overlay at bottom of poster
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
                            .frame(height: 3.5)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            isHovered ? theme.brand.opacity(0.6) : theme.line,
                            lineWidth: 1
                        )
                )

                VStack(alignment: .leading, spacing: 2.5) {
                    Text(item.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.foreground)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 5) {
                        if let author = item.author, !author.isEmpty {
                            Text(author)
                            Text("·")
                        }
                        Text(item.language.uppercased())
                        Text("·")
                        Text(item.level)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(theme.muted)
                    .lineLimit(1)
                }
                .padding(.horizontal, 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
