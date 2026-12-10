import XCTest
@testable import Ear

final class PlayerGestureMathTests: XCTestCase {
    func testDoubleTapZonesSplitStageIntoThirds() {
        XCTAssertEqual(PlayerGestureMath.doubleTapZone(locationX: 0, width: 300), .backward)
        XCTAssertEqual(PlayerGestureMath.doubleTapZone(locationX: 99, width: 300), .backward)
        XCTAssertEqual(PlayerGestureMath.doubleTapZone(locationX: 150, width: 300), .center)
        XCTAssertEqual(PlayerGestureMath.doubleTapZone(locationX: 201, width: 300), .forward)
        XCTAssertEqual(PlayerGestureMath.doubleTapZone(locationX: 300, width: 300), .forward)
        XCTAssertEqual(PlayerGestureMath.doubleTapZone(locationX: 10, width: 0), .center)
    }

    func testClampedSeekTargetBoundsToZeroAndDuration() {
        XCTAssertEqual(PlayerGestureMath.clampedSeekTarget(current: 5, delta: -10, duration: 120), 0)
        XCTAssertEqual(PlayerGestureMath.clampedSeekTarget(current: 115, delta: 10, duration: 120), 120)
        XCTAssertEqual(PlayerGestureMath.clampedSeekTarget(current: 40, delta: 10, duration: 120), 50)
        XCTAssertEqual(PlayerGestureMath.clampedSeekTarget(current: 40, delta: -10, duration: 0), 30)
    }

    func testFullscreenVerticalSideSplitsAtMidpoint() {
        XCTAssertEqual(PlayerGestureMath.fullscreenVerticalSide(locationX: 100, width: 400), .brightness)
        XCTAssertEqual(PlayerGestureMath.fullscreenVerticalSide(locationX: 199, width: 400), .brightness)
        XCTAssertEqual(PlayerGestureMath.fullscreenVerticalSide(locationX: 200, width: 400), .volume)
        XCTAssertEqual(PlayerGestureMath.fullscreenVerticalSide(locationX: 380, width: 400), .volume)
    }

    func testFullscreenVerticalSideConvertsGlobalStartXToContainerLocalX() {
        // Landscape iPhone: container inset by 59pt safe areas on each side, width 726.
        // Local midpoint is x = 363, which is global x = 422.
        let origin: CGFloat = 59
        let width: CGFloat = 726

        // Just left of the visual midpoint: brightness (raw global x 419 > width / 2 = 363 would be wrong).
        XCTAssertEqual(
            PlayerGestureMath.fullscreenVerticalSide(globalLocationX: 419, containerGlobalMinX: origin, containerWidth: width),
            .brightness
        )
        // Just right of the visual midpoint: volume.
        XCTAssertEqual(
            PlayerGestureMath.fullscreenVerticalSide(globalLocationX: 425, containerGlobalMinX: origin, containerWidth: width),
            .volume
        )
        // Exact visual midpoint belongs to volume, matching the local-coordinate rule.
        XCTAssertEqual(
            PlayerGestureMath.fullscreenVerticalSide(globalLocationX: origin + width / 2, containerGlobalMinX: origin, containerWidth: width),
            .volume
        )
        // No inset: identical to the local-coordinate overload.
        XCTAssertEqual(
            PlayerGestureMath.fullscreenVerticalSide(globalLocationX: 100, containerGlobalMinX: 0, containerWidth: 400),
            PlayerGestureMath.fullscreenVerticalSide(locationX: 100, width: 400)
        )
    }

    func testAdjustedLevelDragUpIncreasesAndClamps() {
        let up = PlayerGestureMath.adjustedLevel(startLevel: 0.5, translationY: -110, travelDistance: 220)
        XCTAssertEqual(up, 1.0, accuracy: 0.001)

        let down = PlayerGestureMath.adjustedLevel(startLevel: 0.5, translationY: 110, travelDistance: 220)
        XCTAssertEqual(down, 0.0, accuracy: 0.001)

        let clampedHigh = PlayerGestureMath.adjustedLevel(startLevel: 0.8, translationY: -200, travelDistance: 220)
        XCTAssertEqual(clampedHigh, 1.0, accuracy: 0.001)

        let clampedLow = PlayerGestureMath.adjustedLevel(startLevel: 0.2, translationY: 200, travelDistance: 220)
        XCTAssertEqual(clampedLow, 0.0, accuracy: 0.001)
    }

    func testStageHeightAllowsDownwardExpansionWithLetterboxingAndClampsBounds() {
        let containerH: CGFloat = 800
        let containerW: CGFloat = 393
        // 16:9 landscape video can expand downward up to 60% of container height = 480pt (letterboxed)
        XCTAssertEqual(
            PlayerStageHeightMath.maxVideoHeight(for: containerH, containerWidth: containerW, mediaAspect: 16.0 / 9.0),
            480
        )
        XCTAssertEqual(
            PlayerStageHeightMath.clampHeight(400, containerHeight: containerH, containerWidth: containerW, mediaAspect: 16.0 / 9.0),
            400
        )
        XCTAssertEqual(
            PlayerStageHeightMath.clampHeight(600, containerHeight: containerH, containerWidth: containerW, mediaAspect: 16.0 / 9.0),
            480
        )
        // 9:16 portrait video can expand up to 65% of container height = 520pt
        XCTAssertEqual(
            PlayerStageHeightMath.maxVideoHeight(for: containerH, containerWidth: containerW, mediaAspect: 9.0 / 16.0),
            520
        )
        XCTAssertEqual(
            PlayerStageHeightMath.clampHeight(600, containerHeight: containerH, containerWidth: containerW, mediaAspect: 9.0 / 16.0),
            520
        )
        // Minimum height clamp
        XCTAssertEqual(PlayerStageHeightMath.clampHeight(60, containerHeight: containerH), 120)
        XCTAssertEqual(PlayerStageHeightMath.clampHeight(180, containerHeight: containerH, containerWidth: containerW, mediaAspect: 16.0 / 9.0), 180)
        XCTAssertTrue(PlayerStageHeightMath.isCompactControls(videoHeight: 120))
        XCTAssertFalse(PlayerStageHeightMath.isCompactControls(videoHeight: 180))
    }

    func testStageHeightPersistenceSeparatesLandscapeAndPortrait() {
        let suiteName = "PlayerGestureMathTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertNil(PlayerStageHeightMath.loadPreferredHeight(isPortraitVideo: false, defaults: defaults))
        XCTAssertNil(PlayerStageHeightMath.loadPreferredHeight(isPortraitVideo: true, defaults: defaults))

        PlayerStageHeightMath.savePreferredHeight(160, isPortraitVideo: false, defaults: defaults)
        PlayerStageHeightMath.savePreferredHeight(340, isPortraitVideo: true, defaults: defaults)

        XCTAssertEqual(PlayerStageHeightMath.loadPreferredHeight(isPortraitVideo: false, defaults: defaults), 160)
        XCTAssertEqual(PlayerStageHeightMath.loadPreferredHeight(isPortraitVideo: true, defaults: defaults), 340)

        PlayerStageHeightMath.clearPreferredHeight(isPortraitVideo: false, defaults: defaults)
        XCTAssertNil(PlayerStageHeightMath.loadPreferredHeight(isPortraitVideo: false, defaults: defaults))
        XCTAssertEqual(PlayerStageHeightMath.loadPreferredHeight(isPortraitVideo: true, defaults: defaults), 340)
    }

    func testCustomVideoHeightAppliesToCompactPhoneLayoutAndClamps() {
        let layout = PlayerLayoutMath.computeLayout(
            width: 393,
            height: 760,
            topSafeArea: 59,
            bottomSafeArea: 34,
            isRegularHorizontal: false,
            isCompactVertical: false,
            mediaAspect: 16.0 / 9.0,
            customVideoHeight: 135
        )
        XCTAssertFalse(layout.isDualStudio)
        XCTAssertEqual(layout.videoHeight, 135)

        let clampedLow = PlayerLayoutMath.computeLayout(
            width: 393,
            height: 760,
            topSafeArea: 59,
            bottomSafeArea: 34,
            isRegularHorizontal: false,
            isCompactVertical: false,
            mediaAspect: 16.0 / 9.0,
            customVideoHeight: 40
        )
        XCTAssertEqual(clampedLow.videoHeight, PlayerStageHeightMath.minVideoHeight)

        let clampedHighLandscape = PlayerLayoutMath.computeLayout(
            width: 393,
            height: 760,
            topSafeArea: 59,
            bottomSafeArea: 34,
            isRegularHorizontal: false,
            isCompactVertical: false,
            mediaAspect: 16.0 / 9.0,
            customVideoHeight: 520
        )
        XCTAssertEqual(
            clampedHighLandscape.videoHeight,
            PlayerStageHeightMath.maxVideoHeight(for: 760, containerWidth: 393, mediaAspect: 16.0 / 9.0)
        )

        let expandedLandscape = PlayerLayoutMath.computeLayout(
            width: 393,
            height: 760,
            topSafeArea: 59,
            bottomSafeArea: 34,
            isRegularHorizontal: false,
            isCompactVertical: false,
            mediaAspect: 16.0 / 9.0,
            customVideoHeight: 360
        )
        XCTAssertEqual(expandedLandscape.videoHeight, 360)

        let clampedHighPortrait = PlayerLayoutMath.computeLayout(
            width: 393,
            height: 760,
            topSafeArea: 59,
            bottomSafeArea: 34,
            isRegularHorizontal: false,
            isCompactVertical: false,
            mediaAspect: 9.0 / 16.0,
            customVideoHeight: 600
        )
        XCTAssertEqual(
            clampedHighPortrait.videoHeight,
            PlayerStageHeightMath.maxVideoHeight(for: 760, containerWidth: 393, mediaAspect: 9.0 / 16.0)
        )
    }
}
