import AppKit
import SwiftUI

/// Curated language-learning material browser aligned with `desktop/views/discover/DiscoverView.tsx`.
struct DiscoverView: View {
    @Environment(\.colorScheme) private var colorScheme

    let discoverService: DiscoverService
    let libraryStore: LibraryStore
    let downloadManager: DownloadManager
    let searchText: String
    let onBackToLibrary: () -> Void
    let onSelectItem: (DiscoverItem) -> Void
    let onOpenEntry: (LibraryEntry) -> Void
    var onClearSearch: (() -> Void)? = nil

    @State private var selectedLanguage: String? = "en"
    @State private var selectedLevel: String? = nil
    @State private var focusedIndex: Int? = nil
    @State private var backHovered = false
    @State private var refreshHovered = false

    private let columns = [
        GridItem(.adaptive(minimum: 200, maximum: 320), spacing: 16),
    ]

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        let languages = DiscoverCatalog.availableLanguages(in: discoverService.items)
        let effectiveLang = languages.contains(selectedLanguage ?? "") ? selectedLanguage : languages.first
        let levels = DiscoverCatalog.availableLevels(in: discoverService.items, language: effectiveLang)
        let filtered = DiscoverCatalog.filter(
            items: discoverService.items,
            language: effectiveLang,
            level: selectedLevel,
            searchQuery: searchText
        )

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                controlBar(theme: theme, languages: languages, activeLanguage: effectiveLang, levels: levels)

                if discoverService.isLoading && discoverService.items.isEmpty {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(0..<8, id: \.self) { _ in
                            DiscoverCardSkeletonView()
                        }
                    }
                } else if let error = discoverService.errorMessage, discoverService.items.isEmpty {
                    VStack(spacing: 8) {
                        Text(L("discover.error_title"))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(theme.foreground)
                        Text(error)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.muted)
                            .multilineTextAlignment(.center)
                        Button {
                            Task { await discoverService.load(refresh: true) }
                        } label: {
                            Text(L("action.retry"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(theme.brand, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                } else if filtered.isEmpty {
                    let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                    VStack(spacing: 12) {
                        Text(trimmed.isEmpty ? L("discover.empty_title") : L("library.search_empty", trimmed))
                            .font(.system(size: 14))
                            .foregroundStyle(theme.muted)
                        Button {
                            selectedLevel = nil
                            if !trimmed.isEmpty {
                                onClearSearch?()
                            }
                        } label: {
                            Text(trimmed.isEmpty ? L("discover.reset_filters") : L("library.clear_search"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.foreground)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 64)
                } else {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, item in
                            let existing = libraryStore.entry(for: item.videoId)
                            DiscoverCardView(
                                item: item,
                                existingEntry: existing,
                                activeTask: downloadManager.tasks[item.videoId],
                                isKeyboardFocused: focusedIndex == idx,
                                onPress: {
                                    focusedIndex = idx
                                    if let existing, existing.state == .ready {
                                        onOpenEntry(existing)
                                    } else {
                                        onSelectItem(item)
                                    }
                                }
                            )
                        }
                    }
                }
            }
            .frame(maxWidth: 1440, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .background(theme.ground)
        .task {
            await discoverService.loadIfNeeded()
        }
    }

    private func controlBar(
        theme: EarTheme,
        languages: [String],
        activeLanguage: String?,
        levels: [String]
    ) -> some View {
        let activeDownloads = downloadManager.activeCount

        return HStack(spacing: 12) {
            // Back to Library button with blue active-download badge
            Button(action: onBackToLibrary) {
                HStack(spacing: 4) {
                    EarIcon(.chevronLeft, size: 14)
                        .foregroundStyle(theme.muted)
                    Text(L("sidebar.library"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.foreground)
                    if activeDownloads > 0 {
                        Text("\(activeDownloads)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .frame(minWidth: 18)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(theme.brand, in: Capsule())
                            .padding(.leading, 2)
                    }
                }
                .padding(.leading, 6)
                .padding(.trailing, 10)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(backHovered ? theme.well : theme.well.opacity(0.6))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(theme.line, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .onHover { backHovered = $0 }

            Rectangle()
                .fill(theme.line)
                .frame(width: 1, height: 16)

            // Language group + Level chips (matching `DiscoverFilters.tsx`)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    if !languages.isEmpty {
                        HStack(spacing: 2) {
                            ForEach(languages, id: \.self) { lang in
                                filterChip(
                                    title: DiscoverCatalog.languageLabel(for: lang),
                                    active: activeLanguage == lang,
                                    theme: theme
                                ) {
                                    selectedLanguage = lang
                                    selectedLevel = nil
                                }
                            }
                        }
                        .padding(2)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(theme.line, lineWidth: 1)
                        )
                    }

                    if !levels.isEmpty {
                        HStack(spacing: 2) {
                            filterChip(
                                title: L("discover.filter.all_levels"),
                                active: selectedLevel == nil,
                                theme: theme
                            ) {
                                selectedLevel = nil
                            }
                            ForEach(levels, id: \.self) { level in
                                filterChip(
                                    title: level,
                                    active: selectedLevel == level,
                                    theme: theme
                                ) {
                                    selectedLevel = (selectedLevel == level) ? nil : level
                                }
                            }
                        }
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
                        EarIcon(.repeat, size: 13)
                            .foregroundStyle(theme.muted)
                    }
                }
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(refreshHovered ? theme.well : Color.clear)
                )
            }
            .buttonStyle(.plain)
            .disabled(discoverService.isLoading)
            .onHover { refreshHovered = $0 }
            .help(L("action.refresh"))
        }
    }

    private func filterChip(
        title: String,
        active: Bool,
        theme: EarTheme,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(active ? .white : theme.muted)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(active ? theme.brand : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }
}
