import XCTest
@testable import Ear

final class PlayerLayoutMathTests: XCTestCase {
    // MARK: - AdaptiveDevicePosture

    func testPostureClassificationMatchesAllSixPrototypeDevicesAndStandardIphone() {
        // iPad 11" Landscape (1194×834, R×R)
        XCTAssertEqual(
            AdaptiveDevicePosture.resolve(width: 1194, height: 834, isRegularHorizontal: true, isCompactVertical: false),
            .ipadLandscape
        )
        // iPad 11" Portrait (834×1194, R×R)
        XCTAssertEqual(
            AdaptiveDevicePosture.resolve(width: 834, height: 1194, isRegularHorizontal: true, isCompactVertical: false),
            .ipadPortrait
        )
        // iPad Split View narrow (420×834, C×R)
        XCTAssertEqual(
            AdaptiveDevicePosture.resolve(width: 420, height: 834, isRegularHorizontal: false, isCompactVertical: false),
            .compact
        )
        // iPhone Duo Inner Landscape (951×669, R×C)
        XCTAssertEqual(
            AdaptiveDevicePosture.resolve(width: 951, height: 669, isRegularHorizontal: true, isCompactVertical: true),
            .duoInnerLandscape
        )
        // iPhone Duo Inner Portrait (669×951, R×R)
        XCTAssertEqual(
            AdaptiveDevicePosture.resolve(width: 669, height: 951, isRegularHorizontal: true, isCompactVertical: false),
            .duoInnerPortrait
        )
        // iPhone Duo Outer Cover (466×678, C×R)
        XCTAssertEqual(
            AdaptiveDevicePosture.resolve(width: 466, height: 678, isRegularHorizontal: false, isCompactVertical: false),
            .duoOuterCompact
        )
        // Standard iPhone Portrait (393×852, C×R)
        XCTAssertEqual(
            AdaptiveDevicePosture.resolve(width: 393, height: 852, isRegularHorizontal: false, isCompactVertical: false),
            .compact
        )
        // Standard iPhone Pro Max Landscape (932×430, R×C) — must stay compact due to min-height guard
        XCTAssertEqual(
            AdaptiveDevicePosture.resolve(width: 932, height: 430, isRegularHorizontal: true, isCompactVertical: true),
            .compact
        )
    }

    // MARK: - HomeLayoutMetrics

    func testHomeLayoutMetricsMatchPrototypeMatrix() {
        let ipadLand = HomeLayoutMetrics.resolve(for: .ipadLandscape)
        XCTAssertEqual(ipadLand.bentoHeroRatio, 0.60)
        XCTAssertEqual(ipadLand.gridColumns, 4)
        XCTAssertEqual(ipadLand.listColumns, 2)
        XCTAssertEqual(ipadLand.soloHeroMaxWidth, 820)
        XCTAssertTrue(ipadLand.heroStyle.isHorizontal)

        let duoLand = HomeLayoutMetrics.resolve(for: .duoInnerLandscape)
        XCTAssertEqual(duoLand.bentoHeroRatio, 0.50)
        XCTAssertEqual(duoLand.gridColumns, 3)
        XCTAssertEqual(duoLand.listColumns, 2)
        XCTAssertEqual(duoLand.soloHeroMaxWidth, 680)

        let ipadPort = HomeLayoutMetrics.resolve(for: .ipadPortrait)
        XCTAssertNil(ipadPort.bentoHeroRatio)
        XCTAssertEqual(ipadPort.stackedSyncColumns, 2)
        XCTAssertEqual(ipadPort.gridColumns, 3)
        XCTAssertEqual(ipadPort.listColumns, 1)

        let duoPort = HomeLayoutMetrics.resolve(for: .duoInnerPortrait)
        XCTAssertNil(duoPort.bentoHeroRatio)
        XCTAssertEqual(duoPort.stackedSyncColumns, 2)
        XCTAssertEqual(duoPort.gridColumns, 3)
        XCTAssertEqual(duoPort.listColumns, 1)

        let duoOuter = HomeLayoutMetrics.resolve(for: .duoOuterCompact)
        XCTAssertTrue(duoOuter.heroStyle.isHorizontal)
        XCTAssertTrue(duoOuter.isCompactOuter)
        XCTAssertEqual(duoOuter.gridColumns, 2)
        XCTAssertEqual(duoOuter.listColumns, 1)

        let compact = HomeLayoutMetrics.resolve(for: .compact)
        XCTAssertEqual(compact.heroStyle, .vertical)
        XCTAssertEqual(compact.gridColumns, 2)
        XCTAssertEqual(compact.listColumns, 1)
    }

    // MARK: - PlayerLayoutMath

    func testIpadLandscape169Uses5842SplitWithLeftInspectorAndLeftDock() {
        let layout = PlayerLayoutMath.computeLayout(
            width: 1194,
            height: 786,
            topSafeArea: 24,
            bottomSafeArea: 24,
            isRegularHorizontal: true,
            isCompactVertical: false,
            mediaAspect: 16.0 / 9.0
        )
        XCTAssertEqual(layout.posture, .ipadLandscape)
        XCTAssertEqual(layout.mode, .side)
        XCTAssertTrue(layout.canToggleLayout)
        XCTAssertEqual(layout.inspectorPlacement, .leftBelowVideo)
        XCTAssertEqual(layout.dockPlacement, .leftColumnBottom)
        XCTAssertEqual(layout.mainWidth, (1194 * 0.58).rounded())
        XCTAssertEqual(layout.subtitleWidth, 1194 - layout.mainWidth)
        XCTAssertEqual(layout.videoWidth, layout.mainWidth)
        XCTAssertEqual(layout.videoHeight, (layout.mainWidth * 9.0 / 16.0).rounded())
    }

    func testIpadLandscape916Uses4456SplitWithRightInspectorAboveTranscript() {
        let layout = PlayerLayoutMath.computeLayout(
            width: 1194,
            height: 786,
            topSafeArea: 24,
            bottomSafeArea: 24,
            isRegularHorizontal: true,
            isCompactVertical: false,
            mediaAspect: 9.0 / 16.0
        )
        XCTAssertEqual(layout.posture, .ipadLandscape)
        XCTAssertEqual(layout.mode, .side)
        XCTAssertEqual(layout.inspectorPlacement, .rightAboveTranscript)
        XCTAssertEqual(layout.dockPlacement, .leftColumnBottom)
        XCTAssertEqual(layout.mainWidth, (1194 * 0.44).rounded())
        XCTAssertEqual(layout.subtitleWidth, 1194 - layout.mainWidth)
        XCTAssertEqual(layout.videoHeight, 786 - PlayerLayoutMath.standardDockHeight)
    }

    func testDuoInnerLandscapeStays5050CreaseAlignedForBoth169And916() {
        let layout169 = PlayerLayoutMath.computeLayout(
            width: 951,
            height: 621,
            topSafeArea: 24,
            bottomSafeArea: 24,
            isRegularHorizontal: true,
            isCompactVertical: true,
            mediaAspect: 16.0 / 9.0
        )
        XCTAssertEqual(layout169.posture, .duoInnerLandscape)
        XCTAssertEqual(layout169.mode, .side)
        XCTAssertEqual(layout169.mainWidth, 476)
        XCTAssertEqual(layout169.subtitleWidth, 475)
        XCTAssertEqual(layout169.inspectorPlacement, .leftBelowVideo)

        let layout916 = PlayerLayoutMath.computeLayout(
            width: 951,
            height: 621,
            topSafeArea: 24,
            bottomSafeArea: 24,
            isRegularHorizontal: true,
            isCompactVertical: true,
            mediaAspect: 9.0 / 16.0
        )
        XCTAssertEqual(layout916.posture, .duoInnerLandscape)
        XCTAssertEqual(layout916.mainWidth, 476)
        XCTAssertEqual(layout916.subtitleWidth, 475)
        XCTAssertEqual(layout916.inspectorPlacement, .rightAboveTranscript)
    }

    func testManualStackedOverrideWorksOnWideLandscape() {
        let layout = PlayerLayoutMath.computeLayout(
            width: 1194,
            height: 786,
            topSafeArea: 24,
            bottomSafeArea: 24,
            isRegularHorizontal: true,
            isCompactVertical: false,
            mediaAspect: 16.0 / 9.0,
            modeOverride: .stacked
        )
        XCTAssertEqual(layout.mode, .stacked)
        XCTAssertTrue(layout.canToggleLayout)
        XCTAssertEqual(layout.inspectorPlacement, .belowVideo)
        XCTAssertEqual(layout.dockPlacement, .fullWidthBottom)
        XCTAssertEqual(layout.videoWidth, 1194)
    }

    func testIpadPortraitUsesVerticalFlowFor169AndTopBandFor916() {
        let layout169 = PlayerLayoutMath.computeLayout(
            width: 834,
            height: 1146,
            topSafeArea: 24,
            bottomSafeArea: 24,
            isRegularHorizontal: true,
            isCompactVertical: false,
            mediaAspect: 16.0 / 9.0
        )
        XCTAssertEqual(layout169.posture, .ipadPortrait)
        XCTAssertEqual(layout169.mode, .stacked)
        XCTAssertFalse(layout169.canToggleLayout)
        XCTAssertEqual(layout169.inspectorPlacement, .belowVideo)
        XCTAssertEqual(layout169.dockPlacement, .fullWidthBottom)
        XCTAssertEqual(layout169.videoHeight, (834 * 9.0 / 16.0).rounded())

        let layout916 = PlayerLayoutMath.computeLayout(
            width: 834,
            height: 1146,
            topSafeArea: 24,
            bottomSafeArea: 24,
            isRegularHorizontal: true,
            isCompactVertical: false,
            mediaAspect: 9.0 / 16.0
        )
        XCTAssertEqual(layout916.inspectorPlacement, .besideVideoTopBand)
        XCTAssertEqual(layout916.videoWidth, (834 * 0.42).rounded())
        XCTAssertEqual(layout916.topBandHeight, (834 * 9.0 / 16.0).rounded())
    }

    func testDuoInnerPortraitAvoidsHorizontalCreaseForBoth169And916() {
        let topSafe: CGFloat = 28
        let bottomSafe: CGFloat = 20
        let safeH: CGFloat = 951 - topSafe - bottomSafe
        let upperHalfMax: CGFloat = floor(951 * 0.5 - topSafe) // 447pt

        let layout169 = PlayerLayoutMath.computeLayout(
            width: 669,
            height: safeH,
            topSafeArea: topSafe,
            bottomSafeArea: bottomSafe,
            isRegularHorizontal: true,
            isCompactVertical: false,
            mediaAspect: 16.0 / 9.0
        )
        XCTAssertEqual(layout169.posture, .duoInnerPortrait)
        XCTAssertLessThanOrEqual(layout169.videoHeight, upperHalfMax)
        XCTAssertEqual(layout169.inspectorPlacement, .belowVideo)

        let layout916 = PlayerLayoutMath.computeLayout(
            width: 669,
            height: safeH,
            topSafeArea: topSafe,
            bottomSafeArea: bottomSafe,
            isRegularHorizontal: true,
            isCompactVertical: false,
            mediaAspect: 9.0 / 16.0
        )
        XCTAssertEqual(layout916.inspectorPlacement, .besideVideoTopBand)
        XCTAssertLessThanOrEqual(layout916.topBandHeight, upperHalfMax)
        XCTAssertEqual(layout916.videoWidth, (669 * 0.44).rounded())
    }

    func testDuoOuterCompactCapsVideoAt30PercentFor169And33PercentFor916() {
        let layout169 = PlayerLayoutMath.computeLayout(
            width: 466,
            height: 630,
            topSafeArea: 28,
            bottomSafeArea: 20,
            isRegularHorizontal: false,
            isCompactVertical: false,
            mediaAspect: 16.0 / 9.0
        )
        XCTAssertEqual(layout169.posture, .duoOuterCompact)
        XCTAssertTrue(layout169.isCompactHeight)
        XCTAssertFalse(layout169.isDualStudio)
        XCTAssertEqual(layout169.videoHeight, floor(630 * 0.30))

        let layout916 = PlayerLayoutMath.computeLayout(
            width: 466,
            height: 630,
            topSafeArea: 28,
            bottomSafeArea: 20,
            isRegularHorizontal: false,
            isCompactVertical: false,
            mediaAspect: 9.0 / 16.0
        )
        XCTAssertEqual(layout916.videoHeight, floor(630 * 0.33))
    }

    func testStandardIphoneLandscapeStaysCompact() {
        let layout = PlayerLayoutMath.computeLayout(
            width: 932,
            height: 390,
            topSafeArea: 0,
            bottomSafeArea: 21,
            isRegularHorizontal: true,
            isCompactVertical: true,
            mediaAspect: 16.0 / 9.0
        )
        XCTAssertEqual(layout.posture, .compact)
        XCTAssertEqual(layout.mode, .stacked)
        XCTAssertFalse(layout.isDualStudio)
        XCTAssertTrue(layout.isCompactHeight)
    }

    func testHiddenSubtitlesExpandsVideoStageAndHidesLayoutToggle() {
        let ipadLand = PlayerLayoutMath.computeLayout(
            width: 1194,
            height: 786,
            topSafeArea: 24,
            bottomSafeArea: 24,
            isRegularHorizontal: true,
            isCompactVertical: false,
            mediaAspect: 16.0 / 9.0,
            showSubtitles: false
        )
        XCTAssertFalse(ipadLand.showSubtitles)
        XCTAssertFalse(ipadLand.canToggleLayout)
        XCTAssertEqual(ipadLand.subtitleWidth, 0)
        XCTAssertEqual(ipadLand.mainWidth, 1194)
        XCTAssertEqual(ipadLand.videoWidth, 1194)
        XCTAssertEqual(ipadLand.videoHeight, 786 - PlayerLayoutMath.standardDockHeight)

        let iphone = PlayerLayoutMath.computeLayout(
            width: 393,
            height: 759,
            topSafeArea: 59,
            bottomSafeArea: 34,
            isRegularHorizontal: false,
            isCompactVertical: false,
            mediaAspect: 16.0 / 9.0,
            showSubtitles: false
        )
        XCTAssertFalse(iphone.showSubtitles)
        XCTAssertEqual(iphone.subtitleWidth, 0)
        XCTAssertEqual(iphone.videoWidth, 393)
        XCTAssertEqual(iphone.videoHeight, 759 - PlayerLayoutMath.standardDockHeight)
    }

    func testMirrorSettingsShowSubtitlesDefaultsTrueWhenOmitted() throws {
        let legacyJSON = #"{"appearance":"dark","language":"en","backgroundSync":true,"libraryViewMode":"grid"}"#
        let decoded = try JSONDecoder().decode(MirrorSettings.self, from: Data(legacyJSON.utf8))
        XCTAssertTrue(decoded.showSubtitles)

        var updated = decoded
        updated.showSubtitles = false
        let roundTrip = try JSONDecoder().decode(MirrorSettings.self, from: JSONEncoder().encode(updated))
        XCTAssertFalse(roundTrip.showSubtitles)
    }
}
