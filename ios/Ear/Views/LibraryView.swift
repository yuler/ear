// Home sections: ios/Ear/Views/Home/ContinueLearningHeroView.swift, SyncingSectionView.swift, LibraryEmptyViews.swift, RemovedVideosSheetView.swift
import SwiftUI

struct LibraryView: View {
    @Bindable var engine: MirrorEngine
    @Binding var incomingPairPayload: PairPayload?

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme

    @State private var settingsPresented = false
    @State private var pairSheetMode: PairSheetMode?
    @State private var selectedVideoId: String?
    @State private var removedSheetPresented = false
    @State private var toast: ToastMessage?
    @State private var toastTask: Task<Void, Never>?
    @State private var pendingDeleteTasks: [String: Task<Void, Never>] = [:]

    private var copy: AppCopy { AppCopy(engine.settings.language) }
    private var theme: EarTheme { EarTheme(colorScheme: colorScheme) }
    private var isRegularWidth: Bool { horizontalSizeClass == .regular }
    private var isUnpairedEmpty: Bool { engine.macs.isEmpty && activeItems.isEmpty }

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

    var body: some View {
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
            .navigationTitle(copy.appTitle)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !isUnpairedEmpty {
                        Button {
                            pairSheetMode = .scanner
                        } label: {
                            Image(systemName: "qrcode.viewfinder")
                        }
                        .accessibilityLabel(copy.scanToPair)
                    }

                    Button {
                        settingsPresented = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel(copy.settingsTitle)
                }
            }
            .navigationDestination(item: $selectedVideoId) { videoId in
                VideoDetailView(
                    videoId: videoId,
                    engine: engine,
                    onToast: { showToast($0) }
                )
            }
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
            .overlay(alignment: .bottom) {
                if let toast {
                    toastBanner(toast)
                        .frame(maxWidth: isRegularWidth ? 440 : .infinity)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: toast)
            .onChange(of: incomingPairPayload) { _, payload in
                guard let payload else { return }
                incomingPairPayload = nil
                settingsPresented = false
                pairSheetMode = .deepLink(payload)
            }
            .onChange(of: engine.lastNotice) { _, notice in
                guard case let .removedByPC(macName) = notice else { return }
                showToast(copy.toastRemovedByPC(macName))
                engine.clearNotice()
            }
        }
    }

    private var homeScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let candidate = engine.continueLearningCandidate {
                    ContinueLearningHeroView(
                        item: candidate.item,
                        progress: candidate.progress,
                        engine: engine,
                        theme: theme,
                        copy: copy,
                        onResume: { selectedVideoId = candidate.item.videoId }
                    )
                }

                if !syncingItems.isEmpty {
                    SyncingSectionView(
                        items: syncingItems,
                        engine: engine,
                        theme: theme,
                        copy: copy,
                        onTapItem: handleTap
                    )
                } else if engine.pausedInBackground {
                    noticeChip(icon: "pause.circle.fill", color: theme.amber, text: copy.bannerPausedBg)
                } else if hasOfflinePending {
                    noticeChip(icon: "wifi.exclamationmark", color: theme.amber, text: copy.bannerOfflinePending)
                }

                librarySection
            }
            .frame(maxWidth: isRegularWidth ? 1200 : .infinity, alignment: .leading)
            .padding(.horizontal, isRegularWidth ? 24 : 16)
            .padding(.top, 8)
            .padding(.bottom, 34)
            .frame(maxWidth: .infinity)
        }
        .background(theme.groupedGround)
        .refreshable {
            await engine.pollAllMacs()
        }
    }

    private var librarySection: some View {
        let mode = engine.settings.libraryViewMode
        let downloadedBytes = engine.storageSummary.totalBytes
        let availableText = engine.availableDeviceBytes.map { formatBytes($0) }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text(copy.librarySectionTitle)
                    .font(.title2.weight(.bold))
                Text("\(libraryItems.count)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Spacer(minLength: 8)

                viewModeToggle(mode: mode)
            }
            .padding(.horizontal, 4)

            Text(copy.libraryStorageSubtitle(downloaded: formatBytes(downloadedBytes), available: availableText))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .padding(.horizontal, 4)
                .padding(.bottom, 2)

            if !libraryItems.isEmpty {
                Group {
                    if mode == .grid {
                        libraryGridBody
                    } else {
                        libraryListBody
                    }
                }
                .animation(.easeOut(duration: 0.2), value: mode)
            }

            if !removedItems.isEmpty {
                HStack(spacing: 4) {
                    Text(copy.onComputerOnlyFooter(removedItems.count))
                        .foregroundStyle(.secondary)
                    Text("·")
                        .foregroundStyle(.secondary)
                    Button(copy.viewAction) {
                        removedSheetPresented = true
                    }
                    .foregroundStyle(theme.brand)
                }
                .font(.footnote)
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
            }
        }
    }

    private func viewModeToggle(mode: LibraryViewMode) -> some View {
        HStack(spacing: 2) {
            viewModeButton(target: .grid, active: mode == .grid, icon: "square.grid.2x2", label: copy.gridViewLabel)
            viewModeButton(target: .list, active: mode == .list, icon: "list.bullet", label: copy.listViewLabel)
        }
        .padding(2)
        .background(theme.well, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func viewModeButton(target: LibraryViewMode, active: Bool, icon: String, label: String) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) {
                engine.updateLibraryViewMode(target)
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(active ? theme.brand : .secondary)
                .frame(width: 34, height: 28)
                .background(
                    active ? (theme.isDark ? Color(white: 0.24) : theme.card) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .shadow(color: active ? .black.opacity(0.08) : .clear, radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var libraryGridBody: some View {
        let columns: [GridItem] = isRegularWidth
            ? [GridItem(.adaptive(minimum: 210, maximum: 280), spacing: 14)]
            : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

        return LazyVGrid(columns: columns, spacing: 18) {
            ForEach(libraryItems) { item in
                Button {
                    handleTap(item)
                } label: {
                    LibraryPosterCardView(
                        item: item,
                        progress: engine.progress(for: item.videoId),
                        engine: engine,
                        theme: theme,
                        copy: copy
                    )
                }
                .buttonStyle(.plain)
                .contextMenu {
                    itemContextMenu(for: item)
                }
            }
        }
    }

    private var libraryListBody: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(libraryItems.enumerated()), id: \.element.id) { index, item in
                Button {
                    handleTap(item)
                } label: {
                    LibraryItemRow(
                        item: item,
                        progress: engine.progress(for: item.videoId),
                        engine: engine,
                        theme: theme,
                        copy: copy
                    )
                }
                .buttonStyle(.plain)
                .contextMenu {
                    itemContextMenu(for: item)
                }

                if index < libraryItems.count - 1 {
                    Divider()
                        .padding(.leading, 136)
                }
            }
        }
        .background(theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private func itemContextMenu(for item: MirrorItemView) -> some View {
        if item.status != .ready {
            Button {
                handleTap(item)
            } label: {
                Label(copy.prioritizeSync, systemImage: "arrow.up.circle")
            }
        }
        Button(role: .destructive) {
            handleDelete(item)
        } label: {
            Label(copy.delete, systemImage: "trash")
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

    private func handleTap(_ item: MirrorItemView) {
        if item.status == .ready {
            selectedVideoId = item.videoId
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

    private func showToast(_ text: String, undo: (() -> Void)? = nil) {
        toastTask?.cancel()
        let message = ToastMessage(text: text, undo: undo)
        toast = message
        toastTask = Task {
            try? await Task.sleep(for: .seconds(undo == nil ? 2.6 : 4.0))
            guard !Task.isCancelled else { return }
            if toast?.id == message.id { toast = nil }
        }
    }

    private func toastBanner(_ msg: ToastMessage) -> some View {
        HStack(spacing: 12) {
            Text(msg.text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer(minLength: 8)
            if let undo = msg.undo {
                Button(copy.undo) {
                    toast = nil
                    undo()
                }
                .font(.footnote.weight(.bold))
                .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }
}

private struct ToastMessage: Equatable, Identifiable {
    let id = UUID()
    let text: String
    let undo: (() -> Void)?

    static func == (lhs: ToastMessage, rhs: ToastMessage) -> Bool {
        lhs.id == rhs.id
    }
}
