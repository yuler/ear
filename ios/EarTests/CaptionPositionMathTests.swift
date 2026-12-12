import XCTest
@testable import Ear

final class CaptionPositionMathTests: XCTestCase {
    func testCenterYClampsInsideSafeBand() {
        // Stage 400pt tall, caption 40pt, insets 20 top / 30 bottom, margin 8.
        let top = CaptionPositionMath.centerY(fraction: 0, stageHeight: 400, captionHeight: 40, topInset: 20, bottomInset: 30)
        XCTAssertEqual(top, 20 + 8 + 20)
        let bottom = CaptionPositionMath.centerY(fraction: 1, stageHeight: 400, captionHeight: 40, topInset: 20, bottomInset: 30)
        XCTAssertEqual(bottom, 400 - 30 - 8 - 20)
        let middle = CaptionPositionMath.centerY(fraction: 0.5, stageHeight: 400, captionHeight: 40, topInset: 20, bottomInset: 30)
        XCTAssertEqual(middle, 200)
    }

    func testCaptionTallerThanBandPinsToTop() {
        let y = CaptionPositionMath.clampedCenterY(500, stageHeight: 100, captionHeight: 200, topInset: 0, bottomInset: 0)
        XCTAssertEqual(y, 8 + 100)
    }

    func testAvoidingBarMovesUpOnlyWhenOverlapping() {
        // Bar top at 300: caption (40pt) bottom must stay at or above 292, so center at most 272.
        XCTAssertEqual(CaptionPositionMath.centerYAvoidingBar(290, captionHeight: 40, barTopY: 300), 272)
        XCTAssertEqual(CaptionPositionMath.centerYAvoidingBar(200, captionHeight: 40, barTopY: 300), 200)
        XCTAssertEqual(CaptionPositionMath.centerYAvoidingBar(290, captionHeight: 40, barTopY: nil), 290)
    }

    func testFractionRoundTripAndClamp() {
        XCTAssertEqual(CaptionPositionMath.fraction(forCenterY: 100, stageHeight: 400), 0.25)
        XCTAssertEqual(CaptionPositionMath.fraction(forCenterY: 900, stageHeight: 400), 1)
        XCTAssertEqual(CaptionPositionMath.fraction(forCenterY: 10, stageHeight: 0), 0.5)
    }

    func testLoadSaveIsPerSurface() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "CaptionPositionMathTests"))
        defaults.removePersistentDomain(forName: "CaptionPositionMathTests")
        XCTAssertEqual(CaptionPositionMath.load(.inline, defaults: defaults), CaptionPositionMath.defaultFraction(for: .inline))

        CaptionPositionMath.save(0.3, for: .fullscreen, defaults: defaults)
        XCTAssertEqual(CaptionPositionMath.load(.fullscreen, defaults: defaults), 0.3)
        XCTAssertEqual(CaptionPositionMath.load(.inline, defaults: defaults), CaptionPositionMath.defaultFraction(for: .inline))
        defaults.removePersistentDomain(forName: "CaptionPositionMathTests")
    }

    func testVideoCaptionsSettingReadsPreSplitKey() throws {
        let legacyJSON = #"{"showSubtitles":true,"showFullscreenSubtitles":false}"#
        let decoded = try JSONDecoder().decode(MirrorSettings.self, from: Data(legacyJSON.utf8))
        XCTAssertFalse(decoded.showVideoCaptions)

        let encoded = try XCTUnwrap(String(data: JSONEncoder().encode(decoded), encoding: .utf8))
        XCTAssertTrue(encoded.contains("\"showFullscreenSubtitles\":false"))
    }
}
