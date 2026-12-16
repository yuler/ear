import Foundation

/// Normalized (0...100 percentage) rectangle for the hardcoded-subtitle blocker overlay.
public struct SubtitleBlockerRect: Codable, Equatable, Sendable {
    public static let defaultRect = SubtitleBlockerRect(x: 10, y: 78, width: 80, height: 14)

    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public enum BlockerDragMode: String, CaseIterable, Sendable {
    case move
    case n, s, e, w
    case nw, ne, sw, se
}

/// Pure geometry math for dragging, resizing, and nudging `SubtitleBlockerRect`.
/// Matches `desktop/ui/subtitleBlockerLogic.ts`.
public enum SubtitleBlockerMath {
    public static let minWidthPercent: Double = 6
    public static let minHeightPercent: Double = 2

    public static func clamped(_ rect: SubtitleBlockerRect) -> SubtitleBlockerRect {
        let w = max(minWidthPercent, min(100, rect.width))
        let h = max(minHeightPercent, min(100, rect.height))
        let x = max(0, min(100 - w, rect.x))
        let y = max(0, min(100 - h, rect.y))
        return SubtitleBlockerRect(
            x: roundTenths(x),
            y: roundTenths(y),
            width: roundTenths(w),
            height: roundTenths(h)
        )
    }

    public static func computeDeltaRect(
        mode: BlockerDragMode,
        initial: SubtitleBlockerRect,
        dxPoints: Double,
        dyPoints: Double,
        containerWidth: Double,
        containerHeight: Double
    ) -> SubtitleBlockerRect {
        let cw = max(100, containerWidth)
        let ch = max(50, containerHeight)
        let dx = (dxPoints / cw) * 100
        let dy = (dyPoints / ch) * 100

        var nx = initial.x
        var ny = initial.y
        var nw = initial.width
        var nh = initial.height

        if mode == .move {
            nx = max(0, min(100 - nw, initial.x + dx))
            ny = max(0, min(100 - nh, initial.y + dy))
        } else {
            let raw = mode.rawValue
            if raw.contains("w") {
                let potentialX = max(0, min(initial.x + initial.width - minWidthPercent, initial.x + dx))
                nw = initial.width - (potentialX - initial.x)
                nx = potentialX
            }
            if raw.contains("e") {
                nw = max(minWidthPercent, min(100 - initial.x, initial.width + dx))
            }
            if raw.contains("n") {
                let potentialY = max(0, min(initial.y + initial.height - minHeightPercent, initial.y + dy))
                nh = initial.height - (potentialY - initial.y)
                ny = potentialY
            }
            if raw.contains("s") {
                nh = max(minHeightPercent, min(100 - initial.y, initial.height + dy))
            }
        }

        return SubtitleBlockerRect(
            x: roundTenths(nx),
            y: roundTenths(ny),
            width: roundTenths(nw),
            height: roundTenths(nh)
        )
    }

    public static func nudge(
        _ rect: SubtitleBlockerRect,
        direction: NudgeDirection,
        delta: Double = 2
    ) -> SubtitleBlockerRect {
        var copy = rect
        switch direction {
        case .up:
            copy.y = max(0, roundTenths(rect.y - delta))
        case .down:
            copy.y = min(100 - rect.height, roundTenths(rect.y + delta))
        }
        return copy
    }

    public enum NudgeDirection: Sendable {
        case up
        case down
    }

    private static func roundTenths(_ value: Double) -> Double {
        (value * 10).rounded() / 10
    }
}
