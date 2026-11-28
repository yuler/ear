import XCTest
@testable import Ear

final class PlayerLayoutMathTests: XCTestCase {
    func testDualStudioThreshold() {
        XCTAssertFalse(PlayerLayoutMath.isDualStudio(width: 393, isRegularHorizontal: false))
        XCTAssertFalse(PlayerLayoutMath.isDualStudio(width: 500, isRegularHorizontal: true))
        XCTAssertFalse(PlayerLayoutMath.isDualStudio(width: 744, isRegularHorizontal: false))
        XCTAssertTrue(PlayerLayoutMath.isDualStudio(width: 744, isRegularHorizontal: true))
        XCTAssertTrue(PlayerLayoutMath.isDualStudio(width: 1180, isRegularHorizontal: true))
    }

    func testAutoModePrefersSideForPortraitVideoOnWideScreen() {
        let mode = PlayerLayoutMath.resolveAutoLayoutMode(
            prev: .stacked,
            width: 1024,
            height: 768,
            mediaAspect: 9.0 / 16.0
        )
        XCTAssertEqual(mode, .side)
    }

    func testAutoModePrefersStackedForLandscapeVideoOnIpad() {
        let mode = PlayerLayoutMath.resolveAutoLayoutMode(
            prev: .side,
            width: 1180,
            height: 820,
            mediaAspect: 16.0 / 9.0
        )
        XCTAssertEqual(mode, .stacked)
    }

    func testAutoModeHysteresisWhenAspectUnknown() {
        XCTAssertEqual(
            PlayerLayoutMath.resolveAutoLayoutMode(prev: .stacked, width: 1700, height: 1000, mediaAspect: nil),
            .side
        )
        XCTAssertEqual(
            PlayerLayoutMath.resolveAutoLayoutMode(prev: .side, width: 1500, height: 1000, mediaAspect: nil),
            .stacked
        )
        // Between 1.55 and 1.65 keeps previous mode.
        XCTAssertEqual(
            PlayerLayoutMath.resolveAutoLayoutMode(prev: .side, width: 1600, height: 1000, mediaAspect: nil),
            .side
        )
    }

    func testCompactLayoutForcesStackedAndCapsHeight() {
        let layout = PlayerLayoutMath.computeLayout(
            mode: .side,
            isDualStudio: false,
            width: 390,
            height: 844,
            mediaAspect: 16.0 / 9.0
        )
        XCTAssertEqual(layout.mode, .stacked)
        XCTAssertFalse(layout.isDualStudio)
        XCTAssertEqual(layout.videoWidth, 390)
        XCTAssertEqual(layout.videoHeight, 390 * 9.0 / 16.0, accuracy: 0.5)
    }

    func testDualStudioStackedUses52PercentHeightCap() {
        let layout = PlayerLayoutMath.computeLayout(
            mode: .stacked,
            isDualStudio: true,
            width: 1180,
            height: 760,
            mediaAspect: 16.0 / 9.0
        )
        XCTAssertEqual(layout.mode, .stacked)
        XCTAssertTrue(layout.isDualStudio)
        XCTAssertEqual(layout.videoWidth, 1180)
        XCTAssertEqual(layout.videoHeight, floor(760 * 0.52))
    }

    func testDualStudioSideSplitsVideoAndSubtitleColumns() {
        let landscapeLayout = PlayerLayoutMath.computeLayout(
            mode: .side,
            isDualStudio: true,
            width: 1180,
            height: 760,
            mediaAspect: 16.0 / 9.0
        )
        XCTAssertEqual(landscapeLayout.subtitleWidth, (1180 * 0.38).rounded())
        XCTAssertEqual(landscapeLayout.videoWidth, 1180 - landscapeLayout.subtitleWidth)
        XCTAssertEqual(landscapeLayout.videoHeight, 760)

        let portraitLayout = PlayerLayoutMath.computeLayout(
            mode: .side,
            isDualStudio: true,
            width: 1024,
            height: 768,
            mediaAspect: 9.0 / 16.0
        )
        XCTAssertLessThanOrEqual(portraitLayout.subtitleWidth, 512)
        XCTAssertEqual(portraitLayout.subtitleWidth, (1024 * 0.46).rounded())
        XCTAssertEqual(portraitLayout.videoWidth, 1024 - portraitLayout.subtitleWidth)
    }
}
