import SwiftUI
import UIKit

struct LibraryItemRow: View {
    let item: MirrorItemView
    let engine: MirrorEngine
    let copy: AppCopy

    @State private var localThumbnail: UIImage?

    var body: some View {
        HStack(spacing: 12) {
            thumbnail
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)

                HStack(spacing: 6) {
                    statusPill
                    if let sourceLabel {
                        Text(sourceLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text(formatBytes(item.sizeBytes))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .padding(.vertical, 2)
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
                        default:
                            placeholderArt
                        }
                    }
                } else {
                    placeholderArt
                }
            }
            .frame(width: 96, height: 54)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 4))
                    .padding(4)
            }

            if item.status == .syncing {
                GeometryReader { geo in
                    VStack {
                        Spacer()
                        Rectangle()
                            .fill(Color.accentColor)
                            .frame(width: geo.size.width * max(0.05, item.progress), height: 3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .frame(width: 96, height: 54)
    }

    private var placeholderArt: some View {
        ZStack {
            Color(.secondarySystemFill)
            Image(systemName: item.isAudioOnly ? "music.note" : "play.rectangle.fill")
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
                .foregroundStyle(Color.accentColor)
                .monospacedDigit()
        case .queued:
            Text(item.priority ? copy.statusPriority : copy.statusQueued)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(item.priority ? Color.accentColor : .secondary)
        case .away:
            Text(copy.statusAway(item.sources.first?.shortName ?? ""))
                .font(.caption2.weight(.medium))
                .foregroundStyle(.orange)
        case .removed:
            EmptyView()
        }
    }
}

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
}
