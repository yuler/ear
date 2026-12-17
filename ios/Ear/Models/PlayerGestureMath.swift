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

    public static let multiTouchTapMaxDuration: TimeInterval = 0.35
    public static let multiTouchTapMaxTravel: CGFloat = 14.0
    public static let multiTouchTapRecognizerCooldown: TimeInterval = 0.08

    /// Determines whether an ended touch should trigger a single-tap fallback while another
    /// finger/palm is resting on the full-bleed stage (which causes UIKit's single-finger
    /// `UITapGestureRecognizer`s to stay in `.failed` until all touches lift).
    public static func shouldTriggerMultiTouchTapFallback(
        enabled: Bool,
        hadOtherTouch: Bool,
        duration: TimeInterval,
        maxTravel: CGFloat,
        inExcludedFrame: Bool,
        secondsSinceRecognizerAction: TimeInterval
    ) -> Bool {
        guard enabled,
              hadOtherTouch,
              !inExcludedFrame,
              duration >= 0,
              duration <= multiTouchTapMaxDuration,
              maxTravel <= multiTouchTapMaxTravel,
              secondsSinceRecognizerAction > multiTouchTapRecognizerCooldown else {
            return false
        }
        return true
    }
}

/// Pure math for independent fullscreen escape-hatch gestures (pinch-in & safe-area-aware left-edge swipe).
public enum FullscreenEscapeMath {
    public static let pinchExitScaleThreshold: CGFloat = 0.82
    public static let minVisualPinchScale: CGFloat = 0.86
    public static let pinchEnterScaleThreshold: CGFloat = 1.18
    public static let maxVisualPinchEnterScale: CGFloat = 1.08
    public static let minLeftEdgeWidth: CGFloat = 36
    public static let leadingSafeAreaExtraMargin: CGFloat = 24
    public static let maxVisualEdgeOffsetX: CGFloat = 28
    public static let minVisualEdgeScale: CGFloat = 0.92

    /// Widens the left-edge swipe zone in fullscreen so landscape notch/Dynamic Island safe areas
    /// never eat the entire swipe trigger band.
    public static func leftEdgeWidth(leadingSafeArea: CGFloat) -> CGFloat {
        max(minLeftEdgeWidth, max(0, leadingSafeArea) + leadingSafeAreaExtraMargin)
    }

    public static func isFullscreenLeftEdgeStart(locationX: CGFloat, leadingSafeArea: CGFloat) -> Bool {
        locationX >= 0 && locationX <= leftEdgeWidth(leadingSafeArea: leadingSafeArea)
    }

    public static func shouldExitForPinch(scale: CGFloat) -> Bool {
        scale.isFinite && scale > 0 && scale <= pinchExitScaleThreshold
    }

    public static func shouldEnterFullscreenForPinch(scale: CGFloat) -> Bool {
        scale.isFinite && scale >= pinchEnterScaleThreshold
    }

    /// Subtle damped scale while pinching inward in fullscreen (never enlarges above 1.0).
    public static func visualScale(forPinchScale rawScale: CGFloat) -> CGFloat {
        guard rawScale.isFinite, rawScale < 1.0 else { return 1.0 }
        let clamped = max(0.5, rawScale)
        let progress = min(1.0, max(0.0, (1.0 - clamped) / (1.0 - pinchExitScaleThreshold)))
        return 1.0 - (1.0 - minVisualPinchScale) * progress
    }

    /// Subtle damped scale while pinching outward inline (never shrinks below 1.0).
    public static func visualEnterScale(forPinchScale rawScale: CGFloat) -> CGFloat {
        guard rawScale.isFinite, rawScale > 1.0 else { return 1.0 }
        let clamped = min(1.5, rawScale)
        let progress = min(1.0, max(0.0, (clamped - 1.0) / (pinchEnterScaleThreshold - 1.0)))
        return 1.0 + (maxVisualPinchEnterScale - 1.0) * progress
    }

    /// Subtle horizontal nudge and scale while swiping right from the left edge in fullscreen.
    public static func visualEdgeSwipeFeedback(translationX: CGFloat) -> (scale: CGFloat, offsetX: CGFloat) {
        let clamped = max(0, translationX)
        let progress = min(1.0, clamped / 160.0)
        let scale = 1.0 - (1.0 - minVisualEdgeScale) * progress
        let offsetX = min(maxVisualEdgeOffsetX, clamped * 0.22)
        return (scale, offsetX)
    }
}

/// Pure math & persistence for the mobile draggable video/subtitle height split.
public enum PlayerStageHeightMath {
    public static let minVideoHeight: CGFloat = 120
    public static let maxLandscapeHeightRatio: CGFloat = 0.60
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
        return max(minVideoHeight, floor(max(0, containerHeight) * ratio))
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
