import CoreGraphics
import SwiftUI

/// Pure geometry math for the detail <-> mini-player (YouTube-style video-anchored)
/// and home-card <-> detail morphing transitions.
public enum PlayerMorphTransitionMath {
    public static let miniBarHeight: CGFloat = 66.5
    public static let miniBarMaxWidth: CGFloat = 460
    public static let miniBarHorizontalPadding: CGFloat = 12
    public static let miniBarBottomPadding: CGFloat = 10
    public static let miniBarCornerRadius: CGFloat = 14
    public static let sourceCardCornerRadius: CGFloat = 12

    /// Relative thumbnail slot inside `MiniPlayerBarView` (2.5pt progress bar + 8pt top pad, 10pt leading pad).
    public static let miniThumbSlot = CGRect(x: 10, y: 10.5, width: 84, height: 48)
    public static let miniThumbCornerRadius: CGFloat = 8

    public struct CardGeometry: Equatable {
        public let rect: CGRect
        public let cornerRadius: CGFloat
        public let scrimOpacity: Double
        public let shadowOpacity: Double
    }

    public struct VideoStageGeometry: Equatable {
        public let rect: CGRect
        public let cornerRadius: CGFloat
        public let detailChromeOpacity: Double
        public let studioPaneOpacity: Double
        public let miniChromeOpacity: Double
    }

    /// Computes the exact frame of `MiniPlayerBarView` in edge-to-edge screen coordinates.
    public static func miniBarFrame(
        screenSize: CGSize,
        safeAreaInsets: EdgeInsets,
        isRegularWidth: Bool
    ) -> CGRect {
        let fullW = max(1, screenSize.width)
        let fullH = max(1, screenSize.height)
        let availableW = max(120, fullW - miniBarHorizontalPadding * 2)
        let width = min(isRegularWidth ? miniBarMaxWidth : availableW, availableW)
        let x = (fullW - width) * 0.5
        let y = max(0, fullH - safeAreaInsets.bottom - miniBarBottomPadding - miniBarHeight)
        return CGRect(x: x, y: y, width: width, height: miniBarHeight)
    }

    /// Interpolates the outer detail card container between full screen (`p = 0`)
    /// and the collapsed target rect (`p = 1`, either mini-player bar or tapped home card).
    public static func cardGeometry(
        progress rawProgress: CGFloat,
        screenSize: CGSize,
        safeAreaInsets: EdgeInsets,
        isRegularWidth: Bool,
        targetRect: CGRect? = nil,
        targetCornerRadius: CGFloat? = nil,
        horizontalDragOffset: CGFloat = 0
    ) -> CardGeometry {
        let p = clamp01(rawProgress)
        let fullW = max(1, screenSize.width)
        let fullH = max(1, screenSize.height)
        let fullRect = CGRect(x: 0, y: 0, width: fullW, height: fullH)
        let resolvedTarget = targetRect ?? miniBarFrame(
            screenSize: screenSize,
            safeAreaInsets: safeAreaInsets,
            isRegularWidth: isRegularWidth
        )
        let resolvedCorner = targetCornerRadius ?? (targetRect == nil ? miniBarCornerRadius : sourceCardCornerRadius)

        var rect = lerp(fullRect, resolvedTarget, t: p)
        // Smoothly damp any interactive horizontal drag nudge as p -> 1 so release never jumps.
        let dragContribution = horizontalDragOffset * (1.0 - p)
        rect.origin.x += dragContribution

        // Start rounding corners smoothly as soon as the container detaches from screen edges.
        let cornerRadius: CGFloat = p <= 0.001
            ? 0
            : lerp(28, resolvedCorner, t: p) * min(1, p / 0.08)

        let scrimOpacity = Double(max(0, 1.0 - p * 1.35)) * 0.44
        let shadowOpacity = p > 0.005 ? Double(min(1, p * 4.0)) * 0.28 : 0

        return CardGeometry(
            rect: rect,
            cornerRadius: cornerRadius,
            scrimOpacity: scrimOpacity,
            shadowOpacity: shadowOpacity
        )
    }

    /// Interpolates the live video stage inside the morphing card from its full detail stage rect (`p = 0`)
    /// directly into the mini-player's left thumbnail slot (`p = 1`).
    public static func videoStageGeometry(
        progress rawProgress: CGFloat,
        expandedStageRect: CGRect
    ) -> VideoStageGeometry {
        let p = clamp01(rawProgress)
        let rect = lerp(expandedStageRect, miniThumbSlot, t: p)
        let cornerRadius: CGFloat = p <= 0.001 ? 0 : lerp(0, miniThumbCornerRadius, t: p)

        // Fade out detail controls immediately, fade out studio pane in the first half,
        // and reveal mini-player right-hand chrome in the second half.
        let detailChromeOpacity = Double(clamp01(1.0 - p * 4.5))
        let studioPaneOpacity = Double(clamp01(1.0 - p * 2.4))
        let miniChromeOpacity = Double(clamp01((p - 0.36) / 0.56))

        return VideoStageGeometry(
            rect: rect,
            cornerRadius: cornerRadius,
            detailChromeOpacity: detailChromeOpacity,
            studioPaneOpacity: studioPaneOpacity,
            miniChromeOpacity: miniChromeOpacity
        )
    }

    public static func clamp01(_ value: CGFloat) -> CGFloat {
        min(1, max(0, value))
    }

    public static func lerp(_ a: CGFloat, _ b: CGFloat, t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    public static func lerp(_ a: CGRect, _ b: CGRect, t: CGFloat) -> CGRect {
        CGRect(
            x: lerp(a.origin.x, b.origin.x, t: t),
            y: lerp(a.origin.y, b.origin.y, t: t),
            width: max(1, lerp(a.size.width, b.size.width, t: t)),
            height: max(1, lerp(a.size.height, b.size.height, t: t))
        )
    }
}
