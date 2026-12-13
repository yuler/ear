import SwiftUI

enum MarqueeScrollMath {
    static let defaultGap: CGFloat = 40
    static let defaultSpeed: CGFloat = 32
    static let defaultPauseDuration: TimeInterval = 1.8

    struct Frame: Equatable {
        let offset: CGFloat
        let leadingFadeStrength: CGFloat
    }

    static func shouldScroll(contentWidth: CGFloat, containerWidth: CGFloat) -> Bool {
        containerWidth > 0 && contentWidth > containerWidth + 1
    }

    static func frame(
        elapsed: TimeInterval,
        contentWidth: CGFloat,
        containerWidth: CGFloat,
        gap: CGFloat = defaultGap,
        speed: CGFloat = defaultSpeed,
        pauseDuration: TimeInterval = defaultPauseDuration
    ) -> Frame {
        guard shouldScroll(contentWidth: contentWidth, containerWidth: containerWidth),
              speed > 0,
              elapsed > 0 else {
            return Frame(offset: 0, leadingFadeStrength: 0)
        }

        let travel = contentWidth + gap
        let scrollDuration = TimeInterval(travel / speed)
        let cycleDuration = pauseDuration + scrollDuration
        guard cycleDuration > 0 else {
            return Frame(offset: 0, leadingFadeStrength: 0)
        }

        let t = elapsed.truncatingRemainder(dividingBy: cycleDuration)
        guard t > pauseDuration else {
            return Frame(offset: 0, leadingFadeStrength: 0)
        }

        let scrollDistance = min(travel, CGFloat(t - pauseDuration) * speed)
        let fadeRamp: CGFloat = 12
        let tailRemaining = max(0, contentWidth - scrollDistance)
        let leadingFade = min(1, max(0, min(scrollDistance, tailRemaining) / fadeRamp))
        return Frame(offset: -scrollDistance, leadingFadeStrength: leadingFade)
    }
}

/// Single-line title that stays static when it fits and loops smoothly like a marquee when truncated.
struct MarqueeTitleText: View {
    let text: String
    let isActive: Bool
    var font: Font = .subheadline.weight(.semibold)
    var foregroundColor: Color = .white
    var gap: CGFloat = MarqueeScrollMath.defaultGap
    var speed: CGFloat = MarqueeScrollMath.defaultSpeed
    var pauseDuration: TimeInterval = MarqueeScrollMath.defaultPauseDuration

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var containerWidth: CGFloat = 0
    @State private var textWidth: CGFloat = 0
    @State private var animationStartDate = Date()

    private var isOverflowing: Bool {
        MarqueeScrollMath.shouldScroll(contentWidth: textWidth, containerWidth: containerWidth)
    }

    private var canMarquee: Bool {
        isOverflowing && !reduceMotion
    }

    private var layoutKey: String {
        "\(text)|\(Int(containerWidth.rounded()))|\(Int(textWidth.rounded()))"
    }

    var body: some View {
        // Hidden single-line prototype establishes intrinsic height (respecting Dynamic Type)
        // while letting the parent container determine available width.
        Text(text)
            .font(font)
            .lineLimit(1)
            .opacity(0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            .background {
                GeometryReader { geo in
                    Color.clear
                        .onAppear { containerWidth = geo.size.width }
                        .onChange(of: geo.size.width) { _, w in containerWidth = w }
                }
            }
            .background {
                Text(text)
                    .font(font)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .opacity(0)
                    .accessibilityHidden(true)
                    .background {
                        GeometryReader { geo in
                            Color.clear
                                .onAppear { textWidth = geo.size.width }
                                .onChange(of: geo.size.width) { _, w in textWidth = w }
                        }
                    }
            }
            .overlay(alignment: .leading) {
                if canMarquee {
                    TimelineView(.animation(paused: !isActive)) { context in
                        let elapsed = context.date.timeIntervalSince(animationStartDate)
                        let frame = MarqueeScrollMath.frame(
                            elapsed: elapsed,
                            contentWidth: textWidth,
                            containerWidth: containerWidth,
                            gap: gap,
                            speed: speed,
                            pauseDuration: pauseDuration
                        )
                        scrollingContent(offset: frame.offset)
                            .frame(width: containerWidth, alignment: .leading)
                            .clipped()
                            .mask(edgeFadeMask(leadingStrength: frame.leadingFadeStrength))
                    }
                } else {
                    Text(text)
                        .font(font)
                        .foregroundStyle(foregroundColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .onChange(of: layoutKey, initial: true) { _, _ in
                animationStartDate = Date()
            }
            .onChange(of: isActive) { _, active in
                if active {
                    animationStartDate = Date()
                }
            }
    }

    private func scrollingContent(offset: CGFloat) -> some View {
        HStack(spacing: gap) {
            Text(text)
                .font(font)
                .foregroundStyle(foregroundColor)
                .lineLimit(1)
            Text(text)
                .font(font)
                .foregroundStyle(foregroundColor)
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .offset(x: offset)
    }

    private func edgeFadeMask(leadingStrength: CGFloat) -> some View {
        let width = max(1, containerWidth)
        let leadingFrac = min(0.12, 10 / width)
        let trailingFrac = min(0.18, 14 / width)
        let leadingColor = Color.black.opacity(1 - leadingStrength)

        return LinearGradient(
            stops: [
                .init(color: leadingColor, location: 0),
                .init(color: .black, location: leadingFrac),
                .init(color: .black, location: max(leadingFrac, 1 - trailingFrac)),
                .init(color: .clear, location: 1)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}
