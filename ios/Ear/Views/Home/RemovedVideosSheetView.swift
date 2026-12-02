import SwiftUI

struct RemovedVideosSheetView: View {
    @Environment(\.dismiss) private var dismiss
    let items: [MirrorItemView]
    let copy: AppCopy
    let onRemirror: (String) -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { item in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(2)
                            HStack(spacing: 6) {
                                if let durationMs = item.durationMs, durationMs > 0 {
                                    Text(CaptionSegmentation.formatTime(durationMs))
                                }
                                Text(formatBytes(item.sizeBytes))
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        }

                        Spacer(minLength: 8)

                        Button(copy.remirror) {
                            onRemirror(item.videoId)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(copy.onComputerOnlySection)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy.done) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
