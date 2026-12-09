import CoreGraphics
import Foundation

public enum PlayerLayoutMode: String, Equatable, Sendable {
    case stacked
    case side
}

public enum PlayerInspectorPlacement: String, Equatable, Sendable {
    /// Landscape 2-column split with 16:9 video: Inspector sits in the left column below Video and above Dock.
    case leftBelowVideo
    /// Landscape 2-column split with 9:16 portrait video: Inspector sits in the right column above Transcript.
    case rightAboveTranscript
    /// Portrait large screen (iPad / Duo Portrait) with 9:16 video: Video (left) and Inspector (right) share the top band.
    case besideVideoTopBand
    /// Vertical flow (16:9 portrait large screen, compact / Split View / Duo Outer, or manual stacked override).
    case belowVideo
}

public enum PlayerDockPlacement: String, Equatable, Sendable {
    /// Landscape 2-column split: Dock sits at the bottom of the left column so Transcript extends full height.
    case leftColumnBottom
    /// Stacked / vertical flow: Dock spans the full width at the bottom.
    case fullWidthBottom
}

public struct PlayerLayout: Equatable, Sendable {
    public let posture: AdaptiveDevicePosture
    public let mode: PlayerLayoutMode
    public let isDualStudio: Bool
    public let canToggleLayout: Bool
    public let isPortraitVideo: Bool
    public let inspectorPlacement: PlayerInspectorPlacement
    public let dockPlacement: PlayerDockPlacement
    public let mainWidth: CGFloat
    public let subtitleWidth: CGFloat
    public let videoWidth: CGFloat
    public let videoHeight: CGFloat
    public let topBandHeight: CGFloat
    public let rightInspectorMaxHeight: CGFloat
    public let isCompactHeight: Bool
    public let showSubtitles: Bool

    public init(
        posture: AdaptiveDevicePosture,
        mode: PlayerLayoutMode,
        isDualStudio: Bool,
        canToggleLayout: Bool,
        isPortraitVideo: Bool,
        inspectorPlacement: PlayerInspectorPlacement,
        dockPlacement: PlayerDockPlacement,
        mainWidth: CGFloat,
        subtitleWidth: CGFloat,
        videoWidth: CGFloat,
        videoHeight: CGFloat,
        topBandHeight: CGFloat,
        rightInspectorMaxHeight: CGFloat,
        isCompactHeight: Bool,
        showSubtitles: Bool = true
    ) {
        self.posture = posture
        self.mode = mode
        self.isDualStudio = isDualStudio
        self.canToggleLayout = canToggleLayout
        self.isPortraitVideo = isPortraitVideo
        self.inspectorPlacement = inspectorPlacement
        self.dockPlacement = dockPlacement
        self.mainWidth = mainWidth
        self.subtitleWidth = subtitleWidth
        self.videoWidth = videoWidth
        self.videoHeight = videoHeight
        self.topBandHeight = topBandHeight
        self.rightInspectorMaxHeight = rightInspectorMaxHeight
        self.isCompactHeight = isCompactHeight
        self.showSubtitles = showSubtitles
    }
}

/// Pure layout math for the Player / Study Studio screen across iPad, iPhone Duo, Split View, and iPhone.
public enum PlayerLayoutMath {
    public static let portraitAspectThreshold: Double = 0.95
    public static let standardDockHeight: CGFloat = 56
    public static let compactDockHeight: CGFloat = 50

    public static func isPortraitMedia(_ mediaAspect: Double?) -> Bool {
        guard let mediaAspect, mediaAspect.isFinite, mediaAspect > 0 else { return false }
        return mediaAspect < portraitAspectThreshold
    }

    public static func defaultMode(for posture: AdaptiveDevicePosture) -> PlayerLayoutMode {
        posture.isWideLandscape ? .side : .stacked
    }

    public static func computeLayout(
        width: CGFloat,
        height: CGFloat,
        topSafeArea: CGFloat = 0,
        bottomSafeArea: CGFloat = 0,
        isRegularHorizontal: Bool,
        isCompactVertical: Bool,
        mediaAspect: Double?,
        modeOverride: PlayerLayoutMode? = nil,
        customVideoHeight: CGFloat? = nil,
        showSubtitles: Bool = true
    ) -> PlayerLayout {
        let w = max(0, width)
        let h = max(0, height)
        let posture = AdaptiveDevicePosture.resolve(
            width: w,
            height: h + topSafeArea + bottomSafeArea,
            isRegularHorizontal: isRegularHorizontal,
            isCompactVertical: isCompactVertical
        )
        return computeLayout(
            posture: posture,
            width: w,
            height: h,
            topSafeArea: topSafeArea,
            bottomSafeArea: bottomSafeArea,
            mediaAspect: mediaAspect,
            modeOverride: modeOverride,
            customVideoHeight: customVideoHeight,
            showSubtitles: showSubtitles
        )
    }

    public static func computeLayout(
        posture: AdaptiveDevicePosture,
        width: CGFloat,
        height: CGFloat,
        topSafeArea: CGFloat = 0,
        bottomSafeArea: CGFloat = 0,
        mediaAspect: Double?,
        modeOverride: PlayerLayoutMode? = nil,
        customVideoHeight: CGFloat? = nil,
        showSubtitles: Bool = true
    ) -> PlayerLayout {
        let w = max(0, width)
        let h = max(0, height)
        let portraitVideo = isPortraitMedia(mediaAspect)
        let isCompactH = posture == .duoOuterCompact || h < 540
        let dockH = isCompactH ? compactDockHeight : standardDockHeight

        if !showSubtitles {
            return PlayerLayout(
                posture: posture,
                mode: .stacked,
                isDualStudio: false,
                canToggleLayout: false,
                isPortraitVideo: portraitVideo,
                inspectorPlacement: .belowVideo,
                dockPlacement: .fullWidthBottom,
                mainWidth: w,
                subtitleWidth: 0,
                videoWidth: w,
                videoHeight: max(0, h - dockH),
                topBandHeight: 0,
                rightInspectorMaxHeight: 0,
                isCompactHeight: isCompactH,
                showSubtitles: false
            )
        }

        let canToggle = posture.isWideLandscape
        let effectiveMode: PlayerLayoutMode = canToggle ? (modeOverride ?? .side) : .stacked
        let isDual = posture.isLargeScreen

        if canToggle && effectiveMode == .side {
            return computeSideLayout(
                posture: posture,
                width: w,
                height: h,
                dockHeight: dockH,
                isPortraitVideo: portraitVideo
            )
        }

        return computeStackedLayout(
            posture: posture,
            width: w,
            height: h,
            topSafeArea: topSafeArea,
            bottomSafeArea: bottomSafeArea,
            dockHeight: dockH,
            isDualStudio: isDual,
            canToggleLayout: canToggle,
            isPortraitVideo: portraitVideo,
            mediaAspect: mediaAspect,
            isCompactHeight: isCompactH,
            customVideoHeight: customVideoHeight
        )
    }

    private static func computeSideLayout(
        posture: AdaptiveDevicePosture,
        width: CGFloat,
        height: CGFloat,
        dockHeight: CGFloat,
        isPortraitVideo: Bool
    ) -> PlayerLayout {
        let leftRatio: CGFloat = {
            if posture == .duoInnerLandscape {
                // Strictly align to the 50% vertical crease for both 16:9 and 9:16 videos.
                return 0.50
            }
            return isPortraitVideo ? 0.44 : 0.58
        }()

        let mainW = (width * leftRatio).rounded()
        let subW = max(0, width - mainW)

        if isPortraitVideo {
            let videoH = max(0, height - dockHeight)
            let rightInspMax: CGFloat = posture == .duoInnerLandscape ? 210 : 248
            return PlayerLayout(
                posture: posture,
                mode: .side,
                isDualStudio: true,
                canToggleLayout: true,
                isPortraitVideo: true,
                inspectorPlacement: .rightAboveTranscript,
                dockPlacement: .leftColumnBottom,
                mainWidth: mainW,
                subtitleWidth: subW,
                videoWidth: mainW,
                videoHeight: videoH,
                topBandHeight: 0,
                rightInspectorMaxHeight: rightInspMax,
                isCompactHeight: false
            )
        }

        // 16:9 landscape video in left column: native 16:9 aspect (no letterbox bars),
        // capped so Inspector + Dock always retain comfortable room.
        let natural169 = (mainW * 9.0 / 16.0).rounded()
        let maxVideoH = floor(max(0, height - dockHeight) * 0.62)
        let videoH = min(natural169, maxVideoH)

        return PlayerLayout(
            posture: posture,
            mode: .side,
            isDualStudio: true,
            canToggleLayout: true,
            isPortraitVideo: false,
            inspectorPlacement: .leftBelowVideo,
            dockPlacement: .leftColumnBottom,
            mainWidth: mainW,
            subtitleWidth: subW,
            videoWidth: mainW,
            videoHeight: videoH,
            topBandHeight: 0,
            rightInspectorMaxHeight: 0,
            isCompactHeight: false
        )
    }

    private static func computeStackedLayout(
        posture: AdaptiveDevicePosture,
        width: CGFloat,
        height: CGFloat,
        topSafeArea: CGFloat,
        bottomSafeArea: CGFloat,
        dockHeight: CGFloat,
        isDualStudio: Bool,
        canToggleLayout: Bool,
        isPortraitVideo: Bool,
        mediaAspect: Double?,
        isCompactHeight: Bool,
        customVideoHeight: CGFloat? = nil
    ) -> PlayerLayout {
        let contentH = max(0, height - dockHeight)

        // Duo Inner Portrait: keep video (or 9:16 top band) strictly above the horizontal 50% crease.
        let totalScreenH = height + topSafeArea + bottomSafeArea
        let upperHalfCap = max(0, floor(totalScreenH * 0.5 - topSafeArea))

        if isDualStudio && isPortraitVideo {
            let bandH: CGFloat = {
                if posture == .duoInnerPortrait {
                    return min(upperHalfCap, floor(contentH * 0.52))
                }
                let natural169 = (width * 9.0 / 16.0).rounded()
                return min(natural169, floor(contentH * 0.45))
            }()
            let videoRatio: CGFloat = posture == .duoInnerPortrait ? 0.44 : 0.42
            let videoW = (width * videoRatio).rounded()
            return PlayerLayout(
                posture: posture,
                mode: .stacked,
                isDualStudio: true,
                canToggleLayout: canToggleLayout,
                isPortraitVideo: true,
                inspectorPlacement: .besideVideoTopBand,
                dockPlacement: .fullWidthBottom,
                mainWidth: width,
                subtitleWidth: max(0, width - videoW),
                videoWidth: videoW,
                videoHeight: bandH,
                topBandHeight: bandH,
                rightInspectorMaxHeight: bandH,
                isCompactHeight: isCompactHeight
            )
        }

        if isDualStudio {
            let natural169 = (width * 9.0 / 16.0).rounded()
            let capH: CGFloat = {
                if posture == .duoInnerPortrait {
                    return upperHalfCap
                }
                return floor(contentH * 0.45)
            }()
            let videoH = min(natural169, capH)
            return PlayerLayout(
                posture: posture,
                mode: .stacked,
                isDualStudio: true,
                canToggleLayout: canToggleLayout,
                isPortraitVideo: false,
                inspectorPlacement: .belowVideo,
                dockPlacement: .fullWidthBottom,
                mainWidth: width,
                subtitleWidth: width,
                videoWidth: width,
                videoHeight: videoH,
                topBandHeight: 0,
                rightInspectorMaxHeight: 0,
                isCompactHeight: isCompactHeight
            )
        }

        // Compact / Split View / Duo Outer / Standard iPhone
        let heightCapRatio: CGFloat = {
            if posture == .duoOuterCompact {
                return isPortraitVideo ? 0.33 : 0.30
            }
            return isPortraitVideo ? 0.36 : 0.38
        }()
        let maxVideoH = floor(height * heightCapRatio)
        let naturalH: CGFloat = {
            if let aspect = mediaAspect, aspect.isFinite, aspect > 0 {
                return (width / CGFloat(aspect)).rounded()
            }
            return (width * 9.0 / 16.0).rounded()
        }()
        let defaultVideoH = min(naturalH, maxVideoH)
        let videoH: CGFloat = {
            guard let customVideoHeight, customVideoHeight.isFinite else {
                return defaultVideoH
            }
            return PlayerStageHeightMath.clampHeight(customVideoHeight, containerHeight: height)
        }()

        return PlayerLayout(
            posture: posture,
            mode: .stacked,
            isDualStudio: false,
            canToggleLayout: false,
            isPortraitVideo: isPortraitVideo,
            inspectorPlacement: .belowVideo,
            dockPlacement: .fullWidthBottom,
            mainWidth: width,
            subtitleWidth: width,
            videoWidth: width,
            videoHeight: videoH,
            topBandHeight: 0,
            rightInspectorMaxHeight: 0,
            isCompactHeight: isCompactHeight
        )
    }
}
