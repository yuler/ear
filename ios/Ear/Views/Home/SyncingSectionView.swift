import SwiftUI
import UIKit

struct SyncingSectionView: View {
    let items: [MirrorItemView]
    let engine: MirrorEngine
    let columns: Int
    let bentoHeight: CGFloat?
    let theme: EarTheme
    let copy: AppCopy
    let onTapItem: (MirrorItemView) -> Void

    private var remainingBytes: Int64 {
        items.reduce(Int64(0)) { sum, item in
            sum + max(0, item.sizeBytes - item.downloadedBytes)
        }
    }

    private var sourceLabel: String? {
        items.first?.sources.first(where: \.online)?.name
            ?? items.first?.sources.first?.name
            ?? items.first?.fallbackSourceShortName
    }

    private var headerMeta: String {
        var parts = ["\(items.count)"]
        let speed = engine.transferBytesPerSecond
        if speed > 0 {
            parts.append(formatTransferSpeed(speed))
            let etaSec = max(1, Int((Double(remainingBytes) / speed).rounded()))
            parts.append(formatSyncEta(seconds: etaSec, copy: copy))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        if let bentoHeight {
            bentoBody(height: bentoHeight)
        } else {
            stackedBody
        }
    }

    private func bentoBody(height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader
                .padding(.horizontal, 2)

            ScrollView(.vertical, showsIndicators: items.count > 2) {
                VStack(spacing: 8) {
                    ForEach(items) { item in
                        Button {
                            onTapItem(item)
                        } label: {
                            ActiveSyncRowView(
                                item: item,
                                engine: engine,
                                compact: true,
                                theme: theme,
                                copy: copy
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .frame(height: height, alignment: .top)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(theme.line.opacity(theme.isDark ? 0.6 : 0.4), lineWidth: 0.5)
        )
    }

    private var stackedBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader
                .padding(.horizontal, 4)

            if columns >= 2 {
                let gridCols = Array(repeating: GridItem(.flexible(), spacing: 10), count: columns)
                LazyVGrid(columns: gridCols, spacing: 10) {
                    ForEach(items) { item in
                        Button {
                            onTapItem(item)
                        } label: {
                            ActiveSyncRowView(
                                item: item,
                                engine: engine,
                                compact: false,
                                theme: theme,
                                copy: copy
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    ForEach(items) { item in
                        Button {
                            onTapItem(item)
                        } label: {
                            ActiveSyncRowView(
                                item: item,
                                engine: engine,
                                compact: false,
                                theme: theme,
                                copy: copy
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var sectionHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(copy.syncingSectionTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)

            Text(headerMeta)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)

            Spacer(minLength: 4)

            if let sourceLabel, !sourceLabel.isEmpty {
                Text(sourceLabel)
                    .font(.caption)
                    .foregroundStyle(theme.dim)
                    .lineLimit(1)
            }
        }
    }
}

private struct ActiveSyncRowView: View {
    let item: MirrorItemView
    let engine: MirrorEngine
    let compact: Bool
    let theme: EarTheme
    let copy: AppCopy

    @State private var localThumbnail: UIImage?

    private var clampedProgress: Double {
        min(1, max(0, item.progress))
    }

    private var percent: Int {
        Int((clampedProgress * 100).rounded())
    }

    private var telemetryText: String {
        if item.status == .queued {
            return copy.syncQueuedMeta(formatBytes(item.sizeBytes))
        }
        var parts = ["\(formatBytes(item.downloadedBytes)) / \(formatBytes(item.sizeBytes))"]
        let speed = engine.transferBytesPerSecond
        if speed > 0 {
            parts.append(formatTransferSpeed(speed))
            let left = max(0, item.sizeBytes - item.downloadedBytes)
            let etaSec = max(1, Int((Double(left) / speed).rounded()))
            parts.append(formatSyncEta(seconds: etaSec, copy: copy))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: compact ? 10 : 12) {
            revealThumbnail
                .frame(width: compact ? 76 : 112, height: compact ? 43 : 63)
                .clipShape(RoundedRectangle(cornerRadius: compact ? 7 : 9, style: .continuous))

            VStack(alignment: .leading, spacing: compact ? 4 : 5) {
                Text(item.title)
                    .font((compact ? Font.footnote : Font.subheadline).weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(percent)%")
                        .font((compact ? Font.caption : Font.subheadline).weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(theme.brand)

                    Text(telemetryText)
                        .font(compact ? .caption2 : .caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(theme.well)
                        Capsule()
                            .fill(theme.brand)
                            .frame(width: geo.size.width * max(0.02, clampedProgress))
                            .animation(.linear(duration: 0.12), value: clampedProgress)
                    }
                }
                .frame(height: compact ? 4 : 5)
            }
        }
        .padding(compact ? 8 : 10)
        .background(compact ? theme.well.opacity(0.65) : theme.card, in: RoundedRectangle(cornerRadius: compact ? 11 : 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: compact ? 11 : 14, style: .continuous)
                .stroke(theme.line, lineWidth: compact ? 0.5 : 1)
        )
        .task(id: "\(item.videoId)-\(item.thumbnailFileName ?? "")") {
            guard item.thumbnailFileName != nil,
                  let url = await engine.thumbnailURL(for: item),
                  let data = try? Data(contentsOf: url),
                  let image = UIImage(data: data) else {
                localThumbnail = nil
                return
            }
            localThumbnail = image
        }
    }

    private var revealThumbnail: some View {
        ZStack {
            thumbnailArtwork
                .saturation(0)
                .brightness(-0.08)
                .contrast(1.05)

            thumbnailArtwork
                .mask(alignment: .leading) {
                    GeometryReader { geo in
                        Rectangle()
                            .frame(width: geo.size.width * clampedProgress)
                    }
                }

            if percent > 0 && percent < 100 {
                GeometryReader { geo in
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 2)
                        .shadow(color: .white, radius: 4)
                        .offset(x: geo.size.width * clampedProgress - 1)
                }
            }

            Circle()
                .fill(Color.black.opacity(0.55))
                .frame(width: compact ? 20 : 26, height: compact ? 20 : 26)
                .overlay {
                    if item.status == .queued {
                        Text("…")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                    } else {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(compact ? 0.55 : 0.68)
                    }
                }

            if !compact {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text("\(percent)%")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .padding(5)
                    }
                }
            }
        }
        .background(Color.black)
    }

    @ViewBuilder
    private var thumbnailArtwork: some View {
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
}

func formatTransferSpeed(_ bytesPerSecond: Double) -> String {
    let mb = bytesPerSecond / (1024 * 1024)
    if mb >= 1 {
        return String(format: "%.1f MB/s", mb)
    }
    let kb = max(1, bytesPerSecond / 1024)
    return String(format: "%.0f KB/s", kb)
}

func formatSyncEta(seconds: Int, copy: AppCopy) -> String {
    if seconds >= 60 {
        let mins = Int(ceil(Double(seconds) / 60.0))
        return copy.syncEtaMinutes(mins)
    }
    return copy.syncEtaSeconds(max(1, seconds))
}
