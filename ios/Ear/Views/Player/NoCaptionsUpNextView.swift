import SwiftUI

/// Shown in the studio pane when the active video has no offline captions:
/// displays current video metadata above a scrollable "Up Next" list of other ready videos.
struct NoCaptionsUpNextView: View {
    let item: MirrorItemView?
    let upNextItems: [MirrorItemView]
    let engine: MirrorEngine
    let bottomInset: CGFloat
    /// False when the video has captions but the transcript pane is turned off.
    var showsNoCaptionsNote: Bool = true
    let theme: EarTheme
    let copy: AppCopy
    let onSelectVideo: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let item {
                    videoInfoHeader(item)
                }

                upNextSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, max(20, bottomInset + 16))
        }
        .background(theme.ground)
    }

    private func videoInfoHeader(_ item: MirrorItemView) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.title)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                if let durationMs = item.durationMs, durationMs > 0 {
                    metaChip(icon: "clock", text: CaptionPlayback.formatTime(durationMs))
                }
                if let sourceName = item.sources.first?.shortName ?? item.fallbackSourceShortName,
                   !sourceName.isEmpty {
                    metaChip(icon: "laptopcomputer", text: sourceName)
                }
                if item.sizeBytes > 0 {
                    metaChip(icon: "internaldrive", text: formatBytes(item.sizeBytes))
                }
                Spacer(minLength: 0)
            }

            if showsNoCaptionsNote {
                HStack(spacing: 6) {
                    Image(systemName: "captions.bubble")
                        .font(.caption)
                    Text(copy.noCaptions)
                        .font(.caption)
                }
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(theme.line, lineWidth: 0.5)
        )
    }

    private func metaChip(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .medium))
            Text(text)
                .font(.caption.weight(.medium))
                .monospacedDigit()
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(theme.well, in: Capsule())
    }

    private var upNextSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(copy.upNextTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 2)

            if upNextItems.isEmpty {
                Text(copy.upNextEmpty)
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)
                    .padding(.vertical, 6)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(upNextItems.enumerated()), id: \.element.videoId) { idx, nextItem in
                        Button {
                            onSelectVideo(nextItem.videoId)
                        } label: {
                            LibraryItemRow(
                                item: nextItem,
                                progress: engine.progress(for: nextItem.videoId),
                                engine: engine,
                                theme: theme,
                                copy: copy
                            )
                        }
                        .buttonStyle(.plain)

                        if idx < upNextItems.count - 1 {
                            Divider()
                                .padding(.leading, 12)
                        }
                    }
                }
                .background(theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(theme.line, lineWidth: 0.5)
                )
            }
        }
    }
}
