import CoreGraphics
import Foundation

public enum PlayerLayoutMode: String, Equatable, Sendable {
    case stacked
    case side
}

public struct PlayerLayout: Equatable, Sendable {
    public let mode: PlayerLayoutMode
    public let isDualStudio: Bool
    public let mainWidth: CGFloat
    public let subtitleWidth: CGFloat
    public let videoWidth: CGFloat
    public let videoHeight: CGFloat

    public init(
        mode: PlayerLayoutMode,
        isDualStudio: Bool,
        mainWidth: CGFloat,
        subtitleWidth: CGFloat,
        videoWidth: CGFloat,
        videoHeight: CGFloat
    ) {
        self.mode = mode
        self.isDualStudio = isDualStudio
        self.mainWidth = mainWidth
        self.subtitleWidth = subtitleWidth
        self.videoWidth = videoWidth
        self.videoHeight = videoHeight
    }
}

/// Pure layout math for the player page, mirroring `desktop/views/playerLayout.ts`.
public enum PlayerLayoutMath {
    public static let dualStudioMinWidth: CGFloat = 680
    public static let sideEnterRatio: CGFloat = 1.65
    public static let stackedEnterRatio: CGFloat = 1.55
    public static let portraitAspectThreshold: Double = 0.95

    public static func isDualStudio(width: CGFloat, isRegularHorizontal: Bool) -> Bool {
        isRegularHorizontal && width >= dualStudioMinWidth
    }

    public static func isPortraitMedia(_ mediaAspect: Double?) -> Bool {
        guard let mediaAspect, mediaAspect.isFinite, mediaAspect > 0 else { return false }
        return mediaAspect < portraitAspectThreshold
    }

    public static func nextLayoutMode(
        prev: PlayerLayoutMode,
        width: CGFloat,
        height: CGFloat
    ) -> PlayerLayoutMode {
        guard width > 0, height > 0 else { return prev }
        let ratio = width / height
        if ratio >= sideEnterRatio { return .side }
        if ratio <= stackedEnterRatio { return .stacked }
        return prev
    }

    /// Automatic layout selection:
    /// - Portrait videos use side-by-side whenever width >= 600pt.
    /// - Known landscape videos default to stacked so the dual-zone studio sits cleanly below.
    /// - Unknown aspect falls back to container aspect hysteresis.
    public static func resolveAutoLayoutMode(
        prev: PlayerLayoutMode,
        width: CGFloat,
        height: CGFloat,
        mediaAspect: Double?
    ) -> PlayerLayoutMode {
        if isPortraitMedia(mediaAspect) && width >= 600 {
            return .side
        }
        if let mediaAspect, mediaAspect.isFinite, mediaAspect >= portraitAspectThreshold {
            return .stacked
        }
        return nextLayoutMode(prev: prev, width: width, height: height)
    }

    /// Subtitle column width in side mode (landscape): 38% of width, clamped to 360...520.
    public static func sideSubtitleWidth(for width: CGFloat) -> CGFloat {
        clamp(width * 0.38, lo: 360, hi: 520).rounded()
    }

    /// Subtitle column width in side mode (portrait): 46% clamped to 360...560, never exceeding 50%.
    public static func portraitSubtitleWidth(for width: CGFloat) -> CGFloat {
        let half = floor(width * 0.5)
        let candidate = clamp(width * 0.46, lo: min(360, half), hi: 560).rounded()
        return min(half, candidate)
    }

    /// Compact (iPhone / narrow Split View) video height capped at 38% of available height.
    public static func compactVideoHeight(
        width: CGFloat,
        containerHeight: CGFloat,
        mediaAspect: Double?
    ) -> CGFloat {
        let w = max(0, width)
        let maxHeight = max(0, containerHeight * 0.38)
        guard let aspect = mediaAspect, aspect.isFinite, aspect > 0 else {
            return min(w * 9.0 / 16.0, maxHeight)
        }
        return min(w / CGFloat(aspect), maxHeight)
    }

    public static func computeLayout(
        mode: PlayerLayoutMode,
        isDualStudio: Bool,
        width: CGFloat,
        height: CGFloat,
        mediaAspect: Double?
    ) -> PlayerLayout {
        let w = max(0, width)
        let availH = max(0, height)

        if !isDualStudio {
            let vh = compactVideoHeight(width: w, containerHeight: availH, mediaAspect: mediaAspect)
            return PlayerLayout(
                mode: .stacked,
                isDualStudio: false,
                mainWidth: w,
                subtitleWidth: w,
                videoWidth: w,
                videoHeight: vh
            )
        }

        if mode == .side {
            let subW = isPortraitMedia(mediaAspect)
                ? min(portraitSubtitleWidth(for: w), w)
                : min(sideSubtitleWidth(for: w), w)
            let mainW = max(0, w - subW)
            return PlayerLayout(
                mode: .side,
                isDualStudio: true,
                mainWidth: mainW,
                subtitleWidth: subW,
                videoWidth: mainW,
                videoHeight: availH
            )
        }

        // Stacked dual studio: video takes up to 52% of height (or 16:9 width), leaving ~48% for dual-zone studio.
        let videoH = floor(min(w * 9.0 / 16.0, availH * 0.52))
        return PlayerLayout(
            mode: .stacked,
            isDualStudio: true,
            mainWidth: w,
            subtitleWidth: w,
            videoWidth: w,
            videoHeight: videoH
        )
    }

    private static func clamp(_ value: CGFloat, lo: CGFloat, hi: CGFloat) -> CGFloat {
        min(hi, max(lo, value))
    }
}
