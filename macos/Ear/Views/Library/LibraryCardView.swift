import AppKit
import SwiftUI

struct PosterThumbnailView: View {
    let url: URL?
    let cornerRadius: CGFloat

    init(url: URL?, cornerRadius: CGFloat = 8) {
        self.url = url
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.14)
            if let url {
                if url.isFileURL, let nsImage = NSImage(contentsOf: url) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        default:
                            Image(systemName: "play.rectangle.fill")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Image(systemName: "play.rectangle.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fill)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

struct LibraryGridCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: LibraryEntry
    let posterURL: URL?
    let isSelected: Bool

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                PosterThumbnailView(url: posterURL, cornerRadius: 8)

                if let duration = entry.formattedDuration {
                    Text(duration)
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .padding(6)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 6) {
                    if let quality = entry.quality, !quality.isEmpty {
                        MetaBadge(text: quality, tint: theme.brand, background: theme.brandSoft)
                    }
                    if let subtitle = entry.subtitleLabel, !subtitle.isEmpty {
                        MetaBadge(
                            text: subtitle,
                            tint: entry.subtitleIsAuto == true ? theme.amber : theme.ready,
                            background: entry.subtitleIsAuto == true ? theme.amberSoft : theme.readySoft
                        )
                    }
                    Spacer(minLength: 0)
                    if let size = entry.formattedSize {
                        Text(size)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(10)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isSelected ? theme.brand : theme.line, lineWidth: isSelected ? 2 : 1)
        )
    }
}

struct LibraryListRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: LibraryEntry
    let posterURL: URL?
    let isSelected: Bool

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        HStack(spacing: 12) {
            PosterThumbnailView(url: posterURL, cornerRadius: 6)
                .frame(width: 96, height: 54)

            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)

                HStack(spacing: 8) {
                    if let duration = entry.formattedDuration {
                        Text(duration)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    if let quality = entry.quality, !quality.isEmpty {
                        MetaBadge(text: quality, tint: theme.brand, background: theme.brandSoft)
                    }
                    if let subtitle = entry.subtitleLabel, !subtitle.isEmpty {
                        MetaBadge(
                            text: subtitle,
                            tint: entry.subtitleIsAuto == true ? theme.amber : theme.ready,
                            background: entry.subtitleIsAuto == true ? theme.amberSoft : theme.readySoft
                        )
                    }
                    if let size = entry.formattedSize {
                        Text(size)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 0)

            StateIndicatorDot(state: entry.state, theme: theme)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(isSelected ? theme.brandSoft : theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? theme.brand : theme.line, lineWidth: 1)
        )
    }
}

struct DownloadTaskRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let task: DownloadTaskItem
    let onCancel: () -> Void
    let onRetry: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        HStack(spacing: 12) {
            PosterThumbnailView(url: URL(string: task.thumbnailUrl), cornerRadius: 6)
                .frame(width: 84, height: 47)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(task.title)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Text(task.qualityLabel)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                if task.stage == .error {
                    Text(task.errorMessage ?? String(localized: "download.stage.error"))
                        .font(.caption)
                        .foregroundStyle(theme.danger)
                        .lineLimit(2)
                } else {
                    ProgressView(value: min(max(task.percent, 0), 100), total: 100)
                        .progressViewStyle(.linear)
                        .tint(theme.brand)

                    HStack(spacing: 8) {
                        Text(stageLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)

                        Text(String(format: "%.0f%%", task.percent))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)

                        if task.speedBps > 0 {
                            Text(MediaFormatters.formatSpeed(bps: task.speedBps))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        if let eta = task.etaSeconds, eta > 0 {
                            Text("ETA \(MediaFormatters.formatETA(seconds: eta))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            HStack(spacing: 6) {
                if task.stage == .error {
                    Button(String(localized: "action.retry"), action: onRetry)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    Button(role: .cancel, action: onDismiss) {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .help(String(localized: "action.dismiss"))
                } else {
                    Button(action: onCancel) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help(String(localized: "action.cancel"))
                }
            }
        }
        .padding(10)
        .background(theme.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(task.stage == .error ? theme.danger.opacity(0.6) : theme.line, lineWidth: 1)
        )
    }

    private var stageLabel: String {
        switch task.stage {
        case .starting: return String(localized: "download.stage.starting")
        case .downloading: return String(localized: "download.stage.downloading")
        case .paused: return String(localized: "download.stage.paused")
        case .merging: return String(localized: "download.stage.merging")
        case .done: return String(localized: "download.stage.done")
        case .error: return String(localized: "download.stage.error")
        }
    }
}

struct MetaBadge: View {
    let text: String
    let tint: Color
    let background: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(background, in: Capsule())
            .lineLimit(1)
    }
}

private struct StateIndicatorDot: View {
    let state: LibraryEntryState
    let theme: EarTheme

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .help(state.rawValue)
    }

    private var color: Color {
        switch state {
        case .ready: return theme.ready
        case .downloading: return theme.brand
        case .paused, .pending: return theme.amber
        case .error: return theme.danger
        }
    }
}
