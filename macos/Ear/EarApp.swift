import AppKit
import SwiftUI

/// Keeps the main window alive in the background when the user clicks the red close button (`⌘W`),
/// matching `desktop/appWindow.ts` (`closeOnPress: false`) so active downloads & LAN Mirror keep running.
final class EarAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var isQuitting = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        isQuitting = true
        return .terminateNow
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        attachCloseInterceptor()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        attachCloseInterceptor()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            for window in sender.windows where window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
                break
            }
            sender.activate(ignoringOtherApps: true)
        }
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isQuitting { return true }
        sender.orderOut(nil)
        return false
    }

    private func attachCloseInterceptor() {
        for window in NSApplication.shared.windows where window.canBecomeMain {
            if window.delegate !== self {
                window.delegate = self
            }
        }
    }
}

@main
struct EarApp: App {
    @NSApplicationDelegateAdaptor(EarAppDelegate.self) private var appDelegate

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
    @State private var requestedPage: AppPage = .library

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
                focusOmnibarTrigger: $focusOmnibarTrigger,
                currentPage: $requestedPage
            )
            .preferredColorScheme(settings.appearance.colorScheme)
            .environment(\.locale, AppLocalization.shared.locale)
            .frame(minWidth: 800, minHeight: 560)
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
        .defaultSize(width: 1200, height: 800)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(L("action.check_for_updates")) {
                    updaterController.checkForUpdates()
                }
                .disabled(!updaterController.canCheckForUpdates)
            }

            CommandGroup(replacing: .appSettings) {
                Button(L("settings.title")) {
                    settingsTab = .general
                    showSettingsModal.toggle()
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandGroup(replacing: .newItem) {
                Button(L("nav.library")) {
                    requestedPage = .library
                }
                .keyboardShortcut("1", modifiers: .command)

                Button(L("nav.discover")) {
                    requestedPage = .discover
                }
                .keyboardShortcut("2", modifiers: .command)

                Divider()

                Button(L("shortcuts.focus_omnibar")) {
                    focusOmnibarTrigger += 1
                }
                .keyboardShortcut("l", modifiers: .command)

                Button(L("shortcuts.focus_omnibar")) {
                    focusOmnibarTrigger += 1
                }
                .keyboardShortcut("k", modifiers: .command)

                Button(L("action.add_url")) {
                    focusOmnibarTrigger += 1
                }
                .keyboardShortcut("n", modifiers: .command)

                Button(L("action.refresh")) {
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
            .environment(\.locale, AppLocalization.shared.locale)
        }
    }

    private func handleIncomingURL(_ url: URL) {
        // Production registers `ear://`; the Canary dev app registers `ear-dev://`.
        guard let scheme = url.scheme?.lowercased(), scheme == "ear" || scheme == "ear-dev" else { return }
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let target = components.queryItems?.first(where: { $0.name == "url" || $0.name == "v" })?.value,
           !target.isEmpty {
            pendingImportURL = target
        }
    }
}
