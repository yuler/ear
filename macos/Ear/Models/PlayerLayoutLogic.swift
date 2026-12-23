import CoreGraphics
import Foundation

/// Auto-adaptive player layout math matching `desktop/views/playerLayout.ts`.
public enum PlayerLayoutLogic {
    /// Resolves whether the player should default to `.side` or `.stacked`
    /// based on media aspect ratio and window geometry.
    public static func resolvedLayout(
        override: PlayerLayoutMode?,
        previous: PlayerLayoutMode,
        mediaAspect: CGFloat?,
        windowSize: CGSize
    ) -> PlayerLayoutMode {
        if let override { return override }

        let width = max(1, windowSize.width)
        let height = max(1, windowSize.height)

        if let aspect = mediaAspect, aspect > 0 {
            if aspect < 0.95 && width >= 600 {
                return .side
            }
            return .stacked
        }

        // Unknown media aspect: use window aspect hysteresis (1.65 side / 1.55 stacked)
        let windowAspect = width / height
        if windowAspect >= 1.65 {
            return .side
        }
        if windowAspect <= 1.55 {
            return .stacked
        }
        return previous
    }

    /// Compact mode (`<= 860w` or `<= 600h`) hides secondary metadata like timestamps & notes.
    public static func isCompact(windowSize: CGSize) -> Bool {
        windowSize.width <= 860 || windowSize.height <= 600
    }

    /// Clamped side-by-side subtitle pane width (46% of window, clamped `360..560pt`, max 50%).
    public static func sidePaneWidth(for windowWidth: CGFloat) -> CGFloat {
        let half = windowWidth * 0.5
        let ideal = windowWidth * 0.46
        return min(half, max(320, min(560, ideal)))
    }
}
