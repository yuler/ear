import SwiftUI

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
            GeometryReader { geo in
                Rectangle()
                    .fill(isError ? theme.danger.opacity(0.06) : theme.brand.opacity(0.06))
                    .frame(width: geo.size.width * clampedFraction)
                    .animation(.linear(duration: 0.15), value: clampedFraction)
            }

            HStack(spacing: 14) {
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
                                Text("·").foregroundStyle(theme.dim)
                                Text(MediaFormatters.formatSpeed(bps: task.speedBps))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(theme.muted)
                            }

                            if !isPaused && !isDone, let eta = task.etaSeconds, eta > 0 {
                                Text("·").foregroundStyle(theme.dim)
                                Text(MediaFormatters.formatETA(seconds: eta))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(theme.muted)
                            }

                            if !stageLabel.isEmpty {
                                Text("·").foregroundStyle(theme.dim)
                                Text(stageLabel)
                                    .font(.caption)
                                    .foregroundStyle(theme.muted)
                            }
                        }
                    }
                }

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
                PosterThumbnailView(url: URL(string: task.thumbnailUrl), cornerRadius: 8)
                    .saturation(0)
                    .opacity(0.42)

                PosterThumbnailView(url: URL(string: task.thumbnailUrl), cornerRadius: 8)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: revealW)
                    }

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
