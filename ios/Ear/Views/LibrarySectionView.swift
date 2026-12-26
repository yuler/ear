import SwiftUI

/// Media-library section header + grid/list bodies (selection chrome included).
struct LibrarySectionView: View {
    @Bindable var engine: MirrorEngine
    let items: [MirrorItemView]
    let removedCount: Int
    let selectionMode: Bool
    let isSearching: Bool
    let selectedIds: Set<String>
    let layout: HomeLayoutMetrics
    let theme: EarTheme
    let copy: AppCopy
    let onTapItem: (MirrorItemView, CGRect?) -> Void
    let onDeleteItem: (MirrorItemView) -> Void
    let onDeleteFromGroup: (MirrorItemView) -> Void
    let onOpenRemoved: () -> Void

    var body: some View {
        let mode = engine.settings.libraryViewMode
        let downloadedBytes = engine.storageSummary.totalBytes
        let availableText = engine.availableDeviceBytes.map { formatBytes($0) }

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text(selectionMode ? copy.selectedCountLabel(selectedIds.count) : copy.librarySectionTitle)
                    .font(.title2.weight(.bold))
                if !selectionMode {
                    Text("\(items.count)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Spacer(minLength: 8)

                if !selectionMode {
                    viewModeToggle(mode: mode)
                }
            }
            .padding(.horizontal, 4)
            .animation(.snappy, value: selectionMode)

            if !selectionMode && !isSearching {
                Text(copy.libraryStorageSubtitle(downloaded: formatBytes(downloadedBytes), available: availableText))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .padding(.horizontal, 4)
                    .padding(.bottom, 2)
            }

            if !items.isEmpty {
                Group {
                    if mode == .grid {
                        gridBody
                    } else {
                        listBody
                    }
                }
                .animation(.easeOut(duration: 0.2), value: mode)
            }

            if !selectionMode && !isSearching, removedCount > 0 {
                HStack(spacing: 4) {
                    Text(copy.onComputerOnlyFooter(removedCount))
                        .foregroundStyle(.secondary)
                    Text("·")
                        .foregroundStyle(.secondary)
                    Button(copy.viewAction, action: onOpenRemoved)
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

    private var gridBody: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: layout.gridSpacing),
            count: layout.gridColumns
        )

        return LazyVGrid(columns: columns, spacing: layout.isCompactOuter ? 14 : 18) {
            ForEach(items) { item in
                CardFrameActionButton { frame in
                    onTapItem(item, frame)
                } label: {
                    LibraryPosterCardView(
                        item: item,
                        progress: engine.progress(for: item.videoId),
                        engine: engine,
                        theme: theme,
                        copy: copy
                    )
                    .overlay(alignment: .topTrailing) {
                        if selectionMode {
                            LibrarySelectionBadge(
                                selected: selectedIds.contains(item.videoId),
                                theme: theme
                            )
                            .padding(8)
                        }
                    }
                }
                .contextMenu {
                    if !selectionMode {
                        itemContextMenu(for: item)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var listBody: some View {
        if layout.listColumns >= 2 {
            let columns = Array(
                repeating: GridItem(.flexible(), spacing: layout.gridSpacing),
                count: layout.listColumns
            )
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(items) { item in
                    listRowButton(for: item)
                        .background(theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(theme.line.opacity(theme.isDark ? 0.6 : 0.4), lineWidth: 0.5)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        } else {
            LazyVStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    listRowButton(for: item)

                    if index < items.count - 1 {
                        Divider()
                            .padding(.leading, selectionMode ? 168 : 136)
                    }
                }
            }
            .background(theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func listRowButton(for item: MirrorItemView) -> some View {
        CardFrameActionButton { frame in
            onTapItem(item, frame)
        } label: {
            HStack(spacing: 0) {
                if selectionMode {
                    LibrarySelectionBadge(
                        selected: selectedIds.contains(item.videoId),
                        theme: theme
                    )
                    .padding(.leading, 12)
                }
                LibraryItemRow(
                    item: item,
                    progress: engine.progress(for: item.videoId),
                    engine: engine,
                    theme: theme,
                    copy: copy
                )
            }
        }
        .contextMenu {
            if !selectionMode {
                itemContextMenu(for: item)
            }
        }
    }

    @ViewBuilder
    private func itemContextMenu(for item: MirrorItemView) -> some View {
        if item.status != .ready {
            Button {
                onTapItem(item, nil)
            } label: {
                Label(copy.prioritizeSync, systemImage: "arrow.up.circle")
            }
        }
        Button(role: .destructive) {
            onDeleteItem(item)
        } label: {
            Label(engine.isInGroup ? copy.removeDownload : copy.delete, systemImage: "trash")
        }
        if engine.isInGroup {
            Button(role: .destructive) {
                onDeleteFromGroup(item)
            } label: {
                Label(copy.deleteFromGroup, systemImage: "trash.slash")
            }
        }
    }
}

/// Captures a card's global screen frame on tap without emitting preference updates during scroll.
struct CardFrameActionButton<Label: View>: View {
    let action: (CGRect?) -> Void
    @ViewBuilder let label: () -> Label

    @State private var latestFrame: CGRect = .zero

    var body: some View {
        Button {
            action(latestFrame.isEmpty ? nil : latestFrame)
        } label: {
            label()
                .background {
                    GeometryReader { geo in
                        let frame = geo.frame(in: .global)
                        Color.clear
                            .onAppear { latestFrame = frame }
                            .onChange(of: frame) { _, newFrame in latestFrame = newFrame }
                    }
                }
        }
        .buttonStyle(.plain)
    }
}
