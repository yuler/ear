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
public struct EarMarkView: View {
    @Environment(\.colorScheme) private var colorScheme
    public let size: CGFloat
    public var isHighlighted: Bool

    public init(size: CGFloat = 18, isHighlighted: Bool = false) {
        self.size = size
        self.isHighlighted = isHighlighted
    }

    public var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        Canvas { context, canvasSize in
            let viewBox: CGFloat = 24
            let scale = min(canvasSize.width, canvasSize.height) / viewBox
            let offsetX = (canvasSize.width - viewBox * scale) / 2
            let offsetY = (canvasSize.height - viewBox * scale) / 2

            var transform = CGAffineTransform.identity
            transform = transform.translatedBy(x: offsetX, y: offsetY)
            transform = transform.scaledBy(x: scale, y: scale)

            let strokeStyle = StrokeStyle(lineWidth: 2.0 * scale, lineCap: .round, lineJoin: .round)

            // 1. Base "e" loop
            var loopPath = Path()
            loopPath.move(to: CGPoint(x: 5, y: 12))
            loopPath.addLine(to: CGPoint(x: 17, y: 12))
            loopPath.addArc(
                center: CGPoint(x: 11, y: 12),
                radius: 6,
                startAngle: .radians(0),
                endAngle: .radians(.pi / 4),
                clockwise: true
            )
            context.stroke(loopPath.applying(transform), with: .color(theme.foreground), style: strokeStyle)

            // 2. Resonating outer arc ")"
            let halfAngle = atan2(5.74, 8.19)
            var arcPath = Path()
            arcPath.addArc(
                center: CGPoint(x: 11, y: 12),
                radius: 10,
                startAngle: .radians(-halfAngle),
                endAngle: .radians(halfAngle),
                clockwise: false
            )
            let arcColor = isHighlighted
                ? theme.brand
                : theme.brand.opacity(0.92)
            context.stroke(arcPath.applying(transform), with: .color(arcColor), style: strokeStyle)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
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
