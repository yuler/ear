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

    /// Prefers a live-measured mini-player frame (which reflects iOS 26's bottom `.searchable` bar
    /// and any dynamic bottom chrome inside `NavigationStack`) and falls back to `miniBarFrame(...)`.
    public static func resolveMiniBarTargetRect(
        measuredFrame: CGRect?,
        screenSize: CGSize,
        safeAreaInsets: EdgeInsets,
        isRegularWidth: Bool
    ) -> CGRect {
        if let frame = measuredFrame,
           frame.origin.x.isFinite,
           frame.origin.y.isFinite,
           frame.size.width.isFinite,
           frame.size.height.isFinite,
           frame.width > 40,
           frame.height > 20 {
            return frame
        }
        return miniBarFrame(
            screenSize: screenSize,
            safeAreaInsets: safeAreaInsets,
            isRegularWidth: isRegularWidth
        )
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

        return CardGeometry(
            rect: rect,
            cornerRadius: cornerRadius,
            scrimOpacity: scrimOpacity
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

        // Fade out detail controls immediately and fade out studio pane + backdrop early,
        // leaving only the video stage traveling cleanly into the mini-player thumbnail slot.
        let detailChromeOpacity = Double(clamp01(1.0 - p * 4.5))
        let studioPaneOpacity = contentOpacity(progress: p)
        let miniChromeOpacity = miniBarRevealOpacity(progress: p)

        return VideoStageGeometry(
            rect: rect,
            cornerRadius: cornerRadius,
            detailChromeOpacity: detailChromeOpacity,
            studioPaneOpacity: studioPaneOpacity,
            miniChromeOpacity: miniChromeOpacity
        )
    }

    /// Opacity for revealing the underlying home `MiniPlayerBarView` during the final stage of
    /// landing so the morphing video stage drops cleanly into its bottom-left thumbnail slot.
    public static func miniBarRevealOpacity(progress rawProgress: CGFloat) -> Double {
        let p = clamp01(rawProgress)
        return Double(clamp01((p - 0.65) / 0.35))
    }

    /// Opacity of the studio pane and in-place backdrop: gone by `contentFadeEndProgress`
    /// so only the video stage travels during a collapse.
    public static let contentFadeEndProgress: CGFloat = 0.3

    public static func contentOpacity(progress rawProgress: CGFloat) -> Double {
        Double(clamp01(1.0 - clamp01(rawProgress) / contentFadeEndProgress))
    }

    /// Resolves the video stage rect/corner and layer opacities inside the morphing card for
    /// either target: the mini-player thumbnail slot or the whole tapped home card (`cardSize`).
    public static func detailMorphGeometry(
        progress rawProgress: CGFloat,
        isMiniPlayerMorph: Bool,
        expandedStageRect: CGRect,
        cardSize: CGSize
    ) -> VideoStageGeometry {
        let p = clamp01(rawProgress)
        guard p > 0.001 else {
            return VideoStageGeometry(
                rect: expandedStageRect,
                cornerRadius: 0,
                detailChromeOpacity: 1,
                studioPaneOpacity: 1,
                miniChromeOpacity: 0
            )
        }
        if isMiniPlayerMorph {
            return videoStageGeometry(progress: p, expandedStageRect: expandedStageRect)
        }
        let cardRect = CGRect(x: 0, y: 0, width: max(1, cardSize.width), height: max(1, cardSize.height))
        return VideoStageGeometry(
            rect: lerp(expandedStageRect, cardRect, t: p),
            cornerRadius: lerp(0, sourceCardCornerRadius, t: p),
            detailChromeOpacity: Double(clamp01(1.0 - p * 3.5)),
            studioPaneOpacity: contentOpacity(progress: p),
            miniChromeOpacity: 0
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
