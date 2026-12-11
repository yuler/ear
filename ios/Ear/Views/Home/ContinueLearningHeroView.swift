import SwiftUI
import UIKit

struct ContinueLearningHeroView: View {
    let item: MirrorItemView
    let progress: StudyProgressSummary
    let engine: MirrorEngine
    let style: HomeHeroStyle
    let theme: EarTheme
    let copy: AppCopy
    let onResume: (CGRect?) -> Void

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
        CardFrameActionButton(action: onResume) {
            Group {
                switch style {
                case .vertical:
                    verticalContent
                case .horizontal(let height, let fixedThumbWidth):
                    horizontalContent(height: height, fixedThumbWidth: fixedThumbWidth, isCompact: false)
                case .compactHorizontal(let height, let fixedThumbWidth):
                    horizontalContent(height: height, fixedThumbWidth: fixedThumbWidth, isCompact: true)
                }
            }
            .background(theme.card, in: RoundedRectangle(cornerRadius: style.isHorizontal ? 16 : 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: style.isHorizontal ? 16 : 18, style: .continuous)
                    .stroke(theme.line.opacity(theme.isDark ? 0.6 : 0.4), lineWidth: 0.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: style.isHorizontal ? 16 : 18, style: .continuous))
        }
        .task(id: "\(item.videoId)-\(item.thumbnailFileName ?? "")") {
            guard item.thumbnailFileName != nil,
                  let url = await engine.thumbnailURL(for: item) else {
                localThumbnail = nil
                return
            }
            if let cached = ThumbnailImageCache.shared.cachedImage(for: url, maxPixelSize: 960) {
                localThumbnail = cached
                return
            }
            localThumbnail = await ThumbnailImageCache.shared.loadImage(from: url, maxPixelSize: 960)
        }
    }

    private var verticalContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                Color.clear
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay {
                        heroArtwork(showSiteBadge: true)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                    }
                    .clipped()

                playCircleButton(diameter: 52, iconFont: .title3.weight(.semibold))
                    .offset(x: -14, y: 22)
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

                progressBar(height: 5)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 14)
        }
    }

    private func horizontalContent(height: CGFloat, fixedThumbWidth: CGFloat?, isCompact: Bool) -> some View {
        let inset: CGFloat = isCompact ? 10 : 14
        let innerH = max(60, height - inset * 2)
        let thumbW = fixedThumbWidth ?? (innerH * 16.0 / 9.0).rounded()
        let thumbH = fixedThumbWidth != nil && !isCompact
            ? min(innerH, (thumbW * 9.0 / 16.0).rounded())
            : innerH

        return HStack(alignment: .center, spacing: isCompact ? 12 : 16) {
            heroArtwork(showSiteBadge: !isCompact)
                .frame(width: thumbW, height: thumbH)
                .clipShape(RoundedRectangle(cornerRadius: isCompact ? 9 : 11, style: .continuous))

            VStack(alignment: .leading, spacing: isCompact ? 3 : 6) {
                Text(copy.continueLearning)
                    .font((isCompact ? Font.caption2 : Font.caption).weight(.bold))
                    .foregroundStyle(theme.brand)
                    .tracking(0.3)

                Text(item.title)
                    .font((isCompact ? Font.subheadline : Font.headline).weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text(metaText)
                    .font(isCompact ? .caption2 : .footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)

                Spacer(minLength: 4)

                HStack(spacing: isCompact ? 8 : 12) {
                    progressBar(height: isCompact ? 5 : 6)
                    playCircleButton(
                        diameter: isCompact ? 32 : 38,
                        iconFont: (isCompact ? Font.caption : Font.subheadline).weight(.semibold)
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(inset)
        .frame(height: height)
    }

    private func progressBar(height: CGFloat) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(theme.well)
                Capsule()
                    .fill(theme.brand)
                    .frame(width: geo.size.width * max(0.02, min(1, watched)))
            }
        }
        .frame(height: height)
    }

    private func playCircleButton(diameter: CGFloat, iconFont: Font) -> some View {
        Circle()
            .fill(theme.brand)
            .frame(width: diameter, height: diameter)
            .shadow(color: theme.brand.opacity(0.38), radius: 8, y: 4)
            .overlay {
                Image(systemName: "play.fill")
                    .font(iconFont)
                    .foregroundStyle(.white)
                    .offset(x: 1)
            }
            .accessibilityLabel(copy.resumePlayLabel)
    }

    @ViewBuilder
    private func heroArtwork(showSiteBadge: Bool) -> some View {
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

            if showSiteBadge, let site = item.site, !site.isEmpty {
                Text(site)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.45), in: Capsule())
                    .padding(.horizontal, 10)
                    .padding(.top, 10)
            }
        }
    }
}
