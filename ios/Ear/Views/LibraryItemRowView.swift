import SwiftUI
import UIKit

struct LibraryProgressPill: View {
    let status: MirrorItemStatus
    let progress: StudyProgressSummary?
    let theme: EarTheme
    let copy: AppCopy

    var body: some View {
        let style = resolvedStyle
        Text(style.text)
            .font(.system(size: 11, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(style.foreground)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(style.background, in: Capsule())
    }

    private var resolvedStyle: (text: String, foreground: Color, background: Color) {
        if status == .away {
            return (copy.pillOffline, theme.amber, theme.amberSoft)
        }
        if let progress, progress.isCompleted {
            return (copy.pillCompleted, .secondary, theme.well)
        }
        if let progress, progress.watchedFraction > 0 {
            let pct = max(1, Int((progress.watchedFraction * 100).rounded()))
            return (copy.pillWatched(pct), theme.brand, theme.brandSoft)
        }
        return (copy.pillNew, theme.ready, theme.readySoft)
    }
}

struct LibraryItemRow: View {
    let item: MirrorItemView
    let progress: StudyProgressSummary?
    let engine: MirrorEngine
    let theme: EarTheme
    let copy: AppCopy

    @State private var localThumbnail: UIImage?

    private var watched: Double {
        progress?.watchedFraction ?? 0
    }

    private var showProgressBar: Bool {
        item.status == .ready && watched > 0 && !(progress?.isCompleted ?? false)
    }

    var body: some View {
        HStack(spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 5) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 6) {
                    LibraryProgressPill(
                        status: item.status,
                        progress: progress,
                        theme: theme,
                        copy: copy
                    )
                    if let durationMs = item.durationMs, durationMs > 0 {
                        Text(CaptionSegmentation.formatTime(durationMs))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 4)
                    Text(formatBytes(item.sizeBytes))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private var thumbnail: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let localThumbnail {
                    Image(uiImage: localThumbnail)
                        .resizable()
                        .scaledToFill()
                } else if let url = URL(string: item.thumbnailUrl), !item.thumbnailUrl.isEmpty {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        case .empty:
                            LibraryThumbnailPlaceholder(
                                theme: theme,
                                isAudioOnly: item.isAudioOnly,
                                isLoading: true,
                                iconSize: .body
                            )
                        default:
                            LibraryThumbnailPlaceholder(
                                theme: theme,
                                isAudioOnly: item.isAudioOnly,
                                iconSize: .body
                            )
                        }
                    }
                } else if item.thumbnailFileName != nil, localThumbnail == nil {
                    LibraryThumbnailPlaceholder(
                        theme: theme,
                        isAudioOnly: item.isAudioOnly,
                        isLoading: true,
                        iconSize: .body
                    )
                } else {
                    LibraryThumbnailPlaceholder(
                        theme: theme,
                        isAudioOnly: item.isAudioOnly,
                        iconSize: .body
                    )
                }
            }
            .frame(width: 112, height: 63)
            .saturation(item.status == .away ? 0 : 1)
            .brightness(item.status == .away ? -0.1 : 0)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .task(id: "\(item.videoId)-\(item.thumbnailFileName ?? "")") {
                guard item.thumbnailFileName != nil,
                      let url = await engine.thumbnailURL(for: item),
                      let data = try? Data(contentsOf: url),
                      let uiImage = UIImage(data: data) else {
                    localThumbnail = nil
                    return
                }
                localThumbnail = uiImage
            }

            if let durationMs = item.durationMs, durationMs > 0 {
                Text(CaptionSegmentation.formatTime(durationMs))
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .padding(4)
            }

            if showProgressBar {
                GeometryReader { geo in
                    VStack {
                        Spacer()
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(Color.white.opacity(0.3))
                            Rectangle()
                                .fill(theme.brand)
                                .frame(width: geo.size.width * min(1, max(0.02, watched)))
                        }
                        .frame(height: 3)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .frame(width: 112, height: 63)
    }
}

func formatBytes(_ bytes: Int64) -> String {
    guard bytes > 0 else { return "0 MB" }
    let mb = Double(bytes) / (1024 * 1024)
    if mb >= 1024 {
        return String(format: "%.1f GB", mb / 1024)
    }
    if mb >= 1 {
        return String(format: "%.0f MB", mb)
    }
    return String(format: "%.0f KB", max(1, Double(bytes) / 1024))
}
