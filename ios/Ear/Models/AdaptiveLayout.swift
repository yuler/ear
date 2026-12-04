import CoreGraphics
import Foundation

/// Pure geometric posture classification for iPad, iPhone Duo, Split View, and iPhone.
/// Uses window dimensions and Size Classes only (no device-model sniffing).
public enum AdaptiveDevicePosture: String, Equatable, Sendable {
    case ipadLandscape
    case ipadPortrait
    case duoInnerLandscape
    case duoInnerPortrait
    case duoOuterCompact
    case compact

    public var isWideLandscape: Bool {
        self == .ipadLandscape || self == .duoInnerLandscape
    }

    public var isLargePortrait: Bool {
        self == .ipadPortrait || self == .duoInnerPortrait
    }

    public var isLargeScreen: Bool {
        isWideLandscape || isLargePortrait
    }

    public var isDuoCreaseLandscape: Bool {
        self == .duoInnerLandscape
    }

    public var isDuoCreasePortrait: Bool {
        self == .duoInnerPortrait
    }

    /// Resolve posture from the current container dimensions and SwiftUI Size Classes.
    public static func resolve(
        width: CGFloat,
        height: CGFloat,
        isRegularHorizontal: Bool,
        isCompactVertical: Bool
    ) -> AdaptiveDevicePosture {
        let w = max(0, width)
        let h = max(0, height)
        guard w > 0, h > 0 else { return .compact }

        // Wide landscape split requires both sufficient width and sufficient height
        // so standard iPhone landscape (e.g. 932×430) stays compact.
        if w > h && w >= 820 && h >= 540 {
            if isCompactVertical || (h < 720 && w < 1060) {
                return .duoInnerLandscape
            }
            return .ipadLandscape
        }

        // Large portrait (iPad Portrait, Duo Inner Portrait).
        if w >= 600 && h >= 720 && (isRegularHorizontal || w >= 640) {
            if w < 740 && h < 1050 {
                return .duoInnerPortrait
            }
            return .ipadPortrait
        }

        // Short-wide outer display (e.g. iPhone Duo cover ~466×678).
        if w >= 420 && w < 600 && h > w && h <= 720 {
            return .duoOuterCompact
        }

        return .compact
    }
}

public enum HomeHeroStyle: Equatable, Sendable {
    case vertical
    case horizontal(height: CGFloat, fixedThumbWidth: CGFloat?)
    case compactHorizontal(height: CGFloat, fixedThumbWidth: CGFloat)

    public var isHorizontal: Bool {
        switch self {
        case .vertical: return false
        case .horizontal, .compactHorizontal: return true
        }
    }
}

/// Pure layout metrics for the Home (Library) screen across all postures.
public struct HomeLayoutMetrics: Equatable, Sendable {
    public let posture: AdaptiveDevicePosture
    public let horizontalPadding: CGFloat
    public let topPadding: CGFloat
    public let sectionSpacing: CGFloat
    public let contentMaxWidth: CGFloat?
    public let heroStyle: HomeHeroStyle
    /// Ratio of Hero width when Hero + Syncing share a horizontal Bento row (`nil` when stacked).
    public let bentoHeroRatio: CGFloat?
    public let bentoHeight: CGFloat?
    public let bentoSpacing: CGFloat
    /// Maximum width of Hero when displayed solo (no syncing items) on wide landscape.
    public let soloHeroMaxWidth: CGFloat?
    /// Number of columns for Syncing rows when stacked below Hero (or solo without Hero).
    public let stackedSyncColumns: Int
    public let gridColumns: Int
    public let gridSpacing: CGFloat
    public let listColumns: Int
    public let isCompactOuter: Bool

    public static func resolve(
        width: CGFloat,
        height: CGFloat,
        isRegularHorizontal: Bool,
        isCompactVertical: Bool
    ) -> HomeLayoutMetrics {
        let posture = AdaptiveDevicePosture.resolve(
            width: width,
            height: height,
            isRegularHorizontal: isRegularHorizontal,
            isCompactVertical: isCompactVertical
        )
        return resolve(for: posture)
    }

    public static func resolve(for posture: AdaptiveDevicePosture) -> HomeLayoutMetrics {
        switch posture {
        case .ipadLandscape:
            return HomeLayoutMetrics(
                posture: posture,
                horizontalPadding: 24,
                topPadding: 10,
                sectionSpacing: 18,
                contentMaxWidth: 1280,
                heroStyle: .horizontal(height: 196, fixedThumbWidth: nil),
                bentoHeroRatio: 0.60,
                bentoHeight: 196,
                bentoSpacing: 16,
                soloHeroMaxWidth: 820,
                stackedSyncColumns: 2,
                gridColumns: 4,
                gridSpacing: 14,
                listColumns: 2,
                isCompactOuter: false
            )
        case .duoInnerLandscape:
            return HomeLayoutMetrics(
                posture: posture,
                horizontalPadding: 20,
                topPadding: 8,
                sectionSpacing: 14,
                contentMaxWidth: nil,
                heroStyle: .horizontal(height: 174, fixedThumbWidth: 196),
                bentoHeroRatio: 0.50,
                bentoHeight: 174,
                bentoSpacing: 16,
                soloHeroMaxWidth: 680,
                stackedSyncColumns: 2,
                gridColumns: 3,
                gridSpacing: 12,
                listColumns: 2,
                isCompactOuter: false
            )
        case .ipadPortrait:
            return HomeLayoutMetrics(
                posture: posture,
                horizontalPadding: 24,
                topPadding: 10,
                sectionSpacing: 18,
                contentMaxWidth: 1200,
                heroStyle: .horizontal(height: 184, fixedThumbWidth: nil),
                bentoHeroRatio: nil,
                bentoHeight: nil,
                bentoSpacing: 16,
                soloHeroMaxWidth: nil,
                stackedSyncColumns: 2,
                gridColumns: 3,
                gridSpacing: 14,
                listColumns: 1,
                isCompactOuter: false
            )
        case .duoInnerPortrait:
            return HomeLayoutMetrics(
                posture: posture,
                horizontalPadding: 20,
                topPadding: 8,
                sectionSpacing: 14,
                contentMaxWidth: nil,
                heroStyle: .horizontal(height: 168, fixedThumbWidth: nil),
                bentoHeroRatio: nil,
                bentoHeight: nil,
                bentoSpacing: 14,
                soloHeroMaxWidth: nil,
                stackedSyncColumns: 2,
                gridColumns: 3,
                gridSpacing: 12,
                listColumns: 1,
                isCompactOuter: false
            )
        case .duoOuterCompact:
            return HomeLayoutMetrics(
                posture: posture,
                horizontalPadding: 16,
                topPadding: 8,
                sectionSpacing: 14,
                contentMaxWidth: nil,
                heroStyle: .compactHorizontal(height: 118, fixedThumbWidth: 152),
                bentoHeroRatio: nil,
                bentoHeight: nil,
                bentoSpacing: 12,
                soloHeroMaxWidth: nil,
                stackedSyncColumns: 1,
                gridColumns: 2,
                gridSpacing: 10,
                listColumns: 1,
                isCompactOuter: true
            )
        case .compact:
            return HomeLayoutMetrics(
                posture: posture,
                horizontalPadding: 16,
                topPadding: 8,
                sectionSpacing: 16,
                contentMaxWidth: nil,
                heroStyle: .vertical,
                bentoHeroRatio: nil,
                bentoHeight: nil,
                bentoSpacing: 12,
                soloHeroMaxWidth: nil,
                stackedSyncColumns: 1,
                gridColumns: 2,
                gridSpacing: 12,
                listColumns: 1,
                isCompactOuter: false
            )
        }
    }
}
