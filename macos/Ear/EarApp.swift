import SwiftUI

@main
struct EarApp: App {
    @State private var settings: AppSettings
    @State private var libraryStore: LibraryStore
    @State private var downloadManager: DownloadManager
    @State private var clipboardWatcher: ClipboardWatcher
    @State private var showImportSheet = false
    @State private var pendingImportURL = ""

    init() {
        let paths = DataPaths.current()
        let appSettings = AppSettings()
        let store = LibraryStore(paths: paths)
        let downloader = DownloadManager(paths: paths, libraryStore: store, settings: appSettings)
        let watcher = ClipboardWatcher()

        self._settings = State(initialValue: appSettings)
        self._libraryStore = State(initialValue: store)
        self._downloadManager = State(initialValue: downloader)
        self._clipboardWatcher = State(initialValue: watcher)
    }

    var body: some Scene {
        WindowGroup {
            MainWindowView(
                libraryStore: libraryStore,
                downloadManager: downloadManager,
                clipboardWatcher: clipboardWatcher,
                settings: settings,
                showImportSheet: $showImportSheet,
                pendingImportURL: $pendingImportURL
            )
            .preferredColorScheme(settings.appearance.colorScheme)
            .frame(minWidth: 820, minHeight: 540)
            .onOpenURL { url in
                handleIncomingURL(url)
            }
        }
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(String(localized: "action.add_url")) {
                    pendingImportURL = ""
                    showImportSheet = true
                }
                .keyboardShortcut("n", modifiers: .command)

                Button(String(localized: "action.refresh")) {
                    libraryStore.reload()
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }
    }

    private func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "ear" else { return }
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let target = components.queryItems?.first(where: { $0.name == "url" || $0.name == "v" })?.value,
           !target.isEmpty {
            pendingImportURL = target
            showImportSheet = true
        }
    }
}
