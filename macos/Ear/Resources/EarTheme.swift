import SwiftUI

/// Desktop-matched theme tokens with fixed brand blue `#2F7CF6`.
public struct EarTheme: Sendable {
    public static let brandBlue = Color(red: 0x2F / 255, green: 0x7C / 255, blue: 0xF6 / 255)

    public let colorScheme: ColorScheme

    public init(colorScheme: ColorScheme) {
        self.colorScheme = colorScheme
    }

    public var isDark: Bool { colorScheme == .dark }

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

    public var groupedGround: Color {
        isDark
            ? Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x13 / 255)
            : Color(red: 0xF2 / 255, green: 0xF2 / 255, blue: 0xF7 / 255)
    }

    public var well: Color {
        isDark
            ? Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
            : Color(red: 0xF4 / 255, green: 0xF4 / 255, blue: 0xF5 / 255)
    }

    public var card: Color {
        isDark
            ? Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
            : Color.white
    }

    public var line: Color {
        isDark
            ? Color(red: 0x26 / 255, green: 0x26 / 255, blue: 0x26 / 255)
            : Color(red: 0xE4 / 255, green: 0xE4 / 255, blue: 0xE7 / 255)
    }

    public var dim: Color {
        isDark
            ? Color(red: 0x63 / 255, green: 0x63 / 255, blue: 0x63 / 255)
            : Color(red: 0xA1 / 255, green: 0xA1 / 255, blue: 0xAA / 255)
    }

    public var ground: Color {
        isDark
            ? Color(red: 0x0A / 255, green: 0x0A / 255, blue: 0x0A / 255)
            : Color.white
    }
}
