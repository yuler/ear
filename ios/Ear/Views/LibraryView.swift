// Compact list row and byte formatter: ios/Ear/Views/LibraryItemRowView.swift
import SwiftUI

struct LibraryView: View {
    @Bindable var engine: MirrorEngine
    @Binding var incomingPairPayload: PairPayload?

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.colorScheme) private var colorScheme

    @State private var settingsPresented = false
    @State private var pairSheetMode: PairSheetMode?
    @State private var selectedVideoId: String?
    @State private var showRemovedSection = false
    @State private var toast: ToastMessage?
    @State private var toastTask: Task<Void, Never>?
    @State private var pendingDeleteTasks: [String: Task<Void, Never>] = [:]

    private var copy: AppCopy { AppCopy(engine.settings.language) }
    private var theme: EarTheme { EarTheme(colorScheme: colorScheme, appAccent: engine.settings.accent) }
    private var isRegularWidth: Bool { horizontalSizeClass == .regular }

    private var activeItems: [MirrorItemView] {
        engine.library.filter { $0.status != .removed }
    }

    private var removedItems: [MirrorItemView] {
        engine.library.filter { $0.status == .removed }
    }

    var body: some View {
        NavigationStack {
            Group {
                if engine.macs.isEmpty && activeItems.isEmpty {
                    unpairedEmptyView
                } else if activeItems.isEmpty && removedItems.isEmpty {
                    noVideosEmptyView
                } else if isRegularWidth {
                    libraryGridView
                } else {
                    libraryListView
                }
            }
            .navigationTitle(copy.appTitle)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        pairSheetMode = .scanner
                    } label: {
                        Image(systemName: "qrcode.viewfinder")
                    }
                    .accessibilityLabel(copy.scanToPair)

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
                    }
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

    private var unpairedEmptyView: some View {
        ContentUnavailableView {
            Label(copy.connectTitle, systemImage: "headphones")
        } description: {
            Text(copy.connectBody)
        } actions: {
            VStack(spacing: 12) {
                Button {
                    pairSheetMode = .scanner
                } label: {
                    Label(copy.scanToPair, systemImage: "qrcode.viewfinder")
                        .frame(minWidth: 180)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button(copy.manualPairBtn) {
                    pairSheetMode = .manual
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var noVideosEmptyView: some View {
        List {
            statusBannerSection
            ContentUnavailableView {
                Label(copy.noVideosYet, systemImage: "film.stack")
            } description: {
                Text(copy.noVideosHint)
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await engine.pollAllMacs()
        }
    }

    private var libraryListView: some View {
        List {
            if !engine.macs.isEmpty {
                statusBannerSection
            }

            Section {
                ForEach(activeItems) { item in
                    Button {
                        handleTap(item)
                    } label: {
                        LibraryItemRow(item: item, engine: engine, copy: copy)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            handleDelete(item)
                        } label: {
                            Label(copy.delete, systemImage: "trash")
                        }
                    }
                }
            }

            if !removedItems.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $showRemovedSection) {
                        ForEach(removedItems) { item in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.subheadline)
                                        .lineLimit(1)
                                    Text(formatBytes(item.sizeBytes))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(copy.remirror) {
                                    engine.remirror(videoId: item.videoId)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    } label: {
                        Label("\(copy.onComputerOnlySection) (\(removedItems.count))", systemImage: "desktopcomputer")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await engine.pollAllMacs()
        }
    }

    private var libraryGridView: some View {
        let columns = [GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 16)]
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !engine.macs.isEmpty {
                    statusBannerContent
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(theme.line, lineWidth: 1)
                        )
                }

                if !activeItems.isEmpty {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(activeItems) { item in
                            Button {
                                handleTap(item)
                            } label: {
                                LibraryPosterCardView(
                                    item: item,
                                    engine: engine,
                                    theme: theme,
                                    copy: copy
                                )
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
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
                        }
                    }
                }

                if !removedItems.isEmpty {
                    DisclosureGroup(isExpanded: $showRemovedSection) {
                        VStack(spacing: 10) {
                            ForEach(removedItems) { item in
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.subheadline)
                                            .lineLimit(1)
                                        Text(formatBytes(item.sizeBytes))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button(copy.remirror) {
                                        engine.remirror(videoId: item.videoId)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                                .padding(.top, 4)
                            }
                        }
                        .padding(.top, 6)
                    } label: {
                        Label("\(copy.onComputerOnlySection) (\(removedItems.count))", systemImage: "desktopcomputer")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(16)
                    .background(theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(theme.line, lineWidth: 1)
                    )
                }
            }
            .frame(maxWidth: 1440, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .background(theme.well)
        .refreshable {
            await engine.pollAllMacs()
        }
    }

    private var statusBannerSection: some View {
        Section {
            statusBannerContent
                .padding(.vertical, 2)
        }
    }

    private var statusBannerContent: some View {
        let stats = engine.syncStats
        let onlineNames = engine.macs.filter { engine.onlineMacIds.contains($0.id) }.map(\.shortName)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if engine.pausedInBackground {
                    Image(systemName: "pause.circle.fill")
                        .foregroundStyle(.orange)
                    Text(copy.bannerPausedBg)
                        .font(.footnote.weight(.medium))
                } else if onlineNames.isEmpty {
                    Image(systemName: "wifi.exclamationmark")
                        .foregroundStyle(.orange)
                    Text(copy.bannerOffline)
                        .font(.footnote.weight(.medium))
                } else if !stats.complete {
                    ProgressView()
                        .controlSize(.small)
                    Text(copy.bannerSyncing(done: stats.ready, total: stats.reachableWanted, active: stats.syncing))
                        .font(.footnote.weight(.medium))
                } else {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(copy.bannerSynced(names: onlineNames, awayCount: stats.away))
                        .font(.footnote.weight(.medium))
                }
            }
            if !stats.complete && !onlineNames.isEmpty && !engine.pausedInBackground {
                ProgressView(value: stats.overallProgress)
            }
        }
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
