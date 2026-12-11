// Section grid/list: LibrarySectionView.swift. Toast/selection chrome: LibraryToastBanner.swift. Player overlay: Player/PlayerDismissGestures.swift
import SwiftUI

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
                    } else {
                        homeScrollView
                    }
                }
                .navigationTitle(activeNavigationTitle)
                .toolbar { libraryToolbar }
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

                    if playerSession.showMiniPlayer {
                        MiniPlayerBarView(
                            session: playerSession,
                            theme: theme,
                            copy: copy,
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
                        .frame(maxWidth: isRegularWidth ? 460 : .infinity)
                        .opacity(playerPresentation.isOverlayVisible ? 0 : 1)
                        .allowsHitTesting(!playerPresentation.isOverlayVisible)
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
            .animation(.snappy, value: toast)
            .animation(.snappy(duration: 0.28), value: playerSession.showMiniPlayer)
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
                if selectionMode && libraryItems.isEmpty {
                    exitSelectionMode()
                }
            }
            }

            if let videoId = playerPresentation.selectedVideoId {
                PlayerOverlayContainer(
                    collapseProgress: playerPresentation.collapseProgress,
                    morphMode: playerPresentation.morphMode,
                    pullDown: playerPresentation.pullDown,
                    isRegularWidth: isRegularWidth
                ) { safeInsets, fullScreenSize, morphProgress, isMiniPlayerMorph, cardOrigin in
                    VideoDetailView(
                        videoId: videoId,
                        engine: engine,
                        session: playerSession,
                        pullDown: playerPresentation.pullDown,
                        safeAreaInsets: safeInsets,
                        fullScreenSize: fullScreenSize,
                        morphProgress: morphProgress,
                        isMiniPlayerMorph: isMiniPlayerMorph,
                        cardOrigin: cardOrigin,
                        isSettled: playerPresentation.isSettled,
                        appColorScheme: colorScheme,
                        onSelectVideo: { nextVideoId in
                            playerPresentation.present(videoId: nextVideoId, fromMiniPlayer: false, session: playerSession)
                        },
                        onDismiss: { playerPresentation.dismissToMiniPlayer(session: playerSession) },
                        onToast: { showToast($0) }
                    )
                }
                // Window-wide dark (light status bar) only while fully presented. The player pins its own dark
                // scheme, so this flip never repaints it and happens while home is covered by the full player.
                .preferredColorScheme(playerPresentation.isSettled ? .dark : nil)
                .zIndex(50)
            }
        }
    }

    @ToolbarContentBuilder
    private var libraryToolbar: some ToolbarContent {
        if selectionMode {
            ToolbarItem(placement: .topBarLeading) {
                Button(allLibrarySelected ? copy.deselectAll : copy.selectAll) {
                    if allLibrarySelected {
                        selectedIds.removeAll()
                    } else {
                        selectedIds = Set(libraryItems.map(\.videoId))
                    }
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !selectedIds.isEmpty {
                    Button(role: .destructive) {
                        batchDeleteConfirmPresented = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel(copy.delete)
                }
                Button(copy.done) {
                    exitSelectionMode()
                }
            }
        } else {
            if !isUnpairedEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        pairSheetMode = .scanner
                    } label: {
                        Image(systemName: "qrcode.viewfinder")
                    }
                    .accessibilityLabel(copy.scanToPair)
                }
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                if !isUnpairedEmpty && !libraryItems.isEmpty {
                    Button {
                        withAnimation(.snappy) {
                            selectionMode = true
                            selectedIds = []
                        }
                    } label: {
                        Image(systemName: "checklist")
                    }
                    .accessibilityLabel(copy.batchSelectLabel)
                }

                Button {
                    settingsPresented = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel(copy.settingsTitle)
            }
        }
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
                    if !selectionMode {
                        homeTopSection(metrics: metrics, availableWidth: innerWidth)
                    }

                    LibrarySectionView(
                        engine: engine,
                        items: libraryItems,
                        removedCount: removedItems.count,
                        selectionMode: selectionMode,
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
                .padding(.bottom, playerSession.showMiniPlayer ? 96 : 34)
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

    @ViewBuilder
    private func homeTopSection(metrics: HomeLayoutMetrics, availableWidth: CGFloat) -> some View {
        let candidate = engine.continueLearningCandidate
        let hasSyncing = !syncingItems.isEmpty

        if let candidate,
           hasSyncing,
           let heroRatio = metrics.bentoHeroRatio,
           let bentoHeight = metrics.bentoHeight,
           availableWidth > 0 {
            let gap = metrics.bentoSpacing
            let heroWidth = floor((availableWidth - gap) * heroRatio)

            HStack(alignment: .top, spacing: gap) {
                ContinueLearningHeroView(
                    item: candidate.item,
                    progress: candidate.progress,
                    engine: engine,
                    style: metrics.heroStyle,
                    theme: theme,
                    copy: copy,
                    onResume: { frame in
                        playerPresentation.present(
                            videoId: candidate.item.videoId,
                            fromMiniPlayer: false,
                            sourceFrame: frame,
                            session: playerSession
                        )
                    }
                )
                .frame(width: heroWidth)

                SyncingSectionView(
                    items: syncingItems,
                    engine: engine,
                    columns: 1,
                    bentoHeight: bentoHeight,
                    theme: theme,
                    copy: copy,
                    onTapItem: { handleTap($0, sourceFrame: nil) }
                )
                .frame(maxWidth: .infinity)
            }
        } else {
            if let candidate {
                ContinueLearningHeroView(
                    item: candidate.item,
                    progress: candidate.progress,
                    engine: engine,
                    style: metrics.heroStyle,
                    theme: theme,
                    copy: copy,
                    onResume: { frame in
                        playerPresentation.present(
                            videoId: candidate.item.videoId,
                            fromMiniPlayer: false,
                            sourceFrame: frame,
                            session: playerSession
                        )
                    }
                )
                .frame(maxWidth: metrics.soloHeroMaxWidth ?? .infinity, alignment: .leading)
            }

            if hasSyncing {
                SyncingSectionView(
                    items: syncingItems,
                    engine: engine,
                    columns: metrics.stackedSyncColumns,
                    bentoHeight: nil,
                    theme: theme,
                    copy: copy,
                    onTapItem: { handleTap($0, sourceFrame: nil) }
                )
            } else if engine.pausedInBackground {
                noticeChip(icon: "pause.circle.fill", color: theme.amber, text: copy.bannerPausedBg)
            } else if hasOfflinePending {
                noticeChip(icon: "wifi.exclamationmark", color: theme.amber, text: copy.bannerOfflinePending)
            }
        }
    }

    private func noticeChip(icon: String, color: Color, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(color)
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
            let fromMini = playerSession.videoId == item.videoId && playerSession.showMiniPlayer
            playerPresentation.present(
                videoId: item.videoId,
                fromMiniPlayer: fromMini,
                sourceFrame: fromMini ? nil : sourceFrame,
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
