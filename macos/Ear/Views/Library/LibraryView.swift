// Header, Mirror device panel, and floating batch bar live in `LibraryChromeViews.swift`.
import AppKit
import SwiftUI

struct LibraryView: View {
    @Environment(\.colorScheme) private var colorScheme

    let libraryStore: LibraryStore
    let downloadManager: DownloadManager
    let discoverService: DiscoverService
    let mirrorService: MirrorService
    let settings: AppSettings
    let searchText: String

    @Binding var selectionMode: Bool
    @Binding var selectedVideoIds: Set<String>

    let onOpenEntry: (LibraryEntry) -> Void
    let onSelectDiscoverItem: (DiscoverItem) -> Void
    let onBrowseDiscover: () -> Void
    let onFocusOmnibar: () -> Void

    @State private var activeSourceId: String = "local"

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
        let totalCount = activeDevice?.syncedCount ?? (libraryStore.entries.count + downloadManager.activeCount)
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
                            LibraryMirrorDevicePanel(device: device)
                        } else {
                            if !filteredDownloads.isEmpty {
                                activeDownloadsSection(theme: theme)
                            }

                            if filteredEntries.isEmpty && filteredDownloads.isEmpty {
                                emptyStateView(theme: theme)
                            } else if !filteredEntries.isEmpty {
                                LazyVGrid(columns: gridColumns, spacing: 16) {
                                    ForEach(filteredEntries) { entry in
                                        LibraryGridCard(
                                            entry: entry,
                                            posterURL: libraryStore.resolvedPosterURL(for: entry),
                                            selectionMode: selectionMode,
                                            isSelected: selectedVideoIds.contains(entry.videoId)
                                        )
                                        .onTapGesture {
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
                    onDeleteLibraryOnly: { deleteSelected(deleteMediaFile: false) },
                    onDeleteWithMedia: { deleteSelected(deleteMediaFile: true) }
                )
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.18), value: selectionMode)
        .onChange(of: pairedDevices) { _, devices in
            if activeSourceId != "local" && !devices.contains(where: { $0.id == activeSourceId }) {
                activeSourceId = "local"
            }
        }
        .onChange(of: activeSourceId) { _, newId in
            if newId != "local" {
                selectedVideoIds.removeAll()
            }
        }
        .task {
            await discoverService.loadIfNeeded()
        }
    }

    private func activeDownloadsSection(theme: EarTheme) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "downloads.section_title"))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(theme.muted)

            ForEach(filteredDownloads) { task in
                DownloadTaskRow(
                    task: task,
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
                Label(String(localized: "library.empty_title"), systemImage: "ear.badge.waveform")
            } description: {
                Text(String(localized: "library.empty_subtitle"))
            } actions: {
                Button(String(localized: "action.add_url"), action: onFocusOmnibar)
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
            Label(String(localized: "action.open"), systemImage: "play.circle")
        }

        if let mediaURL = libraryStore.resolvedMediaURL(
            for: entry,
            downloadFolder: settings.downloadFolder.isEmpty ? nil : settings.downloadFolder
        ) {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([mediaURL])
            } label: {
                Label(String(localized: "action.reveal_in_finder"), systemImage: "folder")
            }
        }

        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(entry.url, forType: .string)
        } label: {
            Label(String(localized: "action.copy_url"), systemImage: "link")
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
            Label(String(localized: "action.delete_from_library"), systemImage: "trash")
        }

        Button(role: .destructive) {
            selectedVideoIds.remove(entry.videoId)
            libraryStore.delete(
                videoId: entry.videoId,
                deleteMediaFile: true,
                downloadFolder: settings.downloadFolder.isEmpty ? nil : settings.downloadFolder
            )
        } label: {
            Label(String(localized: "action.delete_with_media"), systemImage: "trash.fill")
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
