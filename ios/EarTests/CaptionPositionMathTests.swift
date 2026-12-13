import XCTest
@testable import Ear

final class CaptionPositionMathTests: XCTestCase {
    func testCenterClampsInside2DSafeBand() {
        let stage = CGSize(width: 600, height: 400)
        let caption = CGSize(width: 200, height: 40)

        let topLeft = CaptionPositionMath.center(
            for: CaptionPosition(xFraction: 0, yFraction: 0),
            stageSize: stage,
            captionSize: caption,
            topInset: 20,
            bottomInset: 30,
            leadingInset: 16,
            trailingInset: 16
        )
        XCTAssertEqual(topLeft.x, 16 + 8 + 100)
        XCTAssertEqual(topLeft.y, 20 + 8 + 20)

        let bottomRight = CaptionPositionMath.center(
            for: CaptionPosition(xFraction: 1, yFraction: 1),
            stageSize: stage,
            captionSize: caption,
            topInset: 20,
            bottomInset: 30,
            leadingInset: 16,
            trailingInset: 16
        )
        XCTAssertEqual(bottomRight.x, 600 - 16 - 8 - 100)
        XCTAssertEqual(bottomRight.y, 400 - 30 - 8 - 20)
    }

    func testOversizedCaptionCentersHorizontallyAndPinsTopVertically() {
        let x = CaptionPositionMath.clampedCenterX(
            10,
            stageWidth: 300,
            captionWidth: 340,
            leadingInset: 0,
            trailingInset: 0
        )
        XCTAssertEqual(x, 150)

        let y = CaptionPositionMath.clampedCenterY(
            500,
            stageHeight: 100,
            captionHeight: 200,
            topInset: 0,
            bottomInset: 0
        )
        XCTAssertEqual(y, 8 + 100)
    }

    func testPositionRoundTripAndClamp() {
        let pos = CaptionPositionMath.position(
            forCenter: CGPoint(x: 150, y: 100),
            stageSize: CGSize(width: 600, height: 400)
        )
        XCTAssertEqual(pos, CaptionPosition(xFraction: 0.25, yFraction: 0.25))

        let clamped = CaptionPositionMath.position(
            forCenter: CGPoint(x: 900, y: -50),
            stageSize: CGSize(width: 600, height: 400)
        )
        XCTAssertEqual(clamped, CaptionPosition(xFraction: 1, yFraction: 0))

        let zeroStage = CaptionPositionMath.position(forCenter: CGPoint(x: 10, y: 10), stageSize: .zero)
        XCTAssertEqual(zeroStage, CaptionPosition(xFraction: 0.5, yFraction: 0.5))
    }

    func testLoadSaveResetPositionIsPerSurface() throws {
        let suite = "CaptionPositionMathTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(
            CaptionPositionMath.loadPosition(.inline, defaults: defaults),
            CaptionPositionMath.defaultPosition(for: .inline)
        )

        let custom = CaptionPosition(xFraction: 0.25, yFraction: 0.3)
        CaptionPositionMath.savePosition(custom, for: .fullscreen, defaults: defaults)
        XCTAssertEqual(CaptionPositionMath.loadPosition(.fullscreen, defaults: defaults), custom)
        XCTAssertEqual(
            CaptionPositionMath.loadPosition(.inline, defaults: defaults),
            CaptionPositionMath.defaultPosition(for: .inline)
        )

        let reset = CaptionPositionMath.resetPosition(for: .fullscreen, defaults: defaults)
        XCTAssertEqual(reset, CaptionPositionMath.defaultPosition(for: .fullscreen))
        XCTAssertEqual(
            CaptionPositionMath.loadPosition(.fullscreen, defaults: defaults),
            CaptionPositionMath.defaultPosition(for: .fullscreen)
        )
    }

    func testCaptionFontScaleClampsStepsAndPersists() throws {
        let suite = "CaptionFontScaleTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(CaptionFontScale.load(defaults: defaults), 1.0)
        XCTAssertEqual(CaptionFontScale.stepped(1.0, delta: CaptionFontScale.step), 1.1)
        XCTAssertEqual(CaptionFontScale.stepped(0.7, delta: -CaptionFontScale.step), 0.7)
        XCTAssertEqual(CaptionFontScale.stepped(1.6, delta: CaptionFontScale.step), 1.6)
        XCTAssertEqual(CaptionFontScale.fontSize(scale: 1.0, isRegularWidth: false), 17)
        XCTAssertEqual(CaptionFontScale.fontSize(scale: 1.0, isRegularWidth: true), 20)

        let saved = CaptionFontScale.save(1.3, defaults: defaults)
        XCTAssertEqual(saved, 1.3)
        XCTAssertEqual(CaptionFontScale.load(defaults: defaults), 1.3)
    }

    func testVideoCaptionsSettingReadsPreSplitKey() throws {
        let legacyJSON = #"{"showSubtitles":true,"showFullscreenSubtitles":false}"#
        let decoded = try JSONDecoder().decode(MirrorSettings.self, from: Data(legacyJSON.utf8))
        XCTAssertFalse(decoded.showVideoCaptions)

        let encoded = try XCTUnwrap(String(data: JSONEncoder().encode(decoded), encoding: .utf8))
        XCTAssertTrue(encoded.contains("\"showFullscreenSubtitles\":false"))
    }

    func testSnappedDragCenterSnapsWithinThresholdAndReleasesOutside() {
        let stage = CGSize(width: 400, height: 300)
        let caption = CGSize(width: 120, height: 36)

        let snapped = CaptionPositionMath.snappedDragCenter(
            CGPoint(x: 208, y: 150),
            stageSize: stage,
            captionSize: caption,
            topInset: 0,
            bottomInset: 0,
            leadingInset: 0,
            trailingInset: 0
        )
        XCTAssertTrue(snapped.snappedCenterX)
        XCTAssertEqual(snapped.center.x, 200)
        XCTAssertEqual(snapped.center.y, 150)

        let free = CaptionPositionMath.snappedDragCenter(
            CGPoint(x: 215, y: 150),
            stageSize: stage,
            captionSize: caption,
            topInset: 0,
            bottomInset: 0,
            leadingInset: 0,
            trailingInset: 0
        )
        XCTAssertFalse(free.snappedCenterX)
        XCTAssertEqual(free.center.x, 215)
    }

    func testEditChromeLayoutCentersToolbarOnNarrowCaptionAndFlushesRightOnWideCaption() {
        let stage = CGSize(width: 400, height: 300)

        let narrow = CaptionPositionMath.editChromeLayout(
            boxCenter: CGPoint(x: 200, y: 150),
            boxSize: CGSize(width: 80, height: 36),
            stageSize: stage,
            topInset: 0,
            bottomInset: 0
        )
        XCTAssertFalse(narrow.isNearTop)
        XCTAssertFalse(narrow.toolbarFlushRight)
        XCTAssertEqual(narrow.toolbarCenter.x, 200)
        // Plenty of space below, so hint sits below the caption.
        XCTAssertGreaterThan(narrow.hintCenter.y, 150 + 18)

        let wide = CaptionPositionMath.editChromeLayout(
            boxCenter: CGPoint(x: 200, y: 150),
            boxSize: CGSize(width: 260, height: 36),
            stageSize: stage,
            topInset: 0,
            bottomInset: 0
        )
        XCTAssertTrue(wide.toolbarFlushRight)
        XCTAssertEqual(wide.toolbarCenter.x + wide.toolbarWidth / 2, 200 + 130)
    }

    func testEditChromeLayoutAvoidsBottomAndTopClippingForHintPill() {
        let stage = CGSize(width: 400, height: 240)

        // Near bottom (default inline/fullscreen position): hint should move above the toolbar.
        let nearBottom = CaptionPositionMath.editChromeLayout(
            boxCenter: CGPoint(x: 200, y: 212),
            boxSize: CGSize(width: 140, height: 36),
            stageSize: stage,
            topInset: 0,
            bottomInset: 8
        )
        XCTAssertFalse(nearBottom.isNearTop)
        XCTAssertLessThan(nearBottom.hintCenter.y, nearBottom.toolbarCenter.y)

        // Near top: toolbar and hint both sit below the caption without overlapping.
        let nearTop = CaptionPositionMath.editChromeLayout(
            boxCenter: CGPoint(x: 200, y: 28),
            boxSize: CGSize(width: 140, height: 36),
            stageSize: stage,
            topInset: 0,
            bottomInset: 0
        )
        XCTAssertTrue(nearTop.isNearTop)
        XCTAssertGreaterThan(nearTop.toolbarCenter.y, 28 + 18)
        XCTAssertGreaterThan(nearTop.hintCenter.y, nearTop.toolbarCenter.y)
    }
}
