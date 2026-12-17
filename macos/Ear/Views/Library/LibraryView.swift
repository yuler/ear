import AppKit
import SwiftUI

public enum LibraryDisplayMode: String, CaseIterable {
    case grid
    case list
}

struct LibraryView: View {
    @Environment(\.colorScheme) private var colorScheme
    let libraryStore: LibraryStore
    let downloadManager: DownloadManager
    let clipboardWatcher: ClipboardWatcher
    let settings: AppSettings
    let searchText: String
    let displayMode: LibraryDisplayMode
    @Binding var selectedVideoIds: Set<String>
    let onOpenEntry: (LibraryEntry) -> Void
    let onImportClipboard: (DetectedClipboardVideo) -> Void
    let onAddURL: () -> Void

    private var filteredEntries: [LibraryEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return libraryStore.entries }
        return libraryStore.entries.filter { entry in
            entry.title.localizedCaseInsensitiveContains(query)
                || entry.videoId.localizedCaseInsensitiveContains(query)
                || (entry.subtitleLabel?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 230, maximum: 320), spacing: 16),
    ]

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let detected = clipboardWatcher.detectedVideo {
                    clipboardBanner(detected, theme: theme)
                }

                if !downloadManager.sortedTasks.isEmpty {
                    downloadsSection
                }

                if !selectedVideoIds.isEmpty {
                    batchSelectionBar(theme: theme)
                }

                if filteredEntries.isEmpty {
                    emptyStateView
                } else if displayMode == .grid {
                    LazyVGrid(columns: gridColumns, spacing: 16) {
                        ForEach(filteredEntries) { entry in
                            LibraryGridCard(
                                entry: entry,
                                posterURL: libraryStore.resolvedPosterURL(for: entry),
                                isSelected: selectedVideoIds.contains(entry.videoId)
                            )
                            .onTapGesture(count: 2) {
                                onOpenEntry(entry)
                            }
                            .onTapGesture {
                                handleSelectionTap(entry.videoId)
                            }
                            .contextMenu {
                                entryContextMenu(for: entry)
                            }
                        }
                    }
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredEntries) { entry in
                            LibraryListRow(
                                entry: entry,
                                posterURL: libraryStore.resolvedPosterURL(for: entry),
                                isSelected: selectedVideoIds.contains(entry.videoId)
                            )
                            .onTapGesture(count: 2) {
                                onOpenEntry(entry)
                            }
                            .onTapGesture {
                                handleSelectionTap(entry.videoId)
                            }
                            .contextMenu {
                                entryContextMenu(for: entry)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(theme.groupedGround)
    }

    @ViewBuilder
    private func clipboardBanner(_ detected: DetectedClipboardVideo, theme: EarTheme) -> some View {
        HStack(spacing: 12) {
            PosterThumbnailView(url: URL(string: detected.thumbnailUrl), cornerRadius: 6)
                .frame(width: 72, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "clipboard.detected_title"))
                    .font(.callout.weight(.semibold))
                Text(detected.rawUrl)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            Button(String(localized: "action.import")) {
                onImportClipboard(detected)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Button {
                clipboardWatcher.dismissCurrent()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help(String(localized: "action.dismiss"))
        }
        .padding(12)
        .background(theme.brandSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(theme.brand.opacity(0.35), lineWidth: 1)
        )
    }

    private var downloadsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "downloads.section_title"))
                .font(.headline)

            ForEach(downloadManager.sortedTasks) { task in
                DownloadTaskRow(
                    task: task,
                    onCancel: { downloadManager.cancel(videoId: task.videoId) },
                    onRetry: { downloadManager.retry(videoId: task.videoId) },
                    onDismiss: { downloadManager.dismiss(videoId: task.videoId) }
                )
            }
        }
    }

    private func batchSelectionBar(theme: EarTheme) -> some View {
        HStack(spacing: 12) {
            Text("\(selectedVideoIds.count) \(String(localized: "library.selected_suffix"))")
                .font(.callout.weight(.medium))

            Spacer()

            Button(String(localized: "action.clear_selection")) {
                selectedVideoIds.removeAll()
            }
            .buttonStyle(.borderless)

            Button(String(localized: "action.delete_selected"), role: .destructive) {
                let ids = selectedVideoIds
                selectedVideoIds.removeAll()
                libraryStore.delete(
                    videoIds: ids,
                    deleteMediaFile: false,
                    downloadFolder: settings.downloadFolder.isEmpty ? nil : settings.downloadFolder
                )
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private var emptyStateView: some View {
        if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ContentUnavailableView.search(text: searchText)
                .frame(maxWidth: .infinity, minHeight: 280)
        } else {
            ContentUnavailableView {
                Label(String(localized: "library.empty_title"), systemImage: "ear.badge.waveform")
            } description: {
                Text(String(localized: "library.empty_subtitle"))
            } actions: {
                Button(String(localized: "action.add_url"), action: onAddURL)
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, minHeight: 320)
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

    private func handleSelectionTap(_ videoId: String) {
        let isMultiSelect = NSEvent.modifierFlags.contains(.command)
        if isMultiSelect {
            if selectedVideoIds.contains(videoId) {
                selectedVideoIds.remove(videoId)
            } else {
                selectedVideoIds.insert(videoId)
            }
        } else {
            selectedVideoIds = [videoId]
        }
    }
}
