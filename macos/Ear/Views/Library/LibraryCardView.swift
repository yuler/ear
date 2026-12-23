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
    var isKeyboardFocused: Bool = false
    var mergePhase: CardMergePhase? = nil
    var heroNamespace: Namespace.ID? = nil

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
        let isLandingGlow = mergePhase == .landing
        let isHiddenForFlight = mergePhase == .flying

        VStack(alignment: .leading, spacing: 7) {
            ZStack {
                PosterThumbnailView(url: posterURL, cornerRadius: 10)
                    .opacity(isHiddenForFlight ? 0 : 1)
                    .modifier(OptionalHeroGeometry(id: "hero-\(entry.videoId)", namespace: heroNamespace))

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
                                    EarIcon(.check, size: 11)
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
                .opacity(isHiddenForFlight ? 0 : 1)
            }
            .background(
                GeometryReader { geo in
                    Color.clear.preference(
                        key: MergeAnchorPreferenceKey.self,
                        value: ["card:\(entry.videoId)": geo.frame(in: .named("ear.library.stage"))]
                    )
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected || isLandingGlow || isKeyboardFocused
                            ? theme.brand
                            : (isHovered ? theme.brand.opacity(0.55) : theme.line),
                        lineWidth: (isSelected || isLandingGlow || isKeyboardFocused) ? 2 : 1
                    )
            )
            .shadow(
                color: isLandingGlow ? theme.brand.opacity(0.35) : .clear,
                radius: isLandingGlow ? 14 : 0
            )
            .animation(.easeOut(duration: 0.3), value: isLandingGlow)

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

private struct OptionalHeroGeometry: ViewModifier {
    let id: String
    let namespace: Namespace.ID?

    func body(content: Content) -> some View {
        if let namespace {
            content.matchedGeometryEffect(id: id, in: namespace)
        } else {
            content
        }
    }
}

/// Active download row matching `desktop/ui/ActiveDownloadRow.tsx`:
/// 160x90 grayscale->color progressive thumbnail reveal with glowing frontier cut line,
/// ambient progress wash, live size/speed/ETA telemetry, and circular pause/resume/cancel controls.
struct DownloadTaskRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let task: DownloadTaskItem
    let onPause: () -> Void
    let onResume: () -> Void
    let onCancel: () -> Void
    let onRetry: () -> Void
    let onDismiss: () -> Void

    @State private var isHovered = false

    private var clampedFraction: CGFloat {
        CGFloat(min(max(task.percent, 0), 100) / 100.0)
    }

    private var isPaused: Bool { task.stage == .paused }
    private var isError: Bool { task.stage == .error }
    private var isDone: Bool { task.stage == .done }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        ZStack(alignment: .leading) {
            // Subtle ambient progress wash behind the horizontal card
            GeometryReader { geo in
                Rectangle()
                    .fill(isError ? theme.danger.opacity(0.06) : theme.brand.opacity(0.06))
                    .frame(width: geo.size.width * clampedFraction)
                    .animation(.linear(duration: 0.15), value: clampedFraction)
            }

            HStack(spacing: 14) {
                // 160x90 progressive grayscale->color reveal thumbnail with glowing frontier line
                progressiveThumbnail(theme: theme)
                    .frame(width: 160, height: 90)
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(
                                key: MergeAnchorPreferenceKey.self,
                                value: ["dl:\(task.videoId)": geo.frame(in: .named("ear.library.stage"))]
                            )
                        }
                    )

                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        Text(task.title)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(theme.foreground)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Text(task.qualityLabel)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(theme.muted)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.well, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }

                    if isError {
                        Text(task.errorMessage ?? L("download.stage.error"))
                            .font(.caption)
                            .foregroundStyle(theme.danger)
                            .lineLimit(2)
                    } else {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(theme.line)
                                Capsule()
                                    .fill(isPaused ? theme.brand.opacity(0.6) : theme.brand)
                                    .frame(width: max(4, geo.size.width * clampedFraction))
                                    .animation(.linear(duration: 0.15), value: clampedFraction)
                            }
                        }
                        .frame(height: 5)

                        HStack(spacing: 8) {
                            Text(String(format: "%.0f%%", task.percent))
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(isPaused ? theme.muted : theme.brand)

                            if task.totalBytes > 0 {
                                Text("\(MediaFormatters.formatBytes(task.downloadedBytes)) / \(MediaFormatters.formatBytes(task.totalBytes))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(theme.muted)
                            }

                            if !isPaused && !isDone && task.speedBps > 0 {
                                Text("·")
                                    .foregroundStyle(theme.dim)
                                Text(MediaFormatters.formatSpeed(bps: task.speedBps))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(theme.muted)
                            }

                            if !isPaused && !isDone, let eta = task.etaSeconds, eta > 0 {
                                Text("·")
                                    .foregroundStyle(theme.dim)
                                Text(MediaFormatters.formatETA(seconds: eta))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(theme.muted)
                            }

                            if !stageLabel.isEmpty {
                                Text("·")
                                    .foregroundStyle(theme.dim)
                                Text(stageLabel)
                                    .font(.caption)
                                    .foregroundStyle(theme.muted)
                            }
                        }
                    }
                }

                // Circular Pause / Resume / Retry / Cancel controls
                HStack(spacing: 6) {
                    if isError {
                        Button(L("action.retry"), action: onRetry)
                            .buttonStyle(.borderedProminent)
                            .tint(theme.brand)
                            .controlSize(.small)
                        circleButton(icon: .x, help: L("action.dismiss"), theme: theme, action: onDismiss)
                    } else if isDone {
                        EarIcon(.check, size: 14)
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(theme.brand))
                    } else {
                        if isPaused {
                            circleButton(icon: .play, help: L("action.resume"), tint: theme.brand, theme: theme, action: onResume)
                        } else {
                            circleButton(icon: .pause, help: L("action.pause"), theme: theme, action: onPause)
                        }
                        circleButton(icon: .x, help: L("action.cancel"), theme: theme, action: onCancel)
                    }
                }
            }
            .padding(12)
        }
        .background(theme.popover, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isError
                        ? theme.danger.opacity(0.55)
                        : (isDone ? theme.brand.opacity(0.6) : (isHovered ? theme.brand.opacity(0.5) : theme.line)),
                    lineWidth: 1
                )
        )
        .onHover { isHovered = $0 }
    }

    private func progressiveThumbnail(theme: EarTheme) -> some View {
        GeometryReader { geo in
            let revealW = geo.size.width * clampedFraction
            ZStack(alignment: .leading) {
                // Base grayscale dimmed layer (unloaded region)
                PosterThumbnailView(url: URL(string: task.thumbnailUrl), cornerRadius: 8)
                    .saturation(0)
                    .opacity(0.42)

                // Full-color revealed layer clipped to progress width
                PosterThumbnailView(url: URL(string: task.thumbnailUrl), cornerRadius: 8)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: revealW)
                    }

                // Glowing frontier cut line at progress edge
                if clampedFraction > 0.01 && clampedFraction < 0.995 && !isError {
                    Rectangle()
                        .fill(theme.brand)
                        .frame(width: 2)
                        .shadow(color: theme.brand.opacity(0.9), radius: 5, x: 0, y: 0)
                        .offset(x: max(0, revealW - 1))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func circleButton(
        icon: EarIconName,
        help: String,
        tint: Color? = nil,
        theme: EarTheme,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            EarIcon(icon, size: 13)
                .foregroundStyle(tint ?? theme.muted)
                .frame(width: 28, height: 28)
                .background(Circle().fill(theme.well))
                .overlay(Circle().strokeBorder(theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var stageLabel: String {
        switch task.stage {
        case .starting: return L("download.stage.starting")
        case .downloading: return ""
        case .paused: return L("download.paused")
        case .merging: return L("download.stage.merging")
        case .done: return L("download.stage.done")
        case .error: return L("download.stage.error")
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
