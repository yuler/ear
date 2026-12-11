import SwiftUI
import UIKit

struct LibraryPosterCardView: View {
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
        VStack(alignment: .leading, spacing: 6) {
            posterMedia

            Text(item.title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)

            HStack(spacing: 6) {
                LibraryProgressPill(
                    status: item.status,
                    progress: progress,
                    theme: theme,
                    copy: copy
                )
                Spacer(minLength: 4)
                Text(formatBytes(item.sizeBytes))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .hoverEffect(.highlight)
    }

    private var posterMedia: some View {
        Color.clear
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                ZStack(alignment: .bottomTrailing) {
                    thumbnailImage
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .saturation(item.status == .away ? 0 : 1)
                        .brightness(item.status == .away ? -0.1 : 0)

                    if item.isAudioOnly {
                        HStack(spacing: 4) {
                            Image(systemName: "headphones")
                                .font(.caption2.weight(.semibold))
                            Text(copy.audioBadge)
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.white.opacity(0.95))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.65), in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(6)
                    }

                    if let durationMs = item.durationMs, durationMs > 0 {
                        Text(CaptionPlayback.formatTime(durationMs))
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .padding(5)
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
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .task(id: "\(item.videoId)-\(item.thumbnailFileName ?? "")") {
                guard item.thumbnailFileName != nil,
                      let url = await engine.thumbnailURL(for: item) else {
                    localThumbnail = nil
                    return
                }
                if let cached = ThumbnailImageCache.shared.cachedImage(for: url, maxPixelSize: 640) {
                    localThumbnail = cached
                    return
                }
                localThumbnail = await ThumbnailImageCache.shared.loadImage(from: url, maxPixelSize: 640)
            }
    }

    @ViewBuilder
    private var thumbnailImage: some View {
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
                        isLoading: true
                    )
                default:
                    LibraryThumbnailPlaceholder(
                        theme: theme,
                        isAudioOnly: item.isAudioOnly
                    )
                }
            }
        } else if item.thumbnailFileName != nil, localThumbnail == nil {
            LibraryThumbnailPlaceholder(
                theme: theme,
                isAudioOnly: item.isAudioOnly,
                isLoading: true
            )
        } else {
            LibraryThumbnailPlaceholder(
                theme: theme,
                isAudioOnly: item.isAudioOnly
            )
        }
    }
}
