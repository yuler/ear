import SwiftUI
import UIKit

struct VideoStageAudioArtworkView: View {
    let thumbURL: URL?
    let remoteThumbnailURL: String?
    let audioBadgeText: String

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let thumbURL, let uiImage = UIImage(contentsOfFile: thumbURL.path) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else if let raw = remoteThumbnailURL, let remote = URL(string: raw), !raw.isEmpty {
                AsyncImage(url: remote) { phase in
                    if case .success(let image) = phase {
                        image
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }

            HStack(spacing: 5) {
                Image(systemName: "headphones")
                    .font(.caption2.weight(.semibold))
                Text(audioBadgeText)
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.black.opacity(0.55), in: Capsule())
            .padding(10)
        }
    }

    private var placeholder: some View {
        Image(systemName: "headphones")
            .font(.system(size: 40, weight: .light))
            .foregroundStyle(.white.opacity(0.35))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct VideoStageTopBar: View {
    let title: String
    let topInset: CGFloat
    let isCompactStage: Bool
    let showLayoutToggle: Bool
    let layoutMode: PlayerLayoutMode
    let sentenceLength: SentenceLengthMode
    let copy: AppCopy

    let onBack: () -> Void
    let onToggleLayout: () -> Void
    let onChangeSentenceLength: (SentenceLengthMode) -> Void
    let onOpenRawSubtitles: () -> Void
    let onOpenVideoInfo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: isCompactStage ? 32 : 36, height: isCompactStage ? 32 : 36)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 0.75))
                    .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
                    .environment(\.colorScheme, .dark)
            }
            .accessibilityLabel(copy.back)

            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            trailingNavControls
        }
        .padding(.horizontal, 12)
        .padding(.top, topInset + (isCompactStage ? 4 : 8))
        .padding(.bottom, isCompactStage ? 8 : 16)
        .background {
            LinearGradient(
                colors: [.black.opacity(0.72), .black.opacity(0.28), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var trailingNavControls: some View {
        if showLayoutToggle {
            HStack(spacing: 2) {
                Button(action: onToggleLayout) {
                    Image(systemName: layoutMode == .side ? "rectangle.split.1x2" : "rectangle.split.2x1")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .accessibilityLabel(layoutMode == .side ? copy.switchToStackedLayout : copy.switchToSideLayout)

                Rectangle()
                    .fill(.white.opacity(0.2))
                    .frame(width: 0.5, height: 16)

                moreOptionsMenu(size: 32, chrome: false)
            }
            .padding(.horizontal, 4)
            .frame(height: 36)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
            .environment(\.colorScheme, .dark)
        } else {
            moreOptionsMenu(size: isCompactStage ? 32 : 36, chrome: true)
        }
    }

    private func moreOptionsMenu(size: CGFloat, chrome: Bool) -> some View {
        Menu {
            Picker(copy.sentenceLength, selection: Binding(
                get: { sentenceLength },
                set: { onChangeSentenceLength($0) }
            )) {
                ForEach(SentenceLengthMode.allCases) { mode in
                    Text(copy.sentenceLengthName(mode)).tag(mode)
                }
            }

            Divider()

            Button(action: onOpenRawSubtitles) {
                Label(copy.rawSubtitles, systemImage: "captions.bubble")
            }

            Button(action: onOpenVideoInfo) {
                Label(copy.videoInfo, systemImage: "info.circle")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background {
                    if chrome {
                        Circle().fill(.ultraThinMaterial)
                    }
                }
                .overlay {
                    if chrome {
                        Circle().stroke(.white.opacity(0.18), lineWidth: 0.75)
                    }
                }
                .shadow(color: chrome ? .black.opacity(0.28) : .clear, radius: chrome ? 6 : 0, y: chrome ? 2 : 0)
                .contentShape(Circle())
                .environment(\.colorScheme, .dark)
        }
    }
}
