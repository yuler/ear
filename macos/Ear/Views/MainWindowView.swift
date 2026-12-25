import AppKit
import SwiftUI

public enum AppPage: Hashable, Sendable {
    case library
    case discover
}

/// Main window shell aligned with Desktop (`desktop/App.tsx`).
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
    @Binding var currentPage: AppPage

    @Namespace private var heroNamespace
    @State private var backfillService: SubtitleBackfillService?
    @State private var mergeCoordinator = DownloadMergeCoordinator()
    @State private var ffmpegBannerDismissed = false
    @State private var omnibarText: String = ""
    @FocusState private var isOmnibarFocused: Bool

    @State private var selectionMode: Bool = false
    @State private var selectedVideoIds: Set<String> = []
    @State private var openedEntry: LibraryEntry?

    // Anchored ClipboardCardPopover state
    @State private var previewVideoId: String?
    @State private var previewRawURL: String = ""
    @State private var previewSource: PreviewSource = .link
    @State private var parsedPayload: ParsedVideoPayload?
    @State private var isParsing: Bool = false
    @State private var parseStatus: String = ""
    @State private var parseError: String?
    @State private var selectedQuality: String = "720p"
    @State private var selectedCaptionTrack: String = ""
    @State private var selectedSecondaryLang: String = "zh-Hans"
    @State private var parseTask: Task<Void, Never>?

    private var isOmnibarLink: Bool { YouTubeURLParser.isLinkText(omnibarText) }
    private var activeSearchQuery: String { (isOmnibarLink || previewVideoId != nil) ? "" : omnibarText }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        let resolvedBackfill = backfillService ?? SubtitleBackfillService(
            paths: paths,
            libraryStore: libraryStore,
            settings: settings
        )

        ZStack(alignment: .topLeading) {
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
                    heroNamespace: heroNamespace,
                    onBack: {
                        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.26)) {
                            openedEntry = nil
                        }
                    }
                )
                .transition(.opacity)
                .zIndex(10)
            } else {
                VStack(spacing: 0) {
                    TopBarView(
                        omnibarText: $omnibarText,
                        isOmnibarFocused: $isOmnibarFocused,
                        isLinkText: isOmnibarLink || previewVideoId != nil,
                        isParsing: isParsing,
                        showClipboardPasteButton: !settings.clipboardAutoDetect,
                        isSettingsOpen: showSettingsModal,
                        hasUpdateDot: updaterController.hasAvailableUpdate,
                        placeholder: L("topbar.placeholder.library"),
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

                    // Diagnostic banners live in `Views/Chrome/ShellBannersView.swift`.
                    ShellDiagnosticBanners(
                        diagnosticsService: diagnosticsService,
                        settings: settings,
                        ffmpegBannerDismissed: $ffmpegBannerDismissed,
                        onOpenSystemSettings: {
                            settingsTab = .system
                            showSettingsModal = true
                        }
                    )

                    ZStack(alignment: .topLeading) {
                        Group {
                            switch currentPage {
                            case .library:
                                LibraryView(
                                    libraryStore: libraryStore,
                                    downloadManager: downloadManager,
                                    discoverService: discoverService,
                                    mirrorService: mirrorService,
                                    backfillService: resolvedBackfill,
                                    mergeCoordinator: mergeCoordinator,
                                    settings: settings,
                                    searchText: activeSearchQuery,
                                    heroNamespace: heroNamespace,
                                    selectionMode: $selectionMode,
                                    selectedVideoIds: $selectedVideoIds,
                                    onOpenEntry: { entry in
                                        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                                            openedEntry = entry
                                        }
                                    },
                                    onSelectDiscoverItem: { item in
                                        openURLPreview(url: item.youtubeURL, videoId: item.videoId, source: .discover)
                                    },
                                    onBrowseDiscover: {
                                        currentPage = .discover
                                    },
                                    onFocusOmnibar: {
                                        isOmnibarFocused = true
                                    },
                                    onClearSearch: {
                                        omnibarText = ""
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
                                        openURLPreview(url: item.youtubeURL, videoId: item.videoId, source: .discover)
                                    },
                                    onOpenEntry: { entry in
                                        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.32)) {
                                            openedEntry = entry
                                        }
                                    },
                                    onClearSearch: {
                                        omnibarText = ""
                                    }
                                )
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        if let videoId = previewVideoId {
                            Color.black.opacity(0.001)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    clipboardWatcher.dismissCurrent()
                                    dismissPreview(clearOmnibar: true)
                                }

                            ClipboardCardPopover(
                                source: previewSource,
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
                                onRetryParse: { startParse(url: previewRawURL, videoId: videoId) },
                                onDownload: { startPreviewDownload(videoId: videoId, force: $0) },
                                onOpenExisting: { entry in
                                    dismissPreview(clearOmnibar: true)
                                    openedEntry = entry
                                },
                                onDismiss: {
                                    clipboardWatcher.dismissCurrent()
                                    dismissPreview(clearOmnibar: true)
                                }
                            )
                            .padding(.top, 6)
                            .padding(.leading, TopBarView.omnibarLeadingOffset)
                            .padding(.trailing, TopBarView.omnibarTrailingOffset)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .animation(.easeOut(duration: 0.16), value: previewVideoId != nil)
                }
                .background(theme.ground)
            }

            // In-window centered Settings split modal (680x500); backdrop lives in `ShellBannersView.swift`.
            if showSettingsModal {
                SettingsModalBackdrop(
                    settings: settings,
                    paths: paths,
                    mirrorService: mirrorService,
                    diagnosticsService: diagnosticsService,
                    updaterController: updaterController,
                    selectedTab: $settingsTab,
                    onClose: { showSettingsModal = false }
                )
                .zIndex(30)
            }
            // Dev corner ribbon (`desktop/ui/DevRibbon.tsx`)
            DevRibbonView()
                .zIndex(40)

            // Bottom-centered Toast host (`desktop/ui/Toast.tsx`)
            ToastHostView(toastCenter: ToastCenter.shared)
                .zIndex(50)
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
                openURLPreview(url: trimmed, videoId: videoId, source: .link, updateOmnibar: false)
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
            if backfillService == nil {
                backfillService = SubtitleBackfillService(
                    paths: paths,
                    libraryStore: libraryStore,
                    settings: settings
                )
            }
            downloadManager.onBeforeMergeCompletion = { [mergeCoordinator] task in
                mergeCoordinator.captureBeforeMerge(task: task)
            }
            consumePendingImportURL()
            selectedQuality = settings.defaultQuality.rawValue
            selectedSecondaryLang = settings.defaultSecondarySubtitleLang
            libraryStore.reload()
            libraryStore.startWatching()
            checkClipboardNow()
            Task { await diagnosticsService.refresh() }
        }
        .onDisappear {
            libraryStore.stopWatching()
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
                dismissPreview(clearOmnibar: true)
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
            if let existing = libraryStore.entry(for: videoId), existing.state == .ready {
                dismissPreview(clearOmnibar: true)
                openedEntry = existing
            } else {
                startPreviewDownload(videoId: videoId, force: false)
            }
        } else {
            openURLPreview(url: trimmed, videoId: videoId, source: .link, updateOmnibar: false)
        }
    }

    private func pasteFromClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return }
        if let videoId = YouTubeURLParser.extractVideoId(from: text) {
            openURLPreview(url: text, videoId: videoId, source: .clipboard)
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
            openURLPreview(url: detected.rawUrl, videoId: detected.videoId, source: .clipboard, updateOmnibar: true)
        }
    }

    /// Handles `ear://` deep links, including ones delivered before this view appeared.
    private func consumePendingImportURL() {
        let target = pendingImportURL
        guard !target.isEmpty else { return }
        pendingImportURL = ""
        if let videoId = YouTubeURLParser.extractVideoId(from: target) {
            openedEntry = nil
            openURLPreview(url: target, videoId: videoId, source: .link)
        } else {
            openedEntry = nil
            omnibarText = target
            isOmnibarFocused = true
        }
    }

    private func openURLPreview(
        url: String,
        videoId: String,
        source: PreviewSource = .link,
        updateOmnibar: Bool = true
    ) {
        if updateOmnibar {
            omnibarText = url
        }
        previewSource = source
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
