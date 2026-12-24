import SwiftUI

/// Desktop-matched theme tokens aligned with `desktop/theme.json` and `09-desktop` prototype.
/// Brand blue is fixed at `#2F7CF6` across Light and Dark modes.
public struct EarTheme: Sendable {
    public static let brandBlue = Color(red: 0x2F / 255, green: 0x7C / 255, blue: 0xF6 / 255)

    public let colorScheme: ColorScheme

    public init(colorScheme: ColorScheme) {
        self.colorScheme = colorScheme
    }

    public var isDark: Bool { colorScheme == .dark }

    // MARK: - Brand & Semantic Accents

    public var brand: Color { Self.brandBlue }

    public var brandSoft: Color {
        isDark
            ? Color(red: 0x13 / 255, green: 0x22 / 255, blue: 0x3A / 255)
            : Color(red: 0xE8 / 255, green: 0xF0 / 255, blue: 0xFE / 255)
    }

    public var ready: Color {
        isDark
            ? Color(red: 0x86 / 255, green: 0xB8 / 255, blue: 0x96 / 255)
            : Color(red: 0x3F / 255, green: 0x7A / 255, blue: 0x52 / 255)
    }

    public var readySoft: Color {
        isDark
            ? Color(red: 0x14 / 255, green: 0x20 / 255, blue: 0x1A / 255)
            : Color(red: 0xED / 255, green: 0xF3 / 255, blue: 0xEE / 255)
    }

    public var amber: Color {
        isDark
            ? Color(red: 0xE2 / 255, green: 0xA9 / 255, blue: 0x4B / 255)
            : Color(red: 0xB4 / 255, green: 0x78 / 255, blue: 0x1F / 255)
    }

    public var amberSoft: Color {
        isDark
            ? Color(red: 0x24 / 255, green: 0x1D / 255, blue: 0x11 / 255)
            : Color(red: 0xF8 / 255, green: 0xF0 / 255, blue: 0xE2 / 255)
    }

    public var danger: Color {
        isDark
            ? Color(red: 0xD0 / 255, green: 0x80 / 255, blue: 0x6F / 255)
            : Color(red: 0xB4 / 255, green: 0x47 / 255, blue: 0x3A / 255)
    }

    public var dangerSoft: Color {
        isDark
            ? Color(red: 0x24 / 255, green: 0x16 / 255, blue: 0x14 / 255)
            : Color(red: 0xF6 / 255, green: 0xEC / 255, blue: 0xEA / 255)
    }

    // MARK: - Surfaces & Borders (`desktop/theme.json`)

    public var ground: Color {
        isDark
            ? Color(red: 0x0A / 255, green: 0x0A / 255, blue: 0x0A / 255)
            : Color.white
    }

    public var groupedGround: Color { ground }

    public var raised: Color {
        isDark
            ? Color(red: 0x14 / 255, green: 0x14 / 255, blue: 0x14 / 255)
            : Color(red: 0xFA / 255, green: 0xFA / 255, blue: 0xFA / 255)
    }

    public var well: Color {
        isDark
            ? Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x11 / 255)
            : Color(red: 0xF4 / 255, green: 0xF4 / 255, blue: 0xF5 / 255)
    }

    public var card: Color {
        isDark
            ? Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x11 / 255)
            : Color.white
    }

    public var popover: Color {
        isDark
            ? Color(red: 0x14 / 255, green: 0x14 / 255, blue: 0x14 / 255)
            : Color.white
    }

    public var accent: Color {
        isDark
            ? Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1C / 255)
            : Color(red: 0xF4 / 255, green: 0xF4 / 255, blue: 0xF5 / 255)
    }

    public var line: Color {
        isDark
            ? Color(red: 0x26 / 255, green: 0x26 / 255, blue: 0x26 / 255)
            : Color(red: 0xE4 / 255, green: 0xE4 / 255, blue: 0xE7 / 255)
    }

    // MARK: - Typography Ink

    public var foreground: Color {
        isDark
            ? Color(red: 0xFA / 255, green: 0xFA / 255, blue: 0xFA / 255)
            : Color(red: 0x0A / 255, green: 0x0A / 255, blue: 0x0A / 255)
    }

    public var muted: Color {
        isDark
            ? Color(red: 0xA1 / 255, green: 0xA1 / 255, blue: 0xAA / 255)
            : Color(red: 0x71 / 255, green: 0x71 / 255, blue: 0x7A / 255)
    }

    public var dim: Color {
        isDark
            ? Color(red: 0x63 / 255, green: 0x63 / 255, blue: 0x63 / 255)
            : Color(red: 0xA1 / 255, green: 0xA1 / 255, blue: 0xAA / 255)
    }

    public var shadow: Color {
        isDark ? Color.black.opacity(0.5) : Color.black.opacity(0.12)
    }
}

/// Loop Resonance ("e)") brand mark matching `desktop/ui/EarMark.tsx`.
/// Static at rest; when `animated` is true (e.g. on hover) and Reduce Motion is off,
/// plays the 3.2s traveling pulse + resonating arc + expanding ripple cycle.
public struct EarMarkView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let size: CGFloat
    public var isHighlighted: Bool
    public var animated: Bool

    @State private var animationStart: Date = .now

    private static let viewBox: CGFloat = 24
    private static let pad: CGFloat = 4
    private static let totalViewBox: CGFloat = 32
    private static let cycleDuration: Double = 3.2
    private static let loopLength: CGFloat = 12 + 6 * ((7 * .pi) / 4)
    private static let pathScale: CGFloat = (12 + 6 * ((7 * .pi) / 4)) / 100
    private static let flowDash: CGFloat = 14 * ((12 + 6 * ((7 * .pi) / 4)) / 100)
    private static let flowGap: CGFloat = 140 * ((12 + 6 * ((7 * .pi) / 4)) / 100)
    private static let flowStart: CGFloat = 16 * ((12 + 6 * ((7 * .pi) / 4)) / 100)
    private static let flowEnd: CGFloat = -102 * ((12 + 6 * ((7 * .pi) / 4)) / 100)
    private static let arcOrigin = CGPoint(x: 11, y: 12)
    private static let arcRadius: CGFloat = 10
    private static let arcHalfAngle = atan2(5.74, 8.19)

    public init(size: CGFloat = 18, isHighlighted: Bool = false, animated: Bool = false) {
        self.size = size
        self.isHighlighted = isHighlighted
        self.animated = animated
    }

    private var isAnimating: Bool {
        (animated || isHighlighted) && !reduceMotion
    }

    public var body: some View {
        let padPx = (size * Self.pad) / Self.viewBox
        let canvasDim = (size * Self.totalViewBox) / Self.viewBox

        ZStack {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isAnimating)) { timeline in
                let phase = currentPhase(at: timeline.date)
                drawCanvas(phase: phase)
                    .frame(width: canvasDim, height: canvasDim)
            }
            .offset(x: 0, y: 0)
            .padding(-padPx)
        }
        .frame(width: size, height: size)
        .onChange(of: isAnimating) { _, active in
            if active {
                animationStart = .now
            }
        }
        .accessibilityHidden(true)
    }

    private func currentPhase(at date: Date) -> Double {
        guard isAnimating else { return -1 }
        let elapsed = max(0, date.timeIntervalSince(animationStart))
        return elapsed.truncatingRemainder(dividingBy: Self.cycleDuration) / Self.cycleDuration
    }

    private func drawCanvas(phase: Double) -> some View {
        let theme = EarTheme(colorScheme: colorScheme)
        let accent = theme.isDark
            ? Color(red: 0x2F / 255, green: 0x7C / 255, blue: 0xF6 / 255)
            : Color(red: 0x25 / 255, green: 0x63 / 255, blue: 0xEB / 255)
        let hoverAccent = theme.isDark
            ? Color(red: 0x3B / 255, green: 0x82 / 255, blue: 0xF6 / 255)
            : Color(red: 0x1D / 255, green: 0x4E / 255, blue: 0xD8 / 255)
        let arcColor = (animated || isHighlighted) ? hoverAccent : accent

        return Canvas { context, canvasSize in
            let unit = min(canvasSize.width, canvasSize.height) / Self.totalViewBox
            guard unit > 0 else { return }

            let baseTransform = CGAffineTransform.identity
                .scaledBy(x: unit, y: unit)
                .translatedBy(x: Self.pad, y: Self.pad)

            let strokeStyle = StrokeStyle(lineWidth: 2.0 * unit, lineCap: .round, lineJoin: .round)

            var loopPath = Path()
            loopPath.move(to: CGPoint(x: 5, y: 12))
            loopPath.addLine(to: CGPoint(x: 17, y: 12))
            loopPath.addArc(
                center: Self.arcOrigin,
                radius: 6,
                startAngle: .radians(0),
                endAngle: .radians(.pi / 4),
                clockwise: true
            )

            var arcPath = Path()
            arcPath.addArc(
                center: Self.arcOrigin,
                radius: Self.arcRadius,
                startAngle: .radians(-Self.arcHalfAngle),
                endAngle: .radians(Self.arcHalfAngle),
                clockwise: false
            )

            // 1. Base "e" loop in foreground color
            context.stroke(loopPath.applying(baseTransform), with: .color(theme.foreground), style: strokeStyle)

            if phase >= 0 {
                let eased = Self.easeInOutSine(phase)
                let flowOffset = Self.flowStart + (Self.flowEnd - Self.flowStart) * CGFloat(eased)

                // 2. Traveling accent pulse along the "e" loop
                let flowStyle = StrokeStyle(
                    lineWidth: 2.0 * unit,
                    lineCap: .round,
                    lineJoin: .round,
                    dash: [Self.flowDash * unit, Self.flowGap * unit],
                    dashPhase: flowOffset * unit
                )
                context.stroke(loopPath.applying(baseTransform), with: .color(accent), style: flowStyle)

                // 3. Expanding ripple ghost arc (`earRip`)
                let ghostOpacity: Double
                if phase < 0.8 {
                    ghostOpacity = 0
                } else if phase < 0.85 {
                    ghostOpacity = 0.45 * ((phase - 0.8) / 0.05)
                } else {
                    ghostOpacity = 0.45 * (1.0 - Self.easeOutQuad((phase - 0.85) / 0.15))
                }
                let ghostScale: CGFloat = phase < 0.8
                    ? 1.0
                    : 1.0 + 0.3 * CGFloat(Self.easeOutQuad((phase - 0.8) / 0.2))

                if ghostOpacity > 0.001 {
                    let ghostTransform = Self.scaledAroundArcOrigin(scale: ghostScale, base: baseTransform)
                    context.stroke(
                        arcPath.applying(ghostTransform),
                        with: .color(accent.opacity(ghostOpacity)),
                        style: strokeStyle
                    )
                }

                // 4. Resonating outer arc (`earRes`)
                let arcOpacity: Double
                let arcScale: CGFloat
                if phase < 0.64 {
                    arcOpacity = 0.45
                    arcScale = 1.0
                } else if phase < 0.88 {
                    let t = Self.easeInOutSine((phase - 0.64) / 0.24)
                    arcOpacity = 0.45 + 0.55 * t
                    arcScale = 1.0 + 0.04 * CGFloat(t)
                } else {
                    let t = Self.easeInOutSine((phase - 0.88) / 0.12)
                    arcOpacity = 1.0 - 0.55 * t
                    arcScale = 1.04 - 0.04 * CGFloat(t)
                }
                let arcTransform = Self.scaledAroundArcOrigin(scale: arcScale, base: baseTransform)
                context.stroke(
                    arcPath.applying(arcTransform),
                    with: .color(arcColor.opacity(arcOpacity)),
                    style: strokeStyle
                )
            } else {
                // Static outer arc at rest
                context.stroke(arcPath.applying(baseTransform), with: .color(arcColor), style: strokeStyle)
            }
        }
    }

    private static func scaledAroundArcOrigin(scale: CGFloat, base: CGAffineTransform) -> CGAffineTransform {
        var t = base
        t = t.translatedBy(x: arcOrigin.x, y: arcOrigin.y)
        t = t.scaledBy(x: scale, y: scale)
        t = t.translatedBy(x: -arcOrigin.x, y: -arcOrigin.y)
        return t
    }

    private static func easeInOutSine(_ x: Double) -> Double {
        -(cos(.pi * max(0, min(1, x))) - 1) / 2
    }

    private static func easeOutQuad(_ x: Double) -> Double {
        let clamped = max(0, min(1, x))
        return 1 - (1 - clamped) * (1 - clamped)
    }
}

/// Shared keyboard shortcut pill badge (`⌘L`, `X`, `?`, `Esc`).
public struct KeycapBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    public let label: String
    public var highlighted: Bool

    public init(_ label: String, highlighted: Bool = false) {
        self.label = label
        self.highlighted = highlighted
    }

    public var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        Text(label)
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(highlighted ? theme.brand : theme.dim)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(highlighted ? theme.brandSoft : theme.ground.opacity(0.6))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(highlighted ? theme.brand.opacity(0.5) : theme.line, lineWidth: 1)
            )
    }
}
