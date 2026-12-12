import CoreGraphics
import Foundation

/// Where the draggable CC caption sits; inline and fullscreen keep separate positions
/// because the stage aspect differs between them.
public enum CaptionPositionSurface: String, Sendable {
    case inline
    case fullscreen
}

/// Pure math for the vertically draggable CC caption over the video stage.
/// Positions are stored as the caption's center Y divided by the stage height.
public enum CaptionPositionMath {
    /// Gap kept between the caption and the stage edges or the bottom control bar.
    public static let margin: CGFloat = 8

    public static func defaultFraction(for surface: CaptionPositionSurface) -> Double {
        switch surface {
        case .inline: return 0.84
        case .fullscreen: return 0.88
        }
    }

    /// Clamps a caption center Y so the whole caption stays inside the stage's safe band.
    public static func clampedCenterY(
        _ centerY: CGFloat,
        stageHeight: CGFloat,
        captionHeight: CGFloat,
        topInset: CGFloat,
        bottomInset: CGFloat
    ) -> CGFloat {
        let half = max(0, captionHeight) / 2
        let minY = max(0, topInset) + margin + half
        let maxY = max(minY, stageHeight - max(0, bottomInset) - margin - half)
        return min(max(centerY, minY), maxY)
    }

    /// Center Y for a stored fraction, clamped to the safe band.
    public static func centerY(
        fraction: Double,
        stageHeight: CGFloat,
        captionHeight: CGFloat,
        topInset: CGFloat,
        bottomInset: CGFloat
    ) -> CGFloat {
        clampedCenterY(
            CGFloat(fraction) * stageHeight,
            stageHeight: stageHeight,
            captionHeight: captionHeight,
            topInset: topInset,
            bottomInset: bottomInset
        )
    }

    /// Fraction to store for a dropped caption center Y.
    public static func fraction(forCenterY centerY: CGFloat, stageHeight: CGFloat) -> Double {
        guard stageHeight > 0 else { return 0.5 }
        return Double(min(max(centerY / stageHeight, 0), 1))
    }

    /// Moves the caption up only when it would overlap a visible bottom bar whose top edge is `barTopY`.
    public static func centerYAvoidingBar(
        _ centerY: CGFloat,
        captionHeight: CGFloat,
        barTopY: CGFloat?
    ) -> CGFloat {
        guard let barTopY, barTopY > 0 else { return centerY }
        let limit = barTopY - margin - max(0, captionHeight) / 2
        return min(centerY, limit)
    }

    private static func storageKey(_ surface: CaptionPositionSurface) -> String {
        "ear.captionPosition.\(surface.rawValue)"
    }

    public static func load(_ surface: CaptionPositionSurface, defaults: UserDefaults = .standard) -> Double {
        guard defaults.object(forKey: storageKey(surface)) != nil else { return defaultFraction(for: surface) }
        let value = defaults.double(forKey: storageKey(surface))
        return value.isFinite ? min(max(value, 0), 1) : defaultFraction(for: surface)
    }

    public static func save(_ fraction: Double, for surface: CaptionPositionSurface, defaults: UserDefaults = .standard) {
        defaults.set(min(max(fraction, 0), 1), forKey: storageKey(surface))
    }
}
