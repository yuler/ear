import AppKit
import SwiftUI

/// Library header, paired Mirror device switcher, Mirror device status panel, and floating batch bar.
/// Matches `desktop/views/LibraryHeader.tsx` and `desktop/views/LibraryBatchBar.tsx` 1:1.
struct LibraryHeaderView: View {
    @Environment(\.colorScheme) private var colorScheme

    let visibleCount: Int
    let totalCount: Int
    let isSearching: Bool
    let canSelect: Bool
    let pairedDevices: [MirrorDevice]
    @Binding var activeSourceId: String
    @Binding var selectionMode: Bool
    let allVisibleSelected: Bool
    let folderURL: URL

    let onToggleSelectionMode: () -> Void
    let onToggleSelectAll: () -> Void

    @State private var folderHovered = false
    @State private var selectToggleHovered = false
    @State private var selectAllHovered = false

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        let displayPath = (folderURL.path as NSString).abbreviatingWithTildeInPath
        let diskSummary = Self.diskSpaceSummary(for: folderURL)
        let isLocal = activeSourceId == "local"

        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                // Title + plain mono count (matching Desktop `text-sm font-semibold` + `font-mono text-xs text-dim`)
                HStack(spacing: 6) {
                    Text(L("sidebar.library"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.foreground)

                    Text(isSearching ? "\(visibleCount) / \(totalCount)" : "\(totalCount)")
                        .font(.system(size: 12, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(theme.dim)
                }

                if !pairedDevices.isEmpty {
                    deviceSegmentedSwitcher(theme: theme)
                }

                // Multi-select toggle sits right beside Library + count (left-aligned, matching Desktop)
                if isLocal && (canSelect || selectionMode) {
                    Button(action: onToggleSelectionMode) {
                        HStack(spacing: 4) {
                            EarIcon(.listChecks, size: 12)
                                .foregroundStyle(selectionMode ? theme.brand : theme.muted)
                            KeycapBadge("X", highlighted: selectionMode)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(
                                    selectionMode
                                        ? theme.brandSoft
                                        : (selectToggleHovered ? theme.well : theme.well.opacity(0.5))
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(
                                    selectionMode ? theme.brand.opacity(0.5) : theme.line.opacity(0.8),
                                    lineWidth: 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .onHover { selectToggleHovered = $0 }
                    .help(selectionMode ? L("library.exit_select_mode") : L("library.batch_toggle_hint"))
                }

                if isLocal && selectionMode {
                    Button(action: onToggleSelectAll) {
                        HStack(spacing: 6) {
                            Text(allVisibleSelected ? L("library.deselect_all") : L("library.select_all"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(allVisibleSelected ? theme.brand : theme.foreground)
                            KeycapBadge("A", highlighted: allVisibleSelected)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(
                                    allVisibleSelected
                                        ? theme.brandSoft
                                        : (selectAllHovered ? theme.well : theme.well.opacity(0.5))
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(
                                    allVisibleSelected ? theme.brand.opacity(0.5) : theme.line.opacity(0.8),
                                    lineWidth: 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .onHover { selectAllHovered = $0 }
                }

                Spacer(minLength: 0)
            }

            // Compact download folder + remaining disk space tightly below (`~/Downloads · 8.2 GB free / 228 GB`)
            if isLocal {
                HStack(spacing: 6) {
                    Button {
                        NSWorkspace.shared.open(folderURL)
                    } label: {
                        HStack(spacing: 6) {
                            EarIcon(.folder, size: 11)
                                .foregroundStyle(theme.dim)
                            Text(displayPath)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(theme.dim)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(folderHovered ? theme.well.opacity(0.7) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, -4)
                    .onHover { folderHovered = $0 }
                    .help(folderURL.path)

                    if let diskSummary {
                        Text("·")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.dim.opacity(0.6))
                        Text(diskSummary)
                            .font(.system(size: 11, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(theme.dim)
                    }
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private func deviceSegmentedSwitcher(theme: EarTheme) -> some View {
        HStack(spacing: 4) {
            sourcePill(id: "local", title: L("library.source.local"), online: nil, theme: theme)
            ForEach(pairedDevices) { device in
                sourcePill(id: device.id, title: device.name, online: device.online, theme: theme)
            }
        }
        .padding(2)
        .background(theme.well.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.line.opacity(0.8), lineWidth: 1))
    }

    private func sourcePill(id: String, title: String, online: Bool?, theme: EarTheme) -> some View {
        let isOn = activeSourceId == id
        return Button {
            activeSourceId = id
            if id != "local" {
                selectionMode = false
            }
        } label: {
            HStack(spacing: 6) {
                if let online {
                    Circle()
                        .fill(online ? theme.ready : theme.dim.opacity(0.6))
                        .frame(width: 6, height: 6)
                }
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .foregroundStyle(isOn ? theme.foreground : theme.muted)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isOn ? theme.ground : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }

    static func formatDiskSpaceSummary(availableBytes: Int64, totalBytes: Int64) -> String? {
        guard totalBytes > 0 else { return nil }
        let avail = MediaFormatters.formatBytes(availableBytes)
        let total = MediaFormatters.formatBytes(totalBytes)
        return L("library.disk_space_summary", avail, total)
    }

    private static func diskSpaceSummary(for folderURL: URL) -> String? {
        let probePath = FileManager.default.fileExists(atPath: folderURL.path)
            ? folderURL.path
            : NSHomeDirectory()
        guard let attrs = try? FileManager.default.attributesOfFileSystem(forPath: probePath),
              let free = (attrs[.systemFreeSize] as? NSNumber)?.int64Value,
              let total = (attrs[.systemSize] as? NSNumber)?.int64Value else {
            return nil
        }
        return formatDiskSpaceSummary(availableBytes: free, totalBytes: total)
    }
}

struct LibraryMirrorDevicePanel: View {
    @Environment(\.colorScheme) private var colorScheme
    let device: MirrorDevice

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        HStack(spacing: 10) {
            Image(systemName: "iphone")
                .font(.title2)
                .foregroundStyle(theme.brand)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(device.name)
                        .font(.headline)
                        .foregroundStyle(theme.foreground)
                    Circle()
                        .fill(device.online ? theme.ready : theme.dim)
                        .frame(width: 7, height: 7)
                    Text(device.online
                        ? L("mirror.device.online")
                        : L("mirror.device.offline"))
                        .font(.caption)
                        .foregroundStyle(device.online ? theme.ready : theme.muted)
                }
                Text("\(device.syncedCount) / \(device.totalCount) \(L("mirror.device.synced_suffix"))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(theme.muted)
            }

            Spacer()
        }
        .padding(16)
        .background(theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
    }
}

/// Floating bottom-fixed capsule toolbar shown when Library multi-select mode is active.
/// Matches `desktop/views/LibraryBatchBar.tsx` 1:1.
struct LibraryBatchBar: View {
    @Environment(\.colorScheme) private var colorScheme
    let selectedCount: Int
    let isRefetching: Bool
    let onOpenFolder: () -> Void
    let onRefetchSubtitles: () -> Void
    let onDelete: () -> Void
    let onExit: () -> Void

    @State private var openFolderHovered = false
    @State private var refetchHovered = false
    @State private var exitHovered = false

    private var hasSelection: Bool { selectedCount > 0 }
    private var canOpenFolder: Bool { selectedCount == 1 }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        HStack(spacing: 4) {
            // Selected count badge + label
            HStack(spacing: 6) {
                Text("\(selectedCount)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .frame(minWidth: 22)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.brand, in: Capsule())

                Text(L("library.selected_suffix"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.foreground)
            }
            .padding(.leading, 6)
            .padding(.trailing, 4)

            Rectangle()
                .fill(theme.line)
                .frame(width: 1, height: 16)
                .padding(.horizontal, 4)

            // Open folder [O] (enabled only when exactly 1 item is selected, matching Desktop)
            Button(action: onOpenFolder) {
                HStack(spacing: 6) {
                    EarIcon(.folder, size: 13)
                        .foregroundStyle(theme.muted)
                    Text(L("action.open_folder"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(canOpenFolder ? theme.foreground : theme.muted)
                    toolbarKeycap("O", tone: .neutral, theme: theme)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(canOpenFolder && openFolderHovered ? theme.well : Color.clear)
                )
            }
            .buttonStyle(.plain)
            .opacity(canOpenFolder ? 1 : 0.4)
            .disabled(!canOpenFolder)
            .onHover { openFolderHovered = $0 }

            // Refetch subtitles
            Button(action: onRefetchSubtitles) {
                HStack(spacing: 6) {
                    if isRefetching {
                        ProgressView().controlSize(.mini)
                    } else {
                        EarIcon(.subtitles, size: 13)
                            .foregroundStyle(theme.muted)
                    }
                    Text(isRefetching ? L("action.refetching_subtitles") : L("action.refetch_subtitles"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(hasSelection ? theme.foreground : theme.muted)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(hasSelection && !isRefetching && refetchHovered ? theme.well : Color.clear)
                )
            }
            .buttonStyle(.plain)
            .opacity(hasSelection && !isRefetching ? 1 : 0.4)
            .disabled(!hasSelection || isRefetching)
            .onHover { refetchHovered = $0 }

            // Delete [⌫]
            Button(action: onDelete) {
                HStack(spacing: 6) {
                    EarIcon(.trash, size: 13)
                        .foregroundStyle(hasSelection ? theme.danger : theme.muted)
                    Text(L("action.delete"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(hasSelection ? theme.danger : theme.muted)
                    toolbarKeycap("⌫", tone: hasSelection ? .danger : .neutral, theme: theme)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(hasSelection ? theme.dangerSoft : Color.clear)
                )
            }
            .buttonStyle(.plain)
            .opacity(hasSelection ? 1 : 0.4)
            .disabled(!hasSelection)

            Rectangle()
                .fill(theme.line)
                .frame(width: 1, height: 16)
                .padding(.horizontal, 2)

            // Exit [Esc]
            Button(action: onExit) {
                HStack(spacing: 4) {
                    EarIcon(.x, size: 13)
                        .foregroundStyle(theme.muted)
                    toolbarKeycap("Esc", tone: .neutral, theme: theme)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(exitHovered ? theme.well : Color.clear)
                )
            }
            .buttonStyle(.plain)
            .onHover { exitHovered = $0 }
            .help(L("library.exit_select_mode"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(theme.popover, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 22, y: 10)
    }

    private enum KeycapTone { case neutral, danger }

    private func toolbarKeycap(_ label: String, tone: KeycapTone, theme: EarTheme) -> some View {
        Text(label)
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(tone == .danger ? theme.danger : theme.dim)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(tone == .danger ? theme.danger.opacity(0.1) : theme.well.opacity(0.7))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(tone == .danger ? theme.danger.opacity(0.35) : theme.line.opacity(0.8), lineWidth: 1)
            )
    }
}
