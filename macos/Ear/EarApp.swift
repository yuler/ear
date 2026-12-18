import AppKit
import SwiftUI

@main
struct EarApp: App {
    @State private var paths: DataPaths
    @State private var settings: AppSettings
    @State private var libraryStore: LibraryStore
    @State private var downloadManager: DownloadManager
    @State private var clipboardWatcher: ClipboardWatcher
    @State private var discoverService: DiscoverService
    @State private var mirrorService: MirrorService
    @State private var diagnosticsService: CLIDiagnosticsService
    @State private var updaterController: UpdaterController

    @State private var pendingImportURL = ""
    @State private var showSettingsModal = false
    @State private var settingsTab: SettingsTab = .general
    @State private var fallbackSettingsTab: SettingsTab = .general
    @State private var focusOmnibarTrigger = 0

    init() {
        let resolvedPaths = DataPaths.current()
        let appSettings = AppSettings()
        let store = LibraryStore(paths: resolvedPaths)
        let downloader = DownloadManager(paths: resolvedPaths, libraryStore: store, settings: appSettings)
        let watcher = ClipboardWatcher()
        let discover = DiscoverService()
        let mirror = MirrorService(paths: resolvedPaths)
        let diagnostics = CLIDiagnosticsService()
        let updater = UpdaterController()

        self._paths = State(initialValue: resolvedPaths)
        self._settings = State(initialValue: appSettings)
        self._libraryStore = State(initialValue: store)
        self._downloadManager = State(initialValue: downloader)
        self._clipboardWatcher = State(initialValue: watcher)
        self._discoverService = State(initialValue: discover)
        self._mirrorService = State(initialValue: mirror)
        self._diagnosticsService = State(initialValue: diagnostics)
        self._updaterController = State(initialValue: updater)
    }

    var body: some Scene {
        WindowGroup {
            MainWindowView(
                paths: paths,
                libraryStore: libraryStore,
                downloadManager: downloadManager,
                clipboardWatcher: clipboardWatcher,
                discoverService: discoverService,
                mirrorService: mirrorService,
                diagnosticsService: diagnosticsService,
                updaterController: updaterController,
                settings: settings,
                pendingImportURL: $pendingImportURL,
                showSettingsModal: $showSettingsModal,
                settingsTab: $settingsTab,
                focusOmnibarTrigger: $focusOmnibarTrigger
            )
            .preferredColorScheme(settings.appearance.colorScheme)
            .frame(minWidth: 860, minHeight: 560)
            .onAppear {
                if settings.mirrorEnabled && !mirrorService.isRunning && !mirrorService.isStarting {
                    mirrorService.start()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                mirrorService.stop()
            }
            .onOpenURL { url in
                handleIncomingURL(url)
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(String(localized: "action.check_for_updates")) {
                    updaterController.checkForUpdates()
                }
                .disabled(!updaterController.canCheckForUpdates)
            }

            CommandGroup(replacing: .appSettings) {
                Button(String(localized: "settings.title")) {
                    settingsTab = .general
                    showSettingsModal.toggle()
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandGroup(replacing: .newItem) {
                Button(String(localized: "shortcuts.focus_omnibar")) {
                    focusOmnibarTrigger += 1
                }
                .keyboardShortcut("l", modifiers: .command)

                Button(String(localized: "action.add_url")) {
                    focusOmnibarTrigger += 1
                }
                .keyboardShortcut("n", modifiers: .command)

                Button(String(localized: "action.refresh")) {
                    libraryStore.reload()
                }
                .keyboardShortcut("r", modifiers: .command)
            }
        }

        Settings {
            SettingsView(
                settings: settings,
                paths: paths,
                mirrorService: mirrorService,
                diagnosticsService: diagnosticsService,
                updaterController: updaterController,
                selectedTab: $fallbackSettingsTab
            )
            .preferredColorScheme(settings.appearance.colorScheme)
        }
    }

    private func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "ear" else { return }
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let target = components.queryItems?.first(where: { $0.name == "url" || $0.name == "v" })?.value,
           !target.isEmpty {
            pendingImportURL = target
        }
    }
}
