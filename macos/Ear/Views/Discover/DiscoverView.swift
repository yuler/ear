import SwiftUI

/// Curated language-learning material browser backed by `ear discover --json`.
struct DiscoverView: View {
    @Environment(\.colorScheme) private var colorScheme

    let discoverService: DiscoverService
    let libraryStore: LibraryStore
    let downloadManager: DownloadManager
    let searchText: String
    let onOpenEntry: (LibraryEntry) -> Void

    @State private var selectedLanguage: String? = nil
    @State private var selectedLevel: String? = nil

    private let columns = [
        GridItem(.adaptive(minimum: 250, maximum: 340), spacing: 16),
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
            filterBar(theme: theme, languages: languages, levels: levels)

            if discoverService.isLoading && discoverService.items.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(String(localized: "discover.loading"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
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
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filtered.isEmpty {
                ContentUnavailableView {
                    Label(String(localized: "discover.empty_title"), systemImage: "sparkles")
                } description: {
                    Text(String(localized: "discover.empty_subtitle"))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(filtered) { item in
                            DiscoverItemCard(
                                item: item,
                                existingEntry: libraryStore.entry(for: item.videoId),
                                activeTask: downloadManager.tasks[item.videoId],
                                theme: theme,
                                onDownload: {
                                    downloadManager.startDownload(
                                        urlOrId: item.videoId,
                                        title: item.title,
                                        thumbnailUrl: item.thumbnailUrl
                                    )
                                },
                                onOpen: { entry in
                                    onOpenEntry(entry)
                                }
                            )
                        }
                    }
                    .padding(20)
                }
            }
        }
        .background(theme.groupedGround)
        .task {
            await discoverService.loadIfNeeded()
        }
    }

    private func filterBar(theme: EarTheme, languages: [String], levels: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                filterPill(
                    title: String(localized: "discover.filter.all"),
                    isSelected: selectedLanguage == nil,
                    theme: theme
                ) {
                    selectedLanguage = nil
                    selectedLevel = nil
                }

                ForEach(languages, id: \.self) { lang in
                    filterPill(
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

                Spacer()

                if discoverService.isLoading {
                    ProgressView()
                        .controlSize(.small)
                }

                Button {
                    Task { await discoverService.load(refresh: true) }
                } label: {
                    Label(String(localized: "action.refresh"), systemImage: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(discoverService.isLoading)
            }

            if !levels.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        filterPill(
                            title: String(localized: "discover.filter.all_levels"),
                            isSelected: selectedLevel == nil,
                            theme: theme,
                            compact: true
                        ) {
                            selectedLevel = nil
                        }

                        ForEach(levels, id: \.self) { level in
                            filterPill(
                                title: level,
                                isSelected: selectedLevel == level,
                                theme: theme,
                                compact: true
                            ) {
                                selectedLevel = (selectedLevel == level) ? nil : level
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(theme.well)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.line).frame(height: 1)
        }
    }

    private func filterPill(
        title: String,
        isSelected: Bool,
        theme: EarTheme,
        compact: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font((compact ? Font.caption : Font.callout).weight(.medium))
                .padding(.horizontal, compact ? 9 : 11)
                .padding(.vertical, compact ? 3 : 5)
                .foregroundStyle(isSelected ? .white : .secondary)
                .background(
                    Capsule().fill(isSelected ? theme.brand : theme.card)
                )
                .overlay(
                    Capsule().strokeBorder(isSelected ? theme.brand : theme.line, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

private struct DiscoverItemCard: View {
    let item: DiscoverItem
    let existingEntry: LibraryEntry?
    let activeTask: DownloadTaskItem?
    let theme: EarTheme
    let onDownload: () -> Void
    let onOpen: (LibraryEntry) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                PosterThumbnailView(url: URL(string: item.thumbnailUrl), cornerRadius: 8)

                HStack(spacing: 5) {
                    Text(item.level)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(theme.brand, in: Capsule())
                        .foregroundStyle(.white)

                    Text(item.formattedDuration)
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.76), in: Capsule())
                        .foregroundStyle(.white)
                }
                .padding(8)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.headline)
                    .lineLimit(2)

                if let author = item.author, !author.isEmpty {
                    Text(author)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let desc = item.description, !desc.isEmpty {
                    Text(desc)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 0)

            HStack {
                if !item.tags.isEmpty {
                    Text(item.tags.prefix(2).joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                actionButton
            }
        }
        .padding(12)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(theme.line, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var actionButton: some View {
        if let entry = existingEntry, entry.state == .ready {
            Button {
                onOpen(entry)
            } label: {
                Label(String(localized: "action.open"), systemImage: "play.fill")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.borderedProminent)
            .tint(theme.ready)
            .controlSize(.small)
        } else if let task = activeTask,
                  task.stage == .starting || task.stage == .downloading || task.stage == .merging {
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                Text("\(Int(task.percent.rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        } else {
            Button(action: onDownload) {
                Label(String(localized: "action.download"), systemImage: "arrow.down.circle")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.borderedProminent)
            .tint(theme.brand)
            .controlSize(.small)
        }
    }
}
