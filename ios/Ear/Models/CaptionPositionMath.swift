import CoreGraphics
import Foundation

/// Where the draggable CC caption sits; inline and fullscreen keep separate positions
/// because the stage aspect differs between them.
public enum CaptionPositionSurface: String, Sendable {
    case inline
    case fullscreen
}

/// Normalized 2D center position of the CC caption over the video stage (0...1 on each axis).
public struct CaptionPosition: Equatable, Sendable {
    public var xFraction: Double
    public var yFraction: Double

    public init(xFraction: Double, yFraction: Double) {
        self.xFraction = min(max(xFraction, 0), 1)
        self.yFraction = min(max(yFraction, 0), 1)
    }
}

/// Pure math and persistence for the 2D draggable CC caption and its font scale.
public enum CaptionPositionMath {
    /// Gap kept between the caption and the stage safe edges.
    public static let margin: CGFloat = 8

    public static let defaultXFraction: Double = 0.5

    public static func defaultFraction(for surface: CaptionPositionSurface) -> Double {
        switch surface {
        case .inline: return 0.84
        case .fullscreen: return 0.88
        }
    }

    public static func defaultPosition(for surface: CaptionPositionSurface) -> CaptionPosition {
        CaptionPosition(xFraction: defaultXFraction, yFraction: defaultFraction(for: surface))
    }

    /// Clamps a caption center Y so the whole caption stays inside the stage's vertical safe band.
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

    /// Clamps a caption center X so the whole caption stays inside the stage's horizontal safe band.
    /// If the caption is wider than the available safe width, centers it horizontally.
    public static func clampedCenterX(
        _ centerX: CGFloat,
        stageWidth: CGFloat,
        captionWidth: CGFloat,
        leadingInset: CGFloat,
        trailingInset: CGFloat
    ) -> CGFloat {
        let safeLeft = max(0, leadingInset) + margin
        let safeRight = stageWidth - max(0, trailingInset) - margin
        let half = max(0, captionWidth) / 2
        let minX = safeLeft + half
        let maxX = safeRight - half
        guard minX <= maxX else {
            return (safeLeft + safeRight) / 2
        }
        return min(max(centerX, minX), maxX)
    }

    /// Clamps a 2D caption center point inside the stage's safe band.
    public static func clampedCenter(
        _ point: CGPoint,
        stageSize: CGSize,
        captionSize: CGSize,
        topInset: CGFloat,
        bottomInset: CGFloat,
        leadingInset: CGFloat,
        trailingInset: CGFloat
    ) -> CGPoint {
        CGPoint(
            x: clampedCenterX(
                point.x,
                stageWidth: stageSize.width,
                captionWidth: captionSize.width,
                leadingInset: leadingInset,
                trailingInset: trailingInset
            ),
            y: clampedCenterY(
                point.y,
                stageHeight: stageSize.height,
                captionHeight: captionSize.height,
                topInset: topInset,
                bottomInset: bottomInset
            )
        )
    }

    /// Center point for a stored 2D position, clamped to the safe band.
    public static func center(
        for position: CaptionPosition,
        stageSize: CGSize,
        captionSize: CGSize,
        topInset: CGFloat,
        bottomInset: CGFloat,
        leadingInset: CGFloat,
        trailingInset: CGFloat
    ) -> CGPoint {
        clampedCenter(
            CGPoint(
                x: CGFloat(position.xFraction) * stageSize.width,
                y: CGFloat(position.yFraction) * stageSize.height
            ),
            stageSize: stageSize,
            captionSize: captionSize,
            topInset: topInset,
            bottomInset: bottomInset,
            leadingInset: leadingInset,
            trailingInset: trailingInset
        )
    }

    /// Normalized 2D position to store for a dropped caption center.
    public static func position(forCenter center: CGPoint, stageSize: CGSize) -> CaptionPosition {
        let xFrac = stageSize.width > 0 ? Double(min(max(center.x / stageSize.width, 0), 1)) : defaultXFraction
        let yFrac = stageSize.height > 0 ? Double(min(max(center.y / stageSize.height, 0), 1)) : 0.5
        return CaptionPosition(xFraction: xFrac, yFraction: yFrac)
    }

    private static func yStorageKey(_ surface: CaptionPositionSurface) -> String {
        "ear.captionPosition.\(surface.rawValue)"
    }

    private static func xStorageKey(_ surface: CaptionPositionSurface) -> String {
        "ear.captionPositionX.\(surface.rawValue)"
    }

    public static func loadPosition(
        _ surface: CaptionPositionSurface,
        defaults: UserDefaults = .standard
    ) -> CaptionPosition {
        let yKey = yStorageKey(surface)
        let xKey = xStorageKey(surface)

        let y: Double = {
            guard defaults.object(forKey: yKey) != nil else { return defaultFraction(for: surface) }
            let val = defaults.double(forKey: yKey)
            return val.isFinite ? min(max(val, 0), 1) : defaultFraction(for: surface)
        }()

        let x: Double = {
            guard defaults.object(forKey: xKey) != nil else { return defaultXFraction }
            let val = defaults.double(forKey: xKey)
            return val.isFinite ? min(max(val, 0), 1) : defaultXFraction
        }()

        return CaptionPosition(xFraction: x, yFraction: y)
    }

    public static func savePosition(
        _ position: CaptionPosition,
        for surface: CaptionPositionSurface,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(min(max(position.xFraction, 0), 1), forKey: xStorageKey(surface))
        defaults.set(min(max(position.yFraction, 0), 1), forKey: yStorageKey(surface))
    }

    @discardableResult
    public static func resetPosition(
        for surface: CaptionPositionSurface,
        defaults: UserDefaults = .standard
    ) -> CaptionPosition {
        let fallback = defaultPosition(for: surface)
        savePosition(fallback, for: surface, defaults: defaults)
        return fallback
    }
}

/// Persisted font scale for video stage CC captions (`0.7`...`1.6`, step `0.1`).
public enum CaptionFontScale {
    public static let minScale: Double = 0.7
    public static let maxScale: Double = 1.6
    public static let step: Double = 0.1
    public static let defaultScale: Double = 1.0

    private static let storageKey = "ear.captionFontScale"

    public static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return defaultScale }
        let stepped = (value / step).rounded() * step
        return min(max((stepped * 100).rounded() / 100, minScale), maxScale)
    }

    public static func stepped(_ current: Double, delta: Double) -> Double {
        clamp(current + delta)
    }

    public static func fontSize(scale: Double, isRegularWidth: Bool) -> CGFloat {
        let base: Double = isRegularWidth ? 20.0 : 17.0
        return CGFloat((base * clamp(scale)).rounded())
    }

    public static func load(defaults: UserDefaults = .standard) -> Double {
        guard defaults.object(forKey: storageKey) != nil else { return defaultScale }
        return clamp(defaults.double(forKey: storageKey))
    }

    @discardableResult
    public static func save(_ value: Double, defaults: UserDefaults = .standard) -> Double {
        let clamped = clamp(value)
        defaults.set(clamped, forKey: storageKey)
        return clamped
    }
}
