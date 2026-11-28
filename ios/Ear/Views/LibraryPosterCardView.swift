import SwiftUI
import UIKit

struct LibraryPosterCardView: View {
    let item: MirrorItemView
    let engine: MirrorEngine
    let theme: EarTheme
    let copy: AppCopy

    @State private var localThumbnail: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            posterMedia

            VStack(alignment: .leading, spacing: 6) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)

                HStack(spacing: 6) {
                    statusPill
                    if let sourceLabel {
                        Text(sourceLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(formatBytes(item.sizeBytes))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(12)
        }
        .background(theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(theme.line, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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

                    if item.isAudioOnly {
                        HStack(spacing: 4) {
                            Image(systemName: "headphones")
                                .font(.caption2.weight(.semibold))
                            Text("Audio")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.white.opacity(0.95))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.65), in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(8)
                    }

                    if let durationMs = item.durationMs, durationMs > 0 {
                        Text(CaptionSegmentation.formatTime(durationMs))
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .padding(8)
                    }

                    if item.status == .syncing {
                        GeometryReader { geo in
                            VStack {
                                Spacer()
                                Rectangle()
                                    .fill(theme.brand)
                                    .frame(width: geo.size.width * max(0.05, item.progress), height: 3.5)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }
            .clipped()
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
                default:
                    placeholderArt
                }
            }
        } else {
            placeholderArt
        }
    }

    private var placeholderArt: some View {
        ZStack {
            Color(.secondarySystemFill)
            Image(systemName: item.isAudioOnly ? "music.note" : "play.rectangle.fill")
                .font(.title2)
                .foregroundStyle(.secondary)
        }
    }

    private var sourceLabel: String? {
        let names = item.sources.map(\.shortName)
        if !names.isEmpty { return names.joined(separator: " · ") }
        return item.fallbackSourceShortName
    }

    @ViewBuilder
    private var statusPill: some View {
        switch item.status {
        case .ready:
            Label(copy.statusOfflineReady, systemImage: "checkmark.circle.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.green)
        case .syncing:
            Text(copy.statusSyncing(Int((item.progress * 100).rounded())))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(theme.brand)
                .monospacedDigit()
        case .queued:
            Text(item.priority ? copy.statusPriority : copy.statusQueued)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(item.priority ? theme.brand : .secondary)
        case .away:
            Text(copy.statusAway(item.sources.first?.shortName ?? ""))
                .font(.caption2.weight(.medium))
                .foregroundStyle(.orange)
        case .removed:
            EmptyView()
        }
    }
}
