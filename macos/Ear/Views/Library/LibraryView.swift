// Header, Mirror device panel, and floating batch bar live in `LibraryChromeViews.swift`.
import AppKit
import SwiftUI

struct LibraryView: View {
    @Environment(\.colorScheme) private var colorScheme

    let libraryStore: LibraryStore
    let downloadManager: DownloadManager
    let discoverService: DiscoverService
    let mirrorService: MirrorService
    let backfillService: SubtitleBackfillService
    let mergeCoordinator: DownloadMergeCoordinator
    let settings: AppSettings
    let searchText: String
    let heroNamespace: Namespace.ID

    @Binding var selectionMode: Bool
    @Binding var selectedVideoIds: Set<String>

    let onOpenEntry: (LibraryEntry) -> Void
    let onSelectDiscoverItem: (DiscoverItem) -> Void
    let onBrowseDiscover: () -> Void
    let onFocusOmnibar: () -> Void
    var onClearSearch: (() -> Void)? = nil

    @State private var activeSourceId: String = "local"
    @State private var focusedIndex: Int? = nil
    @State private var showBatchDeleteConfirm = false

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool { !trimmedSearch.isEmpty }

    private var pairedDevices: [MirrorDevice] {
        mirrorService.snapshot?.devices ?? []
    }

    private var activeDevice: MirrorDevice? {
        guard activeSourceId != "local" else { return nil }
        return pairedDevices.first { $0.id == activeSourceId }
    }

    private var filteredEntries: [LibraryEntry] {
        guard isSearching else { return libraryStore.entries }
        let tokens = trimmedSearch.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return libraryStore.entries }
        return libraryStore.entries.filter { entry in
            let haystack = [
                entry.title,
                entry.site,
                entry.quality,
                entry.subtitleLabel,
                entry.note,
                entry.videoId,
            ]
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    private var filteredDownloads: [DownloadTaskItem] {
        guard isSearching else { return downloadManager.sortedTasks }
        let tokens = trimmedSearch.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return downloadManager.sortedTasks }
        return downloadManager.sortedTasks.filter { task in
            let haystack = [task.title, task.qualityLabel, task.videoId]
                .joined(separator: " ")
                .lowercased()
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    private var allVisibleSelected: Bool {
        !filteredEntries.isEmpty && filteredEntries.allSatisfy { selectedVideoIds.contains($0.videoId) }
    }

    // Matches Desktop `POSTER_GRID_STYLE`: `repeat(auto-fill, minmax(200px, 1fr))` with `gap: 16`
    private let gridColumns = [
        GridItem(.adaptive(minimum: 200, maximum: 320), spacing: 16),
    ]

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        let totalCount = activeDevice?.inventory?.count ?? activeDevice?.syncedCount ?? (libraryStore.entries.count + downloadManager.sortedTasks.count)
        let visibleCount = activeDevice?.inventory?.count ?? activeDevice?.syncedCount ?? (filteredEntries.count + filteredDownloads.count)
        let folderURL = settings.effectiveDownloadFolder(paths: libraryStore.paths)

        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        LibraryHeaderView(
                            visibleCount: visibleCount,
                            totalCount: totalCount,
                            isSearching: isSearching,
                            canSelect: !filteredEntries.isEmpty,
                            pairedDevices: pairedDevices,
                            activeSourceId: $activeSourceId,
                            selectionMode: $selectionMode,
                            allVisibleSelected: allVisibleSelected,
                            folderURL: folderURL,
                            onToggleSelectionMode: {
                                selectionMode.toggle()
                                if !selectionMode { selectedVideoIds.removeAll() }
                            },
                            onToggleSelectAll: toggleSelectAll
                        )

                        if let device = activeDevice {
                            DeviceLibraryView(
                                device: device,
                                searchText: searchText,
                                backfillService: backfillService,
                                wantBilingual: settings.showBilingualSubtitles
                            )
                        } else {
                            if !filteredDownloads.isEmpty {
                                activeDownloadsSection(theme: theme)
                            }

                            if filteredEntries.isEmpty && filteredDownloads.isEmpty {
                                emptyStateView(theme: theme)
                            } else if !filteredEntries.isEmpty {
                                LazyVGrid(columns: gridColumns, spacing: 16) {
                                    ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { idx, entry in
                                        LibraryGridCard(
                                            entry: entry,
                                            posterURL: libraryStore.resolvedPosterURL(for: entry),
                                            selectionMode: selectionMode,
                                            isSelected: selectedVideoIds.contains(entry.videoId),
                                            isKeyboardFocused: focusedIndex == idx,
                                            mergePhase: mergeCoordinator.cardPhases[entry.videoId],
                                            heroNamespace: heroNamespace,
                                            onToggleSelect: {
                                                toggleSelection(entry.videoId)
                                            }
                                        )
                                        .onTapGesture {
                                            focusedIndex = idx
                                            if selectionMode {
                                                toggleSelection(entry.videoId)
                                            } else {
                                                onOpenEntry(entry)
                                            }
                                        }
                                        .contextMenu {
                                            entryContextMenu(for: entry)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: 1440, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, selectionMode ? 96 : 24)
                    .frame(maxWidth: .infinity)
                }

                // Fixed bottom Discover strip (hidden while searching or in batch-selection mode)
                if !isSearching && !selectionMode && activeDevice == nil && (!discoverService.items.isEmpty || discoverService.isLoading) {
                    LibraryDiscoverStrip(
                        items: discoverService.items,
                        isLoading: discoverService.isLoading,
                        libraryStore: libraryStore,
                        downloadManager: downloadManager,
                        settings: settings,
                        onBrowseAll: onBrowseDiscover,
                        onSelectItem: onSelectDiscoverItem,
                        onOpenEntry: onOpenEntry
                    )
                }
            }
            .background(theme.ground)

            if selectionMode {
                LibraryBatchBar(
                    selectedCount: selectedVideoIds.count,
                    isRefetching: backfillService.isBusy,
                    onOpenFolder: openSelectedFolder,
                    onRefetchSubtitles: {
                        let targets = filteredEntries
                            .filter { selectedVideoIds.contains($0.videoId) }
                            .map { BackfillVideoTarget(videoId: $0.videoId, url: $0.url, title: $0.title) }
                        Task { await backfillService.refetchMany(targets) }
                        selectionMode = false
                        selectedVideoIds.removeAll()
                    },
                    onDelete: {
                        showBatchDeleteConfirm = true
                    },
                    onExit: {
                        selectionMode = false
                        selectedVideoIds.removeAll()
                    }
                )
                .padding(.bottom, 20)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Floating shared-element merge flight overlay (`DownloadMergeOverlay`)
            DownloadMergeOverlayView(coordinator: mergeCoordinator)
        }
        .coordinateSpace(name: "ear.library.stage")
        .onPreferenceChange(MergeAnchorPreferenceKey.self) { anchors in
            mergeCoordinator.updateAnchors(anchors)
        }
        .animation(.easeInOut(duration: 0.16), value: selectionMode)
        .onKeyPress { press in
            handleLibraryKeyPress(press)
        }
        .confirmationDialog(
            L("library.delete_confirm.title", selectedVideoIds.count),
            isPresented: $showBatchDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button(L("library.delete_from_library"), role: .destructive) {
                deleteSelected(deleteMediaFile: false)
            }
            Button(L("library.delete_with_media"), role: .destructive) {
                deleteSelected(deleteMediaFile: true)
            }
            Button(L("action.cancel"), role: .cancel) {}
        } message: {
            Text(L("library.delete_confirm.message"))
        }
        .onChange(of: pairedDevices) { _, devices in
            if activeSourceId != "local" && !devices.contains(where: { $0.id == activeSourceId }) {
                activeSourceId = "local"
            }
        }
        .onChange(of: activeSourceId) { _, newId in
            if newId != "local" {
                selectedVideoIds.removeAll()
                focusedIndex = nil
            }
        }
        .task {
            await discoverService.loadIfNeeded()
        }
    }

    private func toggleSelectAll() {
        if allVisibleSelected {
            selectedVideoIds.removeAll()
        } else {
            selectedVideoIds = Set(filteredEntries.map(\.videoId))
        }
    }

    private func openSelectedFolder() {
        guard selectedVideoIds.count == 1,
              let id = selectedVideoIds.first,
              let entry = filteredEntries.first(where: { $0.videoId == id }) else {
            return
        }
        revealEntryInFinder(entry)
    }

    private func revealEntryInFinder(_ entry: LibraryEntry) {
        if let url = libraryStore.resolvedMediaURL(
            for: entry,
            downloadFolder: settings.downloadFolder.isEmpty ? nil : settings.downloadFolder
        ) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(settings.effectiveDownloadFolder(paths: libraryStore.paths))
        }
    }

    private func handleLibraryKeyPress(_ press: KeyPress) -> KeyPress.Result {
        guard activeDevice == nil, !filteredEntries.isEmpty else { return .ignored }
        let count = filteredEntries.count

        if press.modifiers == .command, press.characters.lowercased() == "a", selectionMode {
            toggleSelectAll()
            return .handled
        }

        guard press.modifiers.isEmpty else { return .ignored }

        func move(_ step: Int) {
            let cur = min(focusedIndex ?? -1, count - 1)
            if cur < 0 {
                focusedIndex = step > 0 ? 0 : count - 1
            } else {
                focusedIndex = (cur + step + count) % count
            }
        }

        switch press.key {
        case .rightArrow, .downArrow:
            move(1)
            return .handled
        case .leftArrow, .upArrow:
            move(-1)
            return .handled
        case .return:
            if let idx = focusedIndex, idx < count {
                let entry = filteredEntries[idx]
                if selectionMode {
                    toggleSelection(entry.videoId)
                } else {
                    onOpenEntry(entry)
                }
                return .handled
            }
        case .delete, .deleteForward:
            if selectionMode && !selectedVideoIds.isEmpty {
                showBatchDeleteConfirm = true
                return .handled
            } else if let idx = focusedIndex, idx < count {
                selectedVideoIds = [filteredEntries[idx].videoId]
                showBatchDeleteConfirm = true
                return .handled
            }
        default:
            break
        }

        switch press.characters.lowercased() {
        case "a" where selectionMode:
            toggleSelectAll()
            return .handled
        case "o":
            if selectionMode {
                openSelectedFolder()
                return .handled
            }
            if let idx = focusedIndex, idx < count {
                revealEntryInFinder(filteredEntries[idx])
                return .handled
            }
        case " " where selectionMode:
            if focusedIndex == nil { focusedIndex = 0 }
            if let idx = focusedIndex, idx < count {
                toggleSelection(filteredEntries[idx].videoId)
                return .handled
            }
        default:
            break
        }
        return .ignored
    }

    private func activeDownloadsSection(theme: EarTheme) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("downloads.section_title"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.muted)

            ForEach(filteredDownloads) { task in
                DownloadTaskRow(
                    task: task,
                    onPause: { downloadManager.pause(videoId: task.videoId) },
                    onResume: { downloadManager.resume(videoId: task.videoId) },
                    onCancel: { downloadManager.cancel(videoId: task.videoId) },
                    onRetry: { downloadManager.retry(videoId: task.videoId) },
                    onDismiss: { downloadManager.dismiss(videoId: task.videoId) }
                )
            }
        }
    }

    @ViewBuilder
    private func emptyStateView(theme: EarTheme) -> some View {
        VStack(spacing: 10) {
            if isSearching {
                EarIcon(.search, size: 22)
                    .foregroundStyle(theme.muted)
                Text(L("library.search_empty", trimmedSearch))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.foreground)
                if let onClearSearch {
                    Button(action: onClearSearch) {
                        Text(L("library.clear_search"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.foreground)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
            } else {
                EarIcon(.download, size: 24)
                    .foregroundStyle(theme.muted)
                Text(L("library.empty_title"))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(theme.foreground)
                Text(L("library.empty_subtitle"))
                    .font(.system(size: 12))
                    .foregroundStyle(theme.muted)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 280)
    }

    @ViewBuilder
    private func entryContextMenu(for entry: LibraryEntry) -> some View {
        Button {
            onOpenEntry(entry)
        } label: {
            Label(L("action.play"), systemImage: "play.circle")
        }

        Button {
            revealEntryInFinder(entry)
        } label: {
            Label(L("action.open_folder"), systemImage: "folder")
        }

        Button {
            Task {
                await backfillService.refetchMany([
                    BackfillVideoTarget(videoId: entry.videoId, url: entry.url, title: entry.title),
                ])
            }
        } label: {
            Label(L("action.refetch_subtitles"), systemImage: "captions.bubble")
        }

        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(entry.url, forType: .string)
            ToastCenter.shared.show(L("toast.link_copied"))
        } label: {
            Label(L("action.copy_url"), systemImage: "link")
        }

        Divider()

        Button {
            if selectionMode {
                toggleSelection(entry.videoId)
            } else {
                selectionMode = true
                selectedVideoIds = [entry.videoId]
            }
        } label: {
            Label(
                selectedVideoIds.contains(entry.videoId) ? L("action.clear_selection") : L("library.select_item"),
                systemImage: "checkmark.circle"
            )
        }

        Divider()

        Button(role: .destructive) {
            selectedVideoIds.remove(entry.videoId)
            libraryStore.delete(
                videoId: entry.videoId,
                deleteMediaFile: false,
                downloadFolder: settings.downloadFolder.isEmpty ? nil : settings.downloadFolder
            )
        } label: {
            Label(L("action.delete_from_library"), systemImage: "trash")
        }

        Button(role: .destructive) {
            selectedVideoIds.remove(entry.videoId)
            libraryStore.delete(
                videoId: entry.videoId,
                deleteMediaFile: true,
                downloadFolder: settings.downloadFolder.isEmpty ? nil : settings.downloadFolder
            )
        } label: {
            Label(L("action.delete_with_media"), systemImage: "trash.fill")
        }
    }

    private func toggleSelection(_ videoId: String) {
        if selectedVideoIds.contains(videoId) {
            selectedVideoIds.remove(videoId)
        } else {
            selectedVideoIds.insert(videoId)
            selectionMode = true
        }
    }

    private func deleteSelected(deleteMediaFile: Bool) {
        let ids = selectedVideoIds
        selectedVideoIds.removeAll()
        selectionMode = false
        libraryStore.delete(
            videoIds: ids,
            deleteMediaFile: deleteMediaFile,
            downloadFolder: settings.downloadFolder.isEmpty ? nil : settings.downloadFolder
        )
    }
}
