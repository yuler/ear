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

    /// Distance (in points) within which horizontal dragging magnetically snaps to stage center.
    public static let centerSnapThreshold: CGFloat = 10

    public static let defaultXFraction: Double = 0.5

    /// Result of clamping and optionally snapping a dragged caption center to the horizontal midline.
    public struct DragSnapResult: Equatable, Sendable {
        public let center: CGPoint
        public let snappedCenterX: Bool

        public init(center: CGPoint, snappedCenterX: Bool) {
            self.center = center
            self.snappedCenterX = snappedCenterX
        }
    }

    /// Geometry for the edit-mode toolbar, idle drag-hint pill, and active coordinate pill.
    public struct EditChromeLayout: Equatable, Sendable {
        public let isNearTop: Bool
        public let toolbarWidth: CGFloat
        public let toolbarCenter: CGPoint
        public let toolbarFlushRight: Bool
        public let hintCenter: CGPoint
        public let coordCenter: CGPoint

        public init(
            isNearTop: Bool,
            toolbarWidth: CGFloat,
            toolbarCenter: CGPoint,
            toolbarFlushRight: Bool,
            hintCenter: CGPoint,
            coordCenter: CGPoint
        ) {
            self.isNearTop = isNearTop
            self.toolbarWidth = toolbarWidth
            self.toolbarCenter = toolbarCenter
            self.toolbarFlushRight = toolbarFlushRight
            self.hintCenter = hintCenter
            self.coordCenter = coordCenter
        }
    }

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

    /// Clamps a dragged caption center to the safe band and magnetically snaps X to the stage's
    /// horizontal center when within `snapThreshold`.
    public static func snappedDragCenter(
        _ point: CGPoint,
        stageSize: CGSize,
        captionSize: CGSize,
        topInset: CGFloat,
        bottomInset: CGFloat,
        leadingInset: CGFloat,
        trailingInset: CGFloat,
        snapThreshold: CGFloat = centerSnapThreshold
    ) -> DragSnapResult {
        let clamped = clampedCenter(
            point,
            stageSize: stageSize,
            captionSize: captionSize,
            topInset: topInset,
            bottomInset: bottomInset,
            leadingInset: leadingInset,
            trailingInset: trailingInset
        )
        let snappedX = clampedCenterX(
            stageSize.width / 2,
            stageWidth: stageSize.width,
            captionWidth: captionSize.width,
            leadingInset: leadingInset,
            trailingInset: trailingInset
        )
        if abs(clamped.x - snappedX) <= max(0, snapThreshold) {
            return DragSnapResult(
                center: CGPoint(x: snappedX, y: clamped.y),
                snappedCenterX: true
            )
        }
        return DragSnapResult(center: clamped, snappedCenterX: false)
    }

    /// Computes positions for the edit-mode toolbar, idle drag-hint pill, and active coord pill.
    /// Narrow bubbles center the toolbar horizontally instead of hanging off to the left;
    /// when near the bottom edge, the idle drag-hint pill avoids clipping by moving above the toolbar.
    public static func editChromeLayout(
        boxCenter: CGPoint,
        boxSize: CGSize,
        stageSize: CGSize,
        topInset: CGFloat,
        bottomInset: CGFloat,
        toolbarPreferredWidth: CGFloat = 178,
        toolbarHeight: CGFloat = 30,
        nearTopThreshold: CGFloat = 42,
        hintPillHeight: CGFloat = 22,
        hintGap: CGFloat = 8
    ) -> EditChromeLayout {
        let stageW = max(1, stageSize.width)
        let stageH = max(1, stageSize.height)
        let boxW = max(40, boxSize.width)
        let boxH = max(24, boxSize.height)
        let boxRight = boxCenter.x + boxW / 2
        let boxTop = boxCenter.y - boxH / 2
        let boxBottom = boxCenter.y + boxH / 2

        let isNearTop = boxTop < max(nearTopThreshold, max(0, topInset) + toolbarHeight + 6)
        let toolbarW = min(toolbarPreferredWidth, max(148, stageW - 8))
        let desiredToolbarLeft = boxW < toolbarW
            ? boxCenter.x - toolbarW / 2
            : boxRight - toolbarW
        let toolbarLeft = min(max(4, desiredToolbarLeft), max(4, stageW - toolbarW - 4))
        let toolbarCenterX = toolbarLeft + toolbarW / 2
        let toolbarFlushRight = boxW >= toolbarW && abs((toolbarLeft + toolbarW) - boxRight) < 6

        let toolbarGap: CGFloat = toolbarFlushRight ? -0.5 : 4
        let toolbarCenterY: CGFloat = isNearTop
            ? min(stageH - toolbarHeight / 2 - 2, boxBottom + toolbarHeight / 2 + toolbarGap)
            : max(toolbarHeight / 2 + 2, boxTop - toolbarHeight / 2 - toolbarGap)

        let pillX = min(max(64, boxCenter.x), max(64, stageW - 64))
        let maxHintBottomY = stageH - max(0, bottomInset) - 4 - hintPillHeight / 2
        let hintCenterY: CGFloat = {
            if isNearTop {
                let toolbarBottom = toolbarCenterY + toolbarHeight / 2
                return min(maxHintBottomY, toolbarBottom + hintGap + hintPillHeight / 2)
            }
            let belowBoxY = boxBottom + hintGap + hintPillHeight / 2
            if belowBoxY <= maxHintBottomY {
                return belowBoxY
            }
            let toolbarTop = toolbarCenterY - toolbarHeight / 2
            return max(hintPillHeight / 2 + 4, toolbarTop - hintGap - hintPillHeight / 2)
        }()

        let coordCenterY: CGFloat = isNearTop
            ? min(stageH - 18, boxBottom + 18)
            : max(18, boxTop - 18)

        return EditChromeLayout(
            isNearTop: isNearTop,
            toolbarWidth: toolbarW,
            toolbarCenter: CGPoint(x: toolbarCenterX, y: toolbarCenterY),
            toolbarFlushRight: toolbarFlushRight,
            hintCenter: CGPoint(x: pillX, y: hintCenterY),
            coordCenter: CGPoint(x: pillX, y: coordCenterY)
        )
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
