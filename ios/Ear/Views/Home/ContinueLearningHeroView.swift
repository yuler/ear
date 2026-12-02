import SwiftUI
import UIKit

struct ContinueLearningHeroView: View {
    let item: MirrorItemView
    let progress: StudyProgressSummary
    let engine: MirrorEngine
    let theme: EarTheme
    let copy: AppCopy
    let onResume: () -> Void

    @State private var localThumbnail: UIImage?

    private var watched: Double {
        progress.watchedFraction
    }

    private var metaText: String {
        let remainingMinutes: Int? = {
            guard let sec = progress.remainingSeconds else { return nil }
            return max(1, Int((sec / 60.0).rounded()))
        }()
        if let idx = progress.lastSentenceIndex, let total = progress.totalSentences, total > 0 {
            let current = min(total, max(1, idx + 1))
            return copy.heroSentenceMeta(current: current, total: total, remainingMinutes: remainingMinutes)
        }
        if let mins = remainingMinutes {
            return copy.heroRemainingOnly(remainingMinutes: mins)
        }
        return copy.pillWatched(Int((watched * 100).rounded()))
    }

    var body: some View {
        Button(action: onResume) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .bottomTrailing) {
                    Color.clear
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .overlay {
                            heroArtwork
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipped()
                        }
                        .clipped()

                    Circle()
                        .fill(theme.brand)
                        .frame(width: 52, height: 52)
                        .shadow(color: theme.brand.opacity(0.45), radius: 10, y: 5)
                        .overlay {
                            Image(systemName: "play.fill")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white)
                                .offset(x: 1.5)
                        }
                        .offset(x: -14, y: 22)
                        .accessibilityLabel(copy.resumePlayLabel)
                }
                .zIndex(1)

                VStack(alignment: .leading, spacing: 0) {
                    Text(copy.continueLearning)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(theme.brand)
                        .tracking(0.4)

                    Text(item.title)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .padding(.top, 3)
                        .padding(.trailing, 66)

                    Text(metaText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .padding(.top, 4)
                        .padding(.bottom, 10)

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(theme.well)
                            Capsule()
                                .fill(theme.brand)
                                .frame(width: geo.size.width * max(0.02, min(1, watched)))
                        }
                    }
                    .frame(height: 5)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 14)
            }
            .background(theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(theme.line.opacity(theme.isDark ? 0.6 : 0.4), lineWidth: 0.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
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

    @ViewBuilder
    private var heroArtwork: some View {
        ZStack(alignment: .topLeading) {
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
                        LibraryThumbnailPlaceholder(theme: theme, isLoading: true, iconSize: .largeTitle)
                    default:
                        LibraryThumbnailPlaceholder(theme: theme, iconSize: .largeTitle)
                    }
                }
            } else if item.thumbnailFileName != nil, localThumbnail == nil {
                LibraryThumbnailPlaceholder(theme: theme, isLoading: true, iconSize: .largeTitle)
            } else {
                LibraryThumbnailPlaceholder(theme: theme, iconSize: .largeTitle)
            }

            if let site = item.site, !site.isEmpty {
                Text(site)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.45), in: Capsule())
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
            }
        }
    }
}
