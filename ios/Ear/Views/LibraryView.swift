// Section grid/list: LibrarySectionView.swift. Top hero/search chrome: Home/LibraryHomeTopSectionView.swift. Toast/selection chrome: LibraryToastBanner.swift. Player overlay: Player/PlayerOverlayPresentation.swift
import SwiftUI
import UIKit

struct LibraryView: View {
    @Bindable var engine: MirrorEngine
    let playerSession: PlayerSession
    @Binding var incomingPairPayload: PairPayload?

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.colorScheme) private var colorScheme

    @State private var settingsPresented = false
    @State private var pairSheetMode: PairSheetMode?
    @State private var playerPresentation = PlayerPresentationCoordinator()
    @State private var removedSheetPresented = false
    @State private var toast: LibraryToastMessage?
    @State private var toastTask: Task<Void, Never>?
    @State private var pendingDeleteTasks: [String: Task<Void, Never>] = [:]
    @State private var selectionMode = false
    @State private var selectedIds: Set<String> = []
    @State private var batchDeleteConfirmPresented = false
    @State private var scrolledPastLibraryHeader = false
    @State private var searchText = ""
    @State private var isSearchPresented = false

    private var copy: AppCopy { AppCopy(engine.settings.language) }
    private var theme: EarTheme { EarTheme(colorScheme: colorScheme) }
    private var isRegularWidth: Bool { horizontalSizeClass == .regular }
    private var isUnpairedEmpty: Bool { engine.macs.isEmpty && activeItems.isEmpty }
    private var hasTopHomeContent: Bool {
        engine.continueLearningCandidate != nil || !syncingItems.isEmpty
    }

    private var activeNavigationTitle: String {
        if selectionMode {
            return copy.selectedCountLabel(selectedIds.count)
        }
        if isSearchActive {
            return copy.librarySectionTitle
        }
        if isUnpairedEmpty || (activeItems.isEmpty && removedItems.isEmpty) {
            return copy.recentlyTitle
        }
        if !hasTopHomeContent || scrolledPastLibraryHeader {
            return copy.librarySectionTitle
        }
        return copy.recentlyTitle
    }

    private var activeItems: [MirrorItemView] {
        engine.library.filter { $0.status != .removed }
    }

    private var syncingItems: [MirrorItemView] {
        activeItems.filter { $0.status == .syncing || $0.status == .queued }
    }

    private var libraryItems: [MirrorItemView] {
        activeItems.filter { $0.status == .ready || $0.status == .away }
    }

    private var canSearchLibrary: Bool {
        !isUnpairedEmpty && !libraryItems.isEmpty && !selectionMode
    }

    private var isSearchActive: Bool {
        canSearchLibrary && LibrarySearchFilter.hasActiveQuery(searchText)
    }

    private var trimmedSearchQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredLibraryItems: [MirrorItemView] {
        isSearchActive ? LibrarySearchFilter.filter(libraryItems, query: searchText) : libraryItems
    }

    private var showBottomMiniPlayer: Bool {
        playerSession.showMiniPlayer && !isSearchPresented
    }

    private var removedItems: [MirrorItemView] {
        engine.library.filter { $0.status == .removed }
    }

    private var hasOfflinePending: Bool {
        !engine.macs.isEmpty
            && engine.onlineMacIds.isEmpty
            && activeItems.contains(where: { $0.status == .away })
    }

    private var allLibrarySelected: Bool {
        !libraryItems.isEmpty && libraryItems.allSatisfy { selectedIds.contains($0.videoId) }
    }

    var body: some View {
        ZStack {
            NavigationStack {
                Group {
                    if isUnpairedEmpty {
                        UnpairedEmptyView(
                            theme: theme,
                            copy: copy,
                            onScanPair: { pairSheetMode = .scanner },
                            onManualPair: { pairSheetMode = .manual }
                        )
                    } else if activeItems.isEmpty && removedItems.isEmpty {
                        NoVideosEmptyView(
                            engine: engine,
                            theme: theme,
                            copy: copy,
                            onRefresh: { Task { await engine.pollAllMacs() } }
                        )
                        .refreshable {
                            await engine.pollAllMacs()
                        }
                    } else if isSearchActive && filteredLibraryItems.isEmpty {
                        ContentUnavailableView.search(text: trimmedSearchQuery)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(theme.groupedGround)
                    } else {
                        homeScrollView
                    }
                }
                .navigationTitle(activeNavigationTitle)
                .toolbar { libraryToolbar }
                .modifier(
                    ConditionalLibrarySearchModifier(
                        enabled: canSearchLibrary,
                        text: $searchText,
                        isPresented: $isSearchPresented,
                        prompt: copy.searchLibraryPrompt
                    )
                )
                .sheet(isPresented: $settingsPresented) {
                SettingsSheetView(
                    engine: engine,
                    onPairNew: {
                        settingsPresented = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            pairSheetMode = .scanner
                        }
                    },
                    onToast: { showToast($0) }
                )
            }
            .sheet(item: $pairSheetMode) { mode in
                PairSheetView(
                    engine: engine,
                    initialMode: mode,
                    onPaired: { mac in
                        showToast(copy.toastPaired(mac.shortName))
                    }
                )
            }
            .sheet(isPresented: $removedSheetPresented) {
                RemovedVideosSheetView(
                    items: removedItems,
                    copy: copy,
                    onRemirror: { videoId in
                        engine.remirror(videoId: videoId)
                        if removedItems.count <= 1 {
                            removedSheetPresented = false
                        }
                    }
                )
            }
            .alert(copy.batchDeleteAlertTitle, isPresented: $batchDeleteConfirmPresented) {
                Button(copy.cancel, role: .cancel) {}
                Button(copy.delete, role: .destructive) {
                    commitBatchDelete()
                }
            } message: {
                Text(copy.batchDeleteAlertMessage(selectedIds.count))
            }
            .overlay(alignment: .bottom) {
                MiniPlayerSlotAnchor(
                    isRegularWidth: isRegularWidth,
                    isSearchPresented: isSearchPresented,
                    onFrameChange: { playerPresentation.updateMiniPlayerTargetFrame($0) }
                )
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 8) {
                    if let toast {
                        LibraryToastBanner(
                            message: toast,
                            undoLabel: copy.undo,
                            onUndo: {
                                self.toast = nil
                                toast.undo?()
                            }
                        )
                        .frame(maxWidth: isRegularWidth ? 440 : .infinity)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    if showBottomMiniPlayer {
                        MiniPlayerPresentationHost(
                            presentation: playerPresentation,
                            session: playerSession,
                            theme: theme,
                            copy: copy,
                            isRegularWidth: isRegularWidth,
                            onExpand: {
                                if let activeId = playerSession.videoId {
                                    playerPresentation.present(videoId: activeId, fromMiniPlayer: true, session: playerSession)
                                }
                            },
                            onClose: {
                                withAnimation(.snappy(duration: 0.24)) {
                                    playerSession.close()
                                }
                            }
                        )
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
            .animation(.snappy, value: toast)
            .animation(.snappy(duration: 0.28), value: showBottomMiniPlayer)
            .onAppear {
                playerSession.pipController.onRestoreUserInterface = { [weak playerSession] in
                    guard let session = playerSession, let activeId = session.videoId else { return }
                    playerPresentation.present(videoId: activeId, fromMiniPlayer: true, session: session)
                }
            }
            .onChange(of: incomingPairPayload) { _, payload in
                guard let payload else { return }
                incomingPairPayload = nil
                settingsPresented = false
                isSearchPresented = false
                exitSelectionMode()
                pairSheetMode = .deepLink(payload)
            }
            .onChange(of: engine.lastNotice) { _, notice in
                guard case let .removedByPC(macName) = notice else { return }
                showToast(copy.toastRemovedByPC(macName))
                engine.clearNotice()
            }
            .onChange(of: libraryItems.map(\.videoId)) { _, ids in
                selectedIds = selectedIds.intersection(Set(ids))
                if libraryItems.isEmpty {
                    searchText = ""
                    isSearchPresented = false
                    if selectionMode {
                        exitSelectionMode()
                    }
                }
            }
            }

            if let videoId = playerPresentation.selectedVideoId {
                PlayerOverlayPresentationHost(
                    videoId: videoId,
                    presentation: playerPresentation,
                    engine: engine,
                    playerSession: playerSession,
                    isRegularWidth: isRegularWidth,
                    colorScheme: colorScheme,
                    onToast: { showToast($0) }
                )
                .zIndex(50)
            }
        }
    }

    @ToolbarContentBuilder
    private var libraryToolbar: some ToolbarContent {
        LibraryToolbarContent(
            selectionMode: selectionMode,
            isUnpairedEmpty: isUnpairedEmpty,
            hasLibraryItems: !libraryItems.isEmpty,
            allLibrarySelected: allLibrarySelected,
            hasSelectedItems: !selectedIds.isEmpty,
            copy: copy,
            onToggleSelectAll: {
                if allLibrarySelected {
                    selectedIds.removeAll()
                } else {
                    selectedIds = Set(libraryItems.map(\.videoId))
                }
            },
            onRequestBatchDelete: { batchDeleteConfirmPresented = true },
            onExitSelectionMode: exitSelectionMode,
            onOpenScanner: { pairSheetMode = .scanner },
            onEnterSelectionMode: {
                withAnimation(.snappy) {
                    searchText = ""
                    isSearchPresented = false
                    selectionMode = true
                    selectedIds = []
                }
            },
            onOpenSettings: { settingsPresented = true }
        )
    }

    private var homeScrollView: some View {
        GeometryReader { geo in
            let metrics = HomeLayoutMetrics.resolve(
                width: geo.size.width,
                height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom,
                isRegularHorizontal: isRegularWidth,
                isCompactVertical: verticalSizeClass == .compact
            )
            let innerWidth = min(
                max(0, geo.size.width - metrics.horizontalPadding * 2),
                metrics.contentMaxWidth ?? .infinity
            )

            ScrollView {
                VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                    if !selectionMode && !isSearchActive {
                        LibraryHomeTopSectionView(
                            engine: engine,
                            syncingItems: syncingItems,
                            hasOfflinePending: hasOfflinePending,
                            metrics: metrics,
                            availableWidth: innerWidth,
                            theme: theme,
                            copy: copy,
                            onResume: { item, frame in
                                playerPresentation.present(
                                    videoId: item.videoId,
                                    fromMiniPlayer: false,
                                    sourceFrame: frame,
                                    session: playerSession
                                )
                            },
                            onTapSyncing: { handleTap($0, sourceFrame: nil) }
                        )
                    }

                    LibrarySectionView(
                        engine: engine,
                        items: filteredLibraryItems,
                        removedCount: removedItems.count,
                        selectionMode: selectionMode,
                        isSearching: isSearchActive,
                        selectedIds: selectedIds,
                        layout: metrics,
                        theme: theme,
                        copy: copy,
                        onTapItem: handleLibraryItemTap,
                        onDeleteItem: handleDelete,
                        onOpenRemoved: { removedSheetPresented = true }
                    )
                    .background(alignment: .top) {
                        GeometryReader { headerGeo in
                            Color.clear.preference(
                                key: LibraryHeaderMinYPreferenceKey.self,
                                value: headerGeo.frame(in: .named("homeScroll")).minY
                            )
                        }
                        .frame(height: 1)
                    }
                }
                .frame(maxWidth: metrics.contentMaxWidth ?? .infinity, alignment: .leading)
                .padding(.horizontal, metrics.horizontalPadding)
                .padding(.top, metrics.topPadding)
                .padding(.bottom, showBottomMiniPlayer ? 96 : 34)
                .frame(maxWidth: .infinity)
            }
            .coordinateSpace(name: "homeScroll")
            .onPreferenceChange(LibraryHeaderMinYPreferenceKey.self) { minY in
                let passed = hasTopHomeContent && !selectionMode && minY <= 8
                if scrolledPastLibraryHeader != passed {
                    scrolledPastLibraryHeader = passed
                }
            }
            .background(theme.groupedGround)
            .refreshable {
                await engine.pollAllMacs()
            }
        }
    }

    private func handleLibraryItemTap(_ item: MirrorItemView, sourceFrame: CGRect?) {
        if selectionMode {
            if selectedIds.contains(item.videoId) {
                selectedIds.remove(item.videoId)
            } else {
                selectedIds.insert(item.videoId)
            }
            return
        }
        handleTap(item, sourceFrame: sourceFrame)
    }

    private func exitSelectionMode() {
        selectionMode = false
        selectedIds = []
    }

    private func handleTap(_ item: MirrorItemView, sourceFrame: CGRect? = nil) {
        if item.status == .ready {
            if isSearchPresented {
                UIApplication.shared.sendAction(
                    #selector(UIResponder.resignFirstResponder),
                    to: nil,
                    from: nil,
                    for: nil
                )
            }
            let fromMini = playerSession.videoId == item.videoId && playerSession.showMiniPlayer && !isSearchPresented
            playerPresentation.present(
                videoId: item.videoId,
                fromMiniPlayer: fromMini,
                sourceFrame: fromMini ? nil : sourceFrame,
                preferSourceCardOnDismiss: isSearchPresented,
                session: playerSession
            )
            return
        }
        engine.prioritize(videoId: item.videoId)
        switch item.status {
        case .syncing:
            showToast(copy.toastSyncingTap(Int((item.progress * 100).rounded())))
        case .away:
            showToast(copy.toastAwayTap(item.sources.first?.shortName ?? item.fallbackSourceShortName ?? ""))
        default:
            showToast(copy.toastPrioritized(item.title))
        }
    }

    private func handleDelete(_ item: MirrorItemView) {
        if playerSession.videoId == item.videoId {
            playerSession.close()
        }
        pendingDeleteTasks[item.videoId]?.cancel()
        let previous = engine.deleteLocal(videoId: item.videoId)
        let videoId = item.videoId
        pendingDeleteTasks[videoId] = Task {
            try? await Task.sleep(for: .seconds(4.2))
            guard !Task.isCancelled else { return }
            pendingDeleteTasks.removeValue(forKey: videoId)
            await engine.commitDeleteFiles(videoId: videoId)
        }
        showToast(copy.toastDeleted(item.title), undo: {
            pendingDeleteTasks[videoId]?.cancel()
            pendingDeleteTasks.removeValue(forKey: videoId)
            engine.restoreLocal(videoId: videoId, previous: previous)
        })
    }

    private func commitBatchDelete() {
        let targets = libraryItems.filter { selectedIds.contains($0.videoId) }
        guard !targets.isEmpty else { return }

        var previousById: [String: LocalItemRecord?] = [:]
        for item in targets {
            if playerSession.videoId == item.videoId {
                playerSession.close()
            }
            pendingDeleteTasks[item.videoId]?.cancel()
            previousById[item.videoId] = engine.deleteLocal(videoId: item.videoId)
            let videoId = item.videoId
            pendingDeleteTasks[videoId] = Task {
                try? await Task.sleep(for: .seconds(4.2))
                guard !Task.isCancelled else { return }
                pendingDeleteTasks.removeValue(forKey: videoId)
                await engine.commitDeleteFiles(videoId: videoId)
            }
        }

        let count = targets.count
        let ids = targets.map(\.videoId)
        exitSelectionMode()
        showToast(copy.toastDeletedBatch(count), undo: {
            for videoId in ids {
                pendingDeleteTasks[videoId]?.cancel()
                pendingDeleteTasks.removeValue(forKey: videoId)
                if let previous = previousById[videoId] {
                    engine.restoreLocal(videoId: videoId, previous: previous)
                }
            }
        })
    }

    private func showToast(_ text: String, undo: (() -> Void)? = nil) {
        toastTask?.cancel()
        let message = LibraryToastMessage(text: text, undo: undo)
        toast = message
        toastTask = Task {
            try? await Task.sleep(for: .seconds(undo == nil ? 2.6 : 4.0))
            guard !Task.isCancelled else { return }
            if toast?.id == message.id { toast = nil }
        }
    }
}

private struct LibraryHeaderMinYPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
