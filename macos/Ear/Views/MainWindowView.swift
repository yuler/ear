import AppKit
import SwiftUI

public enum SidebarDestination: Hashable {
    case library
    case discover
    case downloads
}

struct MainWindowView: View {
    let libraryStore: LibraryStore
    let downloadManager: DownloadManager
    let clipboardWatcher: ClipboardWatcher
    let discoverService: DiscoverService
    let settings: AppSettings

    @Binding var showImportSheet: Bool
    @Binding var pendingImportURL: String

    @State private var sidebarSelection: SidebarDestination = .library
    @State private var searchText: String = ""
    @State private var displayMode: LibraryDisplayMode = .grid
    @State private var selectedVideoIds: Set<String> = []
    @State private var openedEntry: LibraryEntry?

    var body: some View {
        NavigationSplitView {
            List(selection: $sidebarSelection) {
                Label(String(localized: "sidebar.library"), systemImage: "books.vertical")
                    .badge(libraryStore.entries.count)
                    .tag(SidebarDestination.library)

                Label(String(localized: "sidebar.discover"), systemImage: "sparkles")
                    .tag(SidebarDestination.discover)

                Label(String(localized: "sidebar.downloads"), systemImage: "arrow.down.circle")
                    .badge(downloadManager.sortedTasks.count)
                    .tag(SidebarDestination.downloads)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 260)
        } detail: {
            detailContent
        }
        .onChange(of: sidebarSelection) { _, _ in
            openedEntry = nil
        }
        .searchable(text: $searchText, prompt: String(localized: "search.placeholder"))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Picker(String(localized: "toolbar.view_mode"), selection: $displayMode) {
                    Image(systemName: "square.grid.2x2")
                        .tag(LibraryDisplayMode.grid)
                        .help(String(localized: "toolbar.grid_view"))
                    Image(systemName: "list.bullet")
                        .tag(LibraryDisplayMode.list)
                        .help(String(localized: "toolbar.list_view"))
                }
                .pickerStyle(.segmented)

                Button {
                    libraryStore.reload()
                } label: {
                    Label(String(localized: "action.refresh"), systemImage: "arrow.clockwise")
                }
                .help(String(localized: "action.refresh"))

                Button {
                    pendingImportURL = ""
                    showImportSheet = true
                } label: {
                    Label(String(localized: "action.add_url"), systemImage: "plus")
                }
                .help(String(localized: "action.add_url"))
            }
        }
        .sheet(isPresented: $showImportSheet) {
            ImportURLSheet(
                initialURL: pendingImportURL,
                downloadManager: downloadManager,
                settings: settings,
                onDownloadStarted: { videoId in
                    clipboardWatcher.markImported(videoId: videoId)
                }
            )
        }
        .onAppear {
            libraryStore.reload()
            checkClipboardNow()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            libraryStore.reload()
            checkClipboardNow()
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        if let entry = openedEntry {
            VideoDetailView(
                entry: entry,
                posterURL: libraryStore.resolvedPosterURL(for: entry),
                mediaURL: libraryStore.resolvedMediaURL(
                    for: entry,
                    downloadFolder: settings.downloadFolder.isEmpty ? nil : settings.downloadFolder
                ),
                paths: libraryStore.paths,
                settings: settings,
                onBack: { openedEntry = nil }
            )
            .navigationTitle(entry.title)
        } else {
            switch sidebarSelection {
            case .library:
                LibraryView(
                    libraryStore: libraryStore,
                    downloadManager: downloadManager,
                    clipboardWatcher: clipboardWatcher,
                    settings: settings,
                    searchText: searchText,
                    displayMode: displayMode,
                    selectedVideoIds: $selectedVideoIds,
                    onOpenEntry: { openedEntry = $0 },
                    onImportClipboard: { detected in
                        pendingImportURL = detected.rawUrl
                        showImportSheet = true
                    },
                    onAddURL: {
                        pendingImportURL = ""
                        showImportSheet = true
                    }
                )
                .navigationTitle(String(localized: "sidebar.library"))

            case .discover:
                DiscoverView(
                    discoverService: discoverService,
                    libraryStore: libraryStore,
                    downloadManager: downloadManager,
                    searchText: searchText,
                    onOpenEntry: { openedEntry = $0 }
                )
                .navigationTitle(String(localized: "sidebar.discover"))

            case .downloads:
                downloadsOnlyView
                    .navigationTitle(String(localized: "sidebar.downloads"))
            }
        }
    }

    @ViewBuilder
    private var downloadsOnlyView: some View {
        if downloadManager.sortedTasks.isEmpty {
            ContentUnavailableView {
                Label(String(localized: "downloads.empty_title"), systemImage: "arrow.down.circle")
            } description: {
                Text(String(localized: "downloads.empty_subtitle"))
            } actions: {
                Button(String(localized: "action.add_url")) {
                    pendingImportURL = ""
                    showImportSheet = true
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(downloadManager.sortedTasks) { task in
                        DownloadTaskRow(
                            task: task,
                            onCancel: { downloadManager.cancel(videoId: task.videoId) },
                            onRetry: { downloadManager.retry(videoId: task.videoId) },
                            onDismiss: { downloadManager.dismiss(videoId: task.videoId) }
                        )
                    }
                }
                .padding(20)
            }
        }
    }

    private func checkClipboardNow() {
        let existingIds = Set(libraryStore.entries.map(\.videoId))
            .union(downloadManager.tasks.keys)
        clipboardWatcher.checkClipboard(
            enabled: settings.clipboardAutoDetect,
            existingVideoIds: existingIds
        )
    }
}
