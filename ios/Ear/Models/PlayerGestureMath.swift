import CoreGraphics
import Foundation

public enum DoubleTapSeekZone: Equatable, Sendable {
    case backward
    case center
    case forward
}

public enum FullscreenVerticalControlSide: Equatable, Sendable {
    case brightness
    case volume
}

/// Pure math for YouTube-style player gestures and fullscreen brightness/volume sliders.
public enum PlayerGestureMath {
    public static let seekDeltaSeconds: Double = 10.0
    public static let doubleTapZoneRatio: CGFloat = 1.0 / 3.0
    public static let fullscreenVerticalTravel: CGFloat = 220.0

    public static func doubleTapZone(locationX: CGFloat, width: CGFloat) -> DoubleTapSeekZone {
        guard width > 0 else { return .center }
        let ratio = locationX / width
        if ratio < doubleTapZoneRatio {
            return .backward
        }
        if ratio > (1.0 - doubleTapZoneRatio) {
            return .forward
        }
        return .center
    }

    public static func clampedSeekTarget(current: Double, delta: Double, duration: Double) -> Double {
        let raw = current + delta
        guard raw.isFinite else { return 0 }
        if duration.isFinite, duration > 0 {
            return min(duration, max(0, raw))
        }
        return max(0, raw)
    }

    public static func fullscreenVerticalSide(locationX: CGFloat, width: CGFloat) -> FullscreenVerticalControlSide {
        guard width > 0 else { return .volume }
        return locationX < (width * 0.5) ? .brightness : .volume
    }

    /// Same left (brightness) / right (volume) split, for a start location captured in global
    /// coordinates. `containerGlobalMinX` is the container's global origin x, so landscape
    /// safe-area insets are removed before comparing against the container midpoint.
    public static func fullscreenVerticalSide(
        globalLocationX: CGFloat,
        containerGlobalMinX: CGFloat,
        containerWidth: CGFloat
    ) -> FullscreenVerticalControlSide {
        fullscreenVerticalSide(locationX: globalLocationX - containerGlobalMinX, width: containerWidth)
    }

    /// Dragging up (`translationY < 0`) increases level; dragging down decreases it.
    public static func adjustedLevel(
        startLevel: Float,
        translationY: CGFloat,
        travelDistance: CGFloat = fullscreenVerticalTravel
    ) -> Float {
        guard travelDistance > 0 else { return min(1, max(0, startLevel)) }
        let delta = Float(-translationY / travelDistance)
        return min(1, max(0, startLevel + delta))
    }
}

/// Pure math & persistence for the mobile draggable video/subtitle height split.
public enum PlayerStageHeightMath {
    public static let minVideoHeight: CGFloat = 110
    public static let maxLandscapeHeightRatio: CGFloat = 0.55
    public static let maxPortraitHeightRatio: CGFloat = 0.65
    public static let compactControlsThreshold: CGFloat = 155

    private static let landscapeKey = "ear.player.customVideoHeight.landscape"
    private static let portraitKey = "ear.player.customVideoHeight.portrait"

    public static func naturalHeight(forWidth width: CGFloat, mediaAspect: Double?) -> CGFloat {
        let w = max(0, width)
        if let aspect = mediaAspect, aspect.isFinite, aspect > 0 {
            return (w / CGFloat(aspect)).rounded()
        }
        return (w * 9.0 / 16.0).rounded()
    }

    public static func maxVideoHeight(
        for containerHeight: CGFloat,
        containerWidth: CGFloat = 0,
        mediaAspect: Double? = nil
    ) -> CGFloat {
        let isPortrait = PlayerLayoutMath.isPortraitMedia(mediaAspect)
        let ratio = isPortrait ? maxPortraitHeightRatio : maxLandscapeHeightRatio
        let ratioCap = max(minVideoHeight, floor(max(0, containerHeight) * ratio))
        guard containerWidth > 0 else { return ratioCap }
        let natural = naturalHeight(forWidth: containerWidth, mediaAspect: mediaAspect)
        return max(minVideoHeight, min(natural, ratioCap))
    }

    public static func clampHeight(
        _ proposed: CGFloat,
        containerHeight: CGFloat,
        containerWidth: CGFloat = 0,
        mediaAspect: Double? = nil
    ) -> CGFloat {
        let upper = maxVideoHeight(
            for: containerHeight,
            containerWidth: containerWidth,
            mediaAspect: mediaAspect
        )
        return min(upper, max(minVideoHeight, proposed.rounded()))
    }

    public static func isCompactControls(videoHeight: CGFloat) -> Bool {
        videoHeight < compactControlsThreshold
    }

    public static func loadPreferredHeight(
        isPortraitVideo: Bool,
        defaults: UserDefaults = .standard
    ) -> CGFloat? {
        let key = isPortraitVideo ? portraitKey : landscapeKey
        guard let num = defaults.object(forKey: key) as? NSNumber else { return nil }
        let val = CGFloat(num.doubleValue)
        return val >= minVideoHeight ? val : nil
    }

    public static func savePreferredHeight(
        _ height: CGFloat,
        isPortraitVideo: Bool,
        defaults: UserDefaults = .standard
    ) {
        let key = isPortraitVideo ? portraitKey : landscapeKey
        defaults.set(Double(height.rounded()), forKey: key)
    }

    public static func clearPreferredHeight(
        isPortraitVideo: Bool,
        defaults: UserDefaults = .standard
    ) {
        let key = isPortraitVideo ? portraitKey : landscapeKey
        defaults.removeObject(forKey: key)
    }
}
