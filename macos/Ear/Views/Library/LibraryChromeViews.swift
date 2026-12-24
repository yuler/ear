import AppKit
import SwiftUI

/// Library header, paired Mirror device switcher, Mirror device status panel, and floating batch bar.
/// Sibling helper views for `LibraryView.swift`.
struct LibraryHeaderView: View {
    @Environment(\.colorScheme) private var colorScheme

    let totalCount: Int
    let pairedDevices: [MirrorDevice]
    @Binding var activeSourceId: String
    @Binding var selectionMode: Bool
    let allVisibleSelected: Bool
    let folderURL: URL

    let onToggleSelectionMode: () -> Void
    let onToggleSelectAll: () -> Void
    let onFinishSelection: () -> Void

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        let displayPath = (folderURL.path as NSString).abbreviatingWithTildeInPath
        let diskSummary = Self.diskSpaceSummary(for: folderURL)
        let isLocal = activeSourceId == "local"

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(String(localized: "sidebar.library"))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.foreground)

                Text("\(totalCount)")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.muted)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(theme.well, in: Capsule())
                    .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))

                if !pairedDevices.isEmpty {
                    deviceSegmentedSwitcher(theme: theme)
                }

                Spacer(minLength: 0)

                if isLocal {
                    Button(action: onToggleSelectionMode) {
                        HStack(spacing: 5) {
                            EarIcon(.listChecks, size: 13)
                            KeycapBadge("X", highlighted: selectionMode)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .foregroundStyle(selectionMode ? theme.brand : theme.muted)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(selectionMode ? theme.brandSoft : theme.well)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(selectionMode ? theme.brand.opacity(0.5) : theme.line, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .help(L("library.batch_toggle_hint"))

                    if selectionMode {
                        Button(action: onToggleSelectAll) {
                            Text(allVisibleSelected
                                ? String(localized: "action.clear_selection")
                                : String(localized: "library.select_all"))
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .foregroundStyle(theme.foreground)
                                .background(theme.well, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(theme.line, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)

                        Button(action: onFinishSelection) {
                            Text(String(localized: "action.done"))
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .foregroundStyle(.white)
                                .background(theme.brand, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Compact download folder + disk space summary line
            HStack(spacing: 6) {
                Button {
                    NSWorkspace.shared.open(folderURL)
                } label: {
                    HStack(spacing: 4) {
                        EarIcon(.folder, size: 12)
                        Text(displayPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .foregroundStyle(theme.muted)
                }
                .buttonStyle(.plain)
                .help(L("action.reveal_in_finder"))

                if let diskSummary {
                    Text("·")
                        .foregroundStyle(theme.dim)
                    Text(diskSummary)
                        .foregroundStyle(theme.muted)
                        .monospacedDigit()
                }
            }
            .font(.system(size: 11.5))
        }
    }

    private func deviceSegmentedSwitcher(theme: EarTheme) -> some View {
        HStack(spacing: 2) {
            sourcePill(id: "local", title: String(localized: "library.source.local"), online: nil, theme: theme)
            ForEach(pairedDevices) { device in
                sourcePill(id: device.id, title: device.name, online: device.online, theme: theme)
            }
        }
        .padding(2)
        .background(theme.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
    }

    private func sourcePill(id: String, title: String, online: Bool?, theme: EarTheme) -> some View {
        let isOn = activeSourceId == id
        return Button {
            activeSourceId = id
            if id != "local" {
                selectionMode = false
            }
        } label: {
            HStack(spacing: 5) {
                if let online {
                    Circle()
                        .fill(online ? theme.ready : theme.dim)
                        .frame(width: 6, height: 6)
                }
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(isOn ? theme.foreground : theme.muted)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isOn ? theme.card : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isOn ? theme.line : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private static func diskSpaceSummary(for folderURL: URL) -> String? {
        let probePath = FileManager.default.fileExists(atPath: folderURL.path)
            ? folderURL.path
            : NSHomeDirectory()
        guard let attrs = try? FileManager.default.attributesOfFileSystem(forPath: probePath),
              let free = (attrs[.systemFreeSize] as? NSNumber)?.int64Value,
              let total = (attrs[.systemSize] as? NSNumber)?.int64Value,
              total > 0 else {
            return nil
        }
        return "\(MediaFormatters.formatBytes(free)) / \(MediaFormatters.formatBytes(total))"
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
                        ? String(localized: "mirror.device.online")
                        : String(localized: "mirror.device.offline"))
                        .font(.caption)
                        .foregroundStyle(device.online ? theme.ready : theme.muted)
                }
                Text("\(device.syncedCount) / \(device.totalCount) \(String(localized: "mirror.device.synced_suffix"))")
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

struct LibraryBatchBar: View {
    @Environment(\.colorScheme) private var colorScheme
    let selectedCount: Int
    let isRefetching: Bool
    let onOpenFolder: () -> Void
    let onRefetchSubtitles: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        HStack(spacing: 12) {
            Text("\(selectedCount) \(L("library.selected_suffix"))")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(theme.foreground)
                .monospacedDigit()

            Divider().frame(height: 16).overlay(theme.line)

            Button(action: onOpenFolder) {
                HStack(spacing: 5) {
                    EarIcon(.folder, size: 13)
                    Text(L("action.open_folder"))
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(selectedCount == 0 ? theme.dim : theme.foreground)
            }
            .buttonStyle(.plain)
            .disabled(selectedCount == 0)

            Button(action: onRefetchSubtitles) {
                HStack(spacing: 5) {
                    if isRefetching {
                        ProgressView().controlSize(.mini)
                    } else {
                        EarIcon(.subtitles, size: 13)
                    }
                    Text(isRefetching ? L("action.refetching_subtitles") : L("action.refetch_subtitles"))
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(selectedCount == 0 ? theme.dim : theme.brand)
            }
            .buttonStyle(.plain)
            .disabled(selectedCount == 0 || isRefetching)

            Button(action: onDelete) {
                HStack(spacing: 5) {
                    EarIcon(.trash, size: 13)
                    Text(L("action.delete"))
                        .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .foregroundStyle(selectedCount == 0 ? theme.dim : .white)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(selectedCount == 0 ? theme.well : theme.danger)
                )
            }
            .buttonStyle(.plain)
            .disabled(selectedCount == 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(theme.popover, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 18, y: 8)
    }
}
