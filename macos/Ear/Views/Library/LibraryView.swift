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
        return libraryStore.entries.filter { entry in
            entry.title.localizedCaseInsensitiveContains(trimmedSearch)
                || entry.videoId.localizedCaseInsensitiveContains(trimmedSearch)
                || (entry.subtitleLabel?.localizedCaseInsensitiveContains(trimmedSearch) ?? false)
        }
    }

    private var filteredDownloads: [DownloadTaskItem] {
        guard isSearching else { return downloadManager.sortedTasks }
        return downloadManager.sortedTasks.filter { task in
            task.title.localizedCaseInsensitiveContains(trimmedSearch)
                || task.videoId.localizedCaseInsensitiveContains(trimmedSearch)
        }
    }

    private var allVisibleSelected: Bool {
        !filteredEntries.isEmpty && filteredEntries.allSatisfy { selectedVideoIds.contains($0.videoId) }
    }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 14),
    ]

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        let totalCount = activeDevice?.inventory?.count ?? activeDevice?.syncedCount ?? (libraryStore.entries.count + downloadManager.activeCount)
        let folderURL = settings.effectiveDownloadFolder(paths: libraryStore.paths)

        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        LibraryHeaderView(
                            totalCount: totalCount,
                            pairedDevices: pairedDevices,
                            activeSourceId: $activeSourceId,
                            selectionMode: $selectionMode,
                            allVisibleSelected: allVisibleSelected,
                            folderURL: folderURL,
                            onToggleSelectionMode: {
                                selectionMode.toggle()
                                if !selectionMode { selectedVideoIds.removeAll() }
                            },
                            onToggleSelectAll: {
                                if allVisibleSelected {
                                    selectedVideoIds.removeAll()
                                } else {
                                    selectedVideoIds = Set(filteredEntries.map(\.videoId))
                                }
                            },
                            onFinishSelection: {
                                selectionMode = false
                                selectedVideoIds.removeAll()
                            }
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
                                            heroNamespace: heroNamespace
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
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, selectionMode ? 80 : 20)
                }

                // Fixed bottom Discover strip (hidden while searching or in batch-selection mode)
                if !isSearching && !selectionMode && activeDevice == nil && (!discoverService.items.isEmpty || discoverService.isLoading) {
                    LibraryDiscoverStrip(
                        items: discoverService.items,
                        isLoading: discoverService.isLoading,
                        libraryStore: libraryStore,
                        downloadManager: downloadManager,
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
                    onOpenFolder: {
                        NSWorkspace.shared.open(folderURL)
                    },
                    onRefetchSubtitles: {
                        let targets = filteredEntries
                            .filter { selectedVideoIds.contains($0.videoId) }
                            .map { BackfillVideoTarget(videoId: $0.videoId, url: $0.url, title: $0.title) }
                        Task { await backfillService.refetchMany(targets) }
                    },
                    onDelete: {
                        showBatchDeleteConfirm = true
                    }
                )
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Floating shared-element merge flight overlay (`DownloadMergeOverlay`)
            DownloadMergeOverlayView(coordinator: mergeCoordinator)
        }
        .coordinateSpace(name: "ear.library.stage")
        .onPreferenceChange(MergeAnchorPreferenceKey.self) { anchors in
            mergeCoordinator.updateAnchors(anchors)
        }
        .animation(.easeInOut(duration: 0.18), value: selectionMode)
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

    private func handleLibraryKeyPress(_ press: KeyPress) -> KeyPress.Result {
        guard activeDevice == nil, !filteredEntries.isEmpty else { return .ignored }
        let count = filteredEntries.count

        if press.modifiers == .command, press.characters.lowercased() == "a" {
            selectionMode = true
            selectedVideoIds = Set(filteredEntries.map(\.videoId))
            return .handled
        }

        guard press.modifiers.isEmpty else { return .ignored }

        switch press.key {
        case .rightArrow:
            focusedIndex = min(count - 1, (focusedIndex ?? -1) + 1)
            return .handled
        case .leftArrow:
            focusedIndex = max(0, (focusedIndex ?? 1) - 1)
            return .handled
        case .downArrow:
            focusedIndex = min(count - 1, (focusedIndex ?? -1) + 3)
            return .handled
        case .upArrow:
            focusedIndex = max(0, (focusedIndex ?? 3) - 3)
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
            if allVisibleSelected {
                selectedVideoIds.removeAll()
            } else {
                selectedVideoIds = Set(filteredEntries.map(\.videoId))
            }
            return .handled
        case "o":
            if let idx = focusedIndex, idx < count {
                let entry = filteredEntries[idx]
                if let url = libraryStore.resolvedMediaURL(
                    for: entry,
                    downloadFolder: settings.downloadFolder.isEmpty ? nil : settings.downloadFolder
                ) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                    return .handled
                }
            }
        case " " where selectionMode:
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
                .font(.system(size: 12.5, weight: .semibold))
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
        if isSearching {
            ContentUnavailableView.search(text: trimmedSearch)
                .frame(maxWidth: .infinity, minHeight: 260)
        } else {
            ContentUnavailableView {
                Label(L("library.empty_title"), systemImage: "ear.badge.waveform")
            } description: {
                Text(L("library.empty_subtitle"))
            } actions: {
                Button(L("action.add_url"), action: onFocusOmnibar)
                    .buttonStyle(.borderedProminent)
                    .tint(theme.brand)
            }
            .frame(maxWidth: .infinity, minHeight: 280)
        }
    }

    @ViewBuilder
    private func entryContextMenu(for entry: LibraryEntry) -> some View {
        Button {
            onOpenEntry(entry)
        } label: {
            Label(L("action.open"), systemImage: "play.circle")
        }

        if let mediaURL = libraryStore.resolvedMediaURL(
            for: entry,
            downloadFolder: settings.downloadFolder.isEmpty ? nil : settings.downloadFolder
        ) {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([mediaURL])
            } label: {
                Label(L("action.reveal_in_finder"), systemImage: "folder")
            }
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
        } label: {
            Label(L("action.copy_url"), systemImage: "link")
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
