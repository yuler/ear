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

/// 16:9 poster card matching `09-desktop` Library grid cards.
struct LibraryGridCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: LibraryEntry
    let posterURL: URL?
    let selectionMode: Bool
    let isSelected: Bool

    @State private var isHovered = false

    private var badgeText: String? {
        let isAudio = (entry.videoPath?.isEmpty ?? true) && !(entry.audioPath?.isEmpty ?? true)
        if isAudio { return "Audio" }
        if let primary = entry.subtitleLabel, !primary.isEmpty {
            if let secondary = entry.secondarySubtitleLabel, !secondary.isEmpty {
                return "\(primary) · \(secondary)"
            }
            return primary
        }
        return entry.quality
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                PosterThumbnailView(url: posterURL, cornerRadius: 10)

                // Top row: selection checkbox (left) + subtitle/audio badge (right)
                VStack {
                    HStack(alignment: .top) {
                        if selectionMode {
                            ZStack {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isSelected ? theme.brand : Color.black.opacity(0.55))
                                    .frame(width: 20, height: 20)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(isSelected ? theme.brand : Color.white.opacity(0.65), lineWidth: 1.5)
                                    )
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            }
                        }

                        Spacer(minLength: 0)

                        if let badge = badgeText, !badge.isEmpty {
                            Text(badge)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 0)

                    HStack {
                        Spacer(minLength: 0)
                        if let duration = entry.formattedDuration {
                            Text(duration)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                    }
                }
                .padding(7)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected
                            ? theme.brand
                            : (isHovered ? theme.brand.opacity(0.55) : theme.line),
                        lineWidth: isSelected ? 2 : 1
                    )
            )

            VStack(alignment: .leading, spacing: 2.5) {
                Text(entry.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.foreground)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 5) {
                    Text(entry.site)
                    if let size = entry.formattedSize {
                        Text("·")
                        Text(size)
                    }
                    if let quality = entry.quality, !quality.isEmpty {
                        Text("·")
                        Text(quality)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(theme.muted)
                .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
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
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.foreground)
                        .lineLimit(1)
                    Spacer()
                    Text(task.qualityLabel)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(theme.muted)
                }

                if task.stage == .error {
                    Text(task.errorMessage ?? String(localized: "download.stage.error"))
                        .font(.caption)
                        .foregroundStyle(theme.danger)
                        .lineLimit(2)
                } else {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(theme.line)
                            Capsule()
                                .fill(theme.brand)
                                .frame(width: max(4, geo.size.width * CGFloat(min(max(task.percent, 0), 100) / 100.0)))
                        }
                    }
                    .frame(height: 4)

                    HStack(spacing: 8) {
                        Text(stageLabel)
                            .font(.caption2)
                            .foregroundStyle(theme.muted)

                        Text(String(format: "%.0f%%", task.percent))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(theme.muted)

                        if task.speedBps > 0 {
                            Text(MediaFormatters.formatSpeed(bps: task.speedBps))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(theme.muted)
                        }

                        if let eta = task.etaSeconds, eta > 0 {
                            Text("ETA \(MediaFormatters.formatETA(seconds: eta))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(theme.muted)
                        }
                    }
                }
            }

            HStack(spacing: 6) {
                if task.stage == .error {
                    Button(String(localized: "action.retry"), action: onRetry)
                        .buttonStyle(.borderedProminent)
                        .tint(theme.brand)
                        .controlSize(.small)
                    Button(role: .cancel, action: onDismiss) {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .help(String(localized: "action.dismiss"))
                } else {
                    Button(action: onCancel) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(theme.muted)
                    }
                    .buttonStyle(.borderless)
                    .help(String(localized: "action.cancel"))
                }
            }
        }
        .padding(10)
        .background(theme.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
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
