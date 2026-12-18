import AppKit
import SwiftUI

public enum AppPage: Hashable, Sendable {
    case library
    case discover
}

/// Main window shell aligned with `09-desktop`:
/// - Unified 48pt TopBar (hidden when viewing immersive Player)
/// - Anchored `ClipboardCardPopover` directly under Omnibar
/// - Library (with bottom Discover strip) & Discover pages
/// - In-window centered `680×500` split Settings modal (`⌘,` / `?` / `Esc`)
struct MainWindowView: View {
    @Environment(\.colorScheme) private var colorScheme

    let paths: DataPaths
    let libraryStore: LibraryStore
    let downloadManager: DownloadManager
    let clipboardWatcher: ClipboardWatcher
    let discoverService: DiscoverService
    let mirrorService: MirrorService
    let diagnosticsService: CLIDiagnosticsService
    let updaterController: UpdaterController
    let settings: AppSettings

    @Binding var pendingImportURL: String
    @Binding var showSettingsModal: Bool
    @Binding var settingsTab: SettingsTab
    @Binding var focusOmnibarTrigger: Int

    @State private var currentPage: AppPage = .library
    @State private var omnibarText: String = ""
    @FocusState private var isOmnibarFocused: Bool

    @State private var selectionMode: Bool = false
    @State private var selectedVideoIds: Set<String> = []
    @State private var openedEntry: LibraryEntry?

    // Anchored ClipboardCardPopover state
    @State private var previewVideoId: String?
    @State private var previewRawURL: String = ""
    @State private var parsedPayload: ParsedVideoPayload?
    @State private var isParsing: Bool = false
    @State private var parseStatus: String = ""
    @State private var parseError: String?
    @State private var selectedQuality: String = "720p"
    @State private var selectedCaptionTrack: String = ""
    @State private var selectedSecondaryLang: String = "zh-Hans"
    @State private var parseTask: Task<Void, Never>?

    /// Only URL-looking text counts as a link, so plain 11-letter search words are not treated as video IDs.
    private var isOmnibarLink: Bool {
        YouTubeURLParser.isLinkText(omnibarText)
    }

    /// Search query passed to Library / Discover (empty when Omnibar holds a YouTube URL or a preview is open).
    private var activeSearchQuery: String {
        (isOmnibarLink || previewVideoId != nil) ? "" : omnibarText
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        ZStack {
            if let entry = openedEntry {
                VideoDetailView(
                    entry: entry,
                    posterURL: libraryStore.resolvedPosterURL(for: entry),
                    mediaURL: libraryStore.resolvedMediaURL(
                        for: entry,
                        downloadFolder: settings.downloadFolder.isEmpty ? nil : settings.downloadFolder
                    ),
                    paths: paths,
                    settings: settings,
                    onBack: { openedEntry = nil }
                )
            } else {
                VStack(spacing: 0) {
                    TopBarView(
                        omnibarText: $omnibarText,
                        isOmnibarFocused: $isOmnibarFocused,
                        isLinkText: isOmnibarLink || previewVideoId != nil,
                        isParsing: isParsing,
                        showClipboardPasteButton: !settings.clipboardAutoDetect,
                        isSettingsOpen: showSettingsModal,
                        hasUpdateDot: updaterController.canCheckForUpdates && updaterController.isAvailable,
                        placeholder: currentPage == .discover
                            ? String(localized: "topbar.placeholder.discover")
                            : String(localized: "topbar.placeholder.library"),
                        onLogoPress: {
                            currentPage = .library
                            dismissPreview(clearOmnibar: false)
                        },
                        onSubmit: handleOmnibarSubmit,
                        onClear: {
                            omnibarText = ""
                            dismissPreview(clearOmnibar: false)
                        },
                        onPasteClipboard: pasteFromClipboard,
                        onOpenSettings: {
                            settingsTab = .general
                            showSettingsModal.toggle()
                        }
                    )

                    ZStack(alignment: .top) {
                        Group {
                            switch currentPage {
                            case .library:
                                LibraryView(
                                    libraryStore: libraryStore,
                                    downloadManager: downloadManager,
                                    discoverService: discoverService,
                                    mirrorService: mirrorService,
                                    settings: settings,
                                    searchText: activeSearchQuery,
                                    selectionMode: $selectionMode,
                                    selectedVideoIds: $selectedVideoIds,
                                    onOpenEntry: { openedEntry = $0 },
                                    onSelectDiscoverItem: { item in
                                        openURLPreview(url: item.youtubeURL, videoId: item.videoId)
                                    },
                                    onBrowseDiscover: {
                                        currentPage = .discover
                                    },
                                    onFocusOmnibar: {
                                        isOmnibarFocused = true
                                    }
                                )

                            case .discover:
                                DiscoverView(
                                    discoverService: discoverService,
                                    libraryStore: libraryStore,
                                    downloadManager: downloadManager,
                                    searchText: activeSearchQuery,
                                    onBackToLibrary: {
                                        currentPage = .library
                                    },
                                    onSelectItem: { item in
                                        openURLPreview(url: item.youtubeURL, videoId: item.videoId)
                                    },
                                    onOpenEntry: { openedEntry = $0 }
                                )
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        // Anchored ClipboardCardPopover directly below Omnibar
                        if let videoId = previewVideoId {
                            Color.black.opacity(0.001)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    clipboardWatcher.dismissCurrent()
                                    dismissPreview(clearOmnibar: false)
                                }

                            ClipboardCardPopover(
                                rawURL: previewRawURL,
                                videoId: videoId,
                                parsed: parsedPayload,
                                isParsing: isParsing,
                                parseStatus: parseStatus,
                                parseError: parseError,
                                existingEntry: libraryStore.entry(for: videoId),
                                isDownloading: isVideoDownloading(videoId),
                                selectedQuality: $selectedQuality,
                                selectedCaptionTrack: $selectedCaptionTrack,
                                selectedSecondaryLang: $selectedSecondaryLang,
                                onRetryParse: {
                                    startParse(url: previewRawURL, videoId: videoId)
                                },
                                onDownload: { force in
                                    startPreviewDownload(videoId: videoId, force: force)
                                },
                                onOpenExisting: { entry in
                                    dismissPreview(clearOmnibar: true)
                                    openedEntry = entry
                                },
                                onDismiss: {
                                    clipboardWatcher.dismissCurrent()
                                    dismissPreview(clearOmnibar: false)
                                }
                            )
                            .padding(.top, 8)
                            .padding(.horizontal, 24)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .animation(.easeOut(duration: 0.16), value: previewVideoId != nil)
                }
                .background(theme.ground)
            }

            // In-window centered Settings split modal (680x500) over dimmed backdrop
            if showSettingsModal {
                ZStack {
                    Color.black.opacity(0.56)
                        .ignoresSafeArea()
                        .onTapGesture {
                            showSettingsModal = false
                        }

                    SettingsView(
                        settings: settings,
                        paths: paths,
                        mirrorService: mirrorService,
                        diagnosticsService: diagnosticsService,
                        updaterController: updaterController,
                        selectedTab: $settingsTab,
                        onClose: { showSettingsModal = false }
                    )

                    // Esc closes Settings even when the Player (which handles Esc itself) has focus.
                    Button("") { showSettingsModal = false }
                        .keyboardShortcut(.cancelAction)
                        .opacity(0)
                        .frame(width: 0, height: 0)
                        .accessibilityHidden(true)
                }
                .transition(.opacity)
                .zIndex(30)
            }
        }
        .animation(.easeInOut(duration: 0.16), value: showSettingsModal)
        .onKeyPress { press in
            handleWindowKeyPress(press)
        }
        .onChange(of: omnibarText) { _, newValue in
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                if previewVideoId != nil && clipboardWatcher.detectedVideo == nil {
                    dismissPreview(clearOmnibar: false)
                }
                return
            }
            if YouTubeURLParser.isLinkText(trimmed),
               let videoId = YouTubeURLParser.extractVideoId(from: trimmed, requireURL: true),
               videoId != previewVideoId {
                openURLPreview(url: trimmed, videoId: videoId, updateOmnibar: false)
            }
        }
        .onChange(of: pendingImportURL) { _, _ in
            consumePendingImportURL()
        }
        .onChange(of: focusOmnibarTrigger) { _, _ in
            if openedEntry == nil {
                isOmnibarFocused = true
            }
        }
        .onAppear {
            consumePendingImportURL()
            selectedQuality = settings.defaultQuality.rawValue
            selectedSecondaryLang = settings.defaultSecondarySubtitleLang
            libraryStore.reload()
            checkClipboardNow()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            libraryStore.reload()
            checkClipboardNow()
        }
    }

    // MARK: - Keyboard Shortcuts

    private func handleWindowKeyPress(_ press: KeyPress) -> KeyPress.Result {
        if press.key == .escape {
            if showSettingsModal {
                showSettingsModal = false
                return .handled
            }
            if previewVideoId != nil {
                clipboardWatcher.dismissCurrent()
                dismissPreview(clearOmnibar: false)
                return .handled
            }
            if selectionMode {
                selectionMode = false
                selectedVideoIds.removeAll()
                return .handled
            }
            return .ignored
        }

        // "?" is typed with Shift on most layouts, so accept it before the bare-modifier check.
        if press.characters == "?",
           !isOmnibarFocused,
           openedEntry == nil,
           !showSettingsModal,
           press.modifiers.subtracting(.shift).isEmpty {
            settingsTab = .shortcuts
            showSettingsModal = true
            return .handled
        }

        // Do not intercept bare character keys while typing in Omnibar or inside Player
        guard !isOmnibarFocused, openedEntry == nil, !showSettingsModal else {
            return .ignored
        }

        if press.modifiers.isEmpty {
            if press.characters.lowercased() == "x", currentPage == .library {
                selectionMode.toggle()
                if !selectionMode {
                    selectedVideoIds.removeAll()
                }
                return .handled
            }
        }

        return .ignored
    }

    // MARK: - Omnibar & URL Preview Flow

    private func handleOmnibarSubmit() {
        let trimmed = omnibarText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let videoId = YouTubeURLParser.extractVideoId(from: trimmed) else { return }
        if previewVideoId == videoId {
            startPreviewDownload(videoId: videoId, force: false)
        } else {
            openURLPreview(url: trimmed, videoId: videoId, updateOmnibar: false)
        }
    }

    private func pasteFromClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return }
        if let videoId = YouTubeURLParser.extractVideoId(from: text) {
            openURLPreview(url: text, videoId: videoId)
        } else {
            omnibarText = text
            isOmnibarFocused = true
        }
    }

    private func checkClipboardNow() {
        let existingIds = Set(libraryStore.entries.map(\.videoId))
            .union(downloadManager.tasks.keys)
        clipboardWatcher.checkClipboard(
            enabled: settings.clipboardAutoDetect,
            existingVideoIds: existingIds
        )
        if openedEntry == nil,
           !showSettingsModal,
           let detected = clipboardWatcher.detectedVideo,
           previewVideoId != detected.videoId {
            openURLPreview(url: detected.rawUrl, videoId: detected.videoId, updateOmnibar: true)
        }
    }

    /// Handles `ear://` deep links, including ones delivered before this view appeared.
    private func consumePendingImportURL() {
        let target = pendingImportURL
        guard !target.isEmpty else { return }
        pendingImportURL = ""
        if let videoId = YouTubeURLParser.extractVideoId(from: target) {
            openedEntry = nil
            openURLPreview(url: target, videoId: videoId)
        } else {
            openedEntry = nil
            omnibarText = target
            isOmnibarFocused = true
        }
    }

    private func openURLPreview(url: String, videoId: String, updateOmnibar: Bool = true) {
        if updateOmnibar {
            omnibarText = url
        }
        previewRawURL = url
        previewVideoId = videoId
        parsedPayload = nil
        parseError = nil
        selectedQuality = settings.defaultQuality.rawValue
        selectedCaptionTrack = ""
        selectedSecondaryLang = settings.defaultSecondarySubtitleLang
        startParse(url: url, videoId: videoId)
    }

    private func startParse(url: String, videoId: String) {
        parseTask?.cancel()
        isParsing = true
        parseError = nil
        parseStatus = String(localized: "import.inspecting")

        parseTask = Task {
            do {
                let result = try await downloadManager.parse(urlOrId: url) { message, _ in
                    Task { @MainActor in
                        if previewVideoId == videoId {
                            parseStatus = message
                        }
                    }
                }
                guard !Task.isCancelled, previewVideoId == videoId else { return }
                parsedPayload = result
                if !result.qualities.contains(where: { $0.id == selectedQuality }),
                   let first = result.qualities.first {
                    selectedQuality = first.id
                }
            } catch {
                guard !Task.isCancelled, previewVideoId == videoId else { return }
                parseError = error.localizedDescription
            }
            if previewVideoId == videoId {
                isParsing = false
            }
        }
    }

    private func startPreviewDownload(videoId: String, force: Bool) {
        clipboardWatcher.markImported(videoId: videoId)
        downloadManager.startDownload(
            urlOrId: previewRawURL.isEmpty ? videoId : previewRawURL,
            title: parsedPayload?.title,
            thumbnailUrl: parsedPayload?.thumbnailUrl,
            qualityId: selectedQuality,
            captionTrack: selectedCaptionTrack.isEmpty ? nil : selectedCaptionTrack,
            secondaryCaptionTrack: selectedSecondaryLang.isEmpty ? nil : selectedSecondaryLang,
            force: force
        )
        dismissPreview(clearOmnibar: true)
    }

    private func dismissPreview(clearOmnibar: Bool) {
        parseTask?.cancel()
        parseTask = nil
        isParsing = false
        parseError = nil
        parsedPayload = nil
        previewVideoId = nil
        previewRawURL = ""
        if clearOmnibar {
            omnibarText = ""
        }
    }

    private func isVideoDownloading(_ videoId: String) -> Bool {
        guard let task = downloadManager.tasks[videoId] else { return false }
        return task.stage == .starting || task.stage == .downloading || task.stage == .merging
    }
}
