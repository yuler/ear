import CoreGraphics
import XCTest
@testable import Ear

final class SubtitleStudioHelpersTests: XCTestCase {
    func testNormalizeWordTokenStripsPunctuationAndLowercases() {
        XCTAssertEqual(SubtitleStudioHelpers.normalizeWordToken("Hello,"), "hello")
        XCTAssertEqual(SubtitleStudioHelpers.normalizeWordToken("don't!"), "don't")
        XCTAssertEqual(SubtitleStudioHelpers.normalizeWordToken("“World”..."), "world")
        XCTAssertEqual(SubtitleStudioHelpers.normalizeWordToken("..."), "")
        XCTAssertEqual(SubtitleStudioHelpers.normalizeWordToken("你好！"), "你好")
    }

    func testSplitSentenceTokensHandlesEnglishAndCJK() {
        XCTAssertEqual(
            SubtitleStudioHelpers.splitSentenceTokens("  Hello,   world!  Don't stop. "),
            ["Hello,", "world!", "Don't", "stop."]
        )
        XCTAssertEqual(
            SubtitleStudioHelpers.splitSentenceTokens("你好，世界！"),
            ["你", "好，", "世", "界！"]
        )
        XCTAssertEqual(
            SubtitleStudioHelpers.splitSentenceTokens("学习 Swift 编程。"),
            ["学", "习", "Swift", "编", "程。"]
        )
        XCTAssertEqual(SubtitleStudioHelpers.splitSentenceTokens("   "), [])
    }

    func testComputeSpokenWordProgressCoversBoundariesAndWeightedTiming() {
        let sentence = Sentence(
            index: 0,
            startMs: 1000,
            endMs: 3000,
            text: "Hi extraordinary world",
            wordCount: 3,
            wpm: 90,
            difficulty: .easy
        )
        let tokens = SubtitleStudioHelpers.splitSentenceTokens(sentence.text)

        // Empty tokens
        XCTAssertEqual(
            SubtitleStudioHelpers.computeSpokenWordProgress(sentence: sentence, currentTimeSec: 2.0, tokens: []),
            SpokenWordProgress(progress: 0, spokenIndex: -1)
        )

        // Before speech start (pad = 150ms -> speechStart = 1150ms)
        XCTAssertEqual(
            SubtitleStudioHelpers.computeSpokenWordProgress(sentence: sentence, currentTimeSec: 1.1, tokens: tokens),
            SpokenWordProgress(progress: 0, spokenIndex: -1)
        )

        // Mid-sentence: speechStart=1150, speechEnd=2850, span=1700.
        // Weights: "Hi"(2), "extraordinary"(13), "world"(5) -> total 20.
        // At 2.0s (2000ms), progress = 850/1700 = 0.5 -> target = 10 -> inside index 1 ("extraordinary").
        let mid = SubtitleStudioHelpers.computeSpokenWordProgress(sentence: sentence, currentTimeSec: 2.0, tokens: tokens)
        XCTAssertEqual(mid.spokenIndex, 1)
        XCTAssertEqual(mid.progress, 0.5, accuracy: 0.001)

        // Near end: at 2.7s (2700ms), progress = 1550/1700 = 0.911 -> target = 18.2 -> index 2 ("world").
        let late = SubtitleStudioHelpers.computeSpokenWordProgress(sentence: sentence, currentTimeSec: 2.7, tokens: tokens)
        XCTAssertEqual(late.spokenIndex, 2)

        // After speech end (>= 2850ms)
        XCTAssertEqual(
            SubtitleStudioHelpers.computeSpokenWordProgress(sentence: sentence, currentTimeSec: 2.9, tokens: tokens),
            SpokenWordProgress(progress: 1, spokenIndex: tokens.count)
        )
    }

    func testBlockerDragMathMoveAndClamp() {
        let initial = SubtitleBlockerRect(x: 10, y: 70, width: 80, height: 15)
        let container = CGSize(width: 400, height: 200)

        // Move right by 20px (+5%) and up by 40px (-20%)
        let moved = SubtitleBlockerDragMath.updatedRect(
            from: initial,
            translation: CGSize(width: 20, height: -40),
            containerSize: container,
            handle: .move
        )
        XCTAssertEqual(moved.x, 15, accuracy: 0.01)
        XCTAssertEqual(moved.y, 50, accuracy: 0.01)
        XCTAssertEqual(moved.width, 80, accuracy: 0.01)
        XCTAssertEqual(moved.height, 15, accuracy: 0.01)

        // Clamp past bottom-right corner
        let clamped = SubtitleBlockerDragMath.updatedRect(
            from: initial,
            translation: CGSize(width: 500, height: 500),
            containerSize: container,
            handle: .move
        )
        XCTAssertEqual(clamped.x, 20, accuracy: 0.01)
        XCTAssertEqual(clamped.y, 85, accuracy: 0.01)
    }

    func testBlockerDragMathResizeTopAndBottomClamp() {
        let initial = SubtitleBlockerRect(x: 10, y: 70, width: 80, height: 20)
        let container = CGSize(width: 400, height: 200)

        // Drag top handle up by 20px (-10%) -> y=60, height=30 (bottom stays 90)
        let resizedTop = SubtitleBlockerDragMath.updatedRect(
            from: initial,
            translation: CGSize(width: 0, height: -20),
            containerSize: container,
            handle: .resizeTop
        )
        XCTAssertEqual(resizedTop.y, 60, accuracy: 0.01)
        XCTAssertEqual(resizedTop.height, 30, accuracy: 0.01)

        // Drag top handle far down -> clamped to minHeight (6), bottom stays 90 -> y=84
        let topMin = SubtitleBlockerDragMath.updatedRect(
            from: initial,
            translation: CGSize(width: 0, height: 200),
            containerSize: container,
            handle: .resizeTop,
            minHeight: 6
        )
        XCTAssertEqual(topMin.y, 84, accuracy: 0.01)
        XCTAssertEqual(topMin.height, 6, accuracy: 0.01)

        // Drag bottom handle down far -> clamped so y + height <= 100 (height = 30)
        let bottomMax = SubtitleBlockerDragMath.updatedRect(
            from: initial,
            translation: CGSize(width: 0, height: 200),
            containerSize: container,
            handle: .resizeBottom
        )
        XCTAssertEqual(bottomMax.y, 70, accuracy: 0.01)
        XCTAssertEqual(bottomMax.height, 30, accuracy: 0.01)
    }

    func testBlockerDragMathResizeEdgesAndCorners() {
        let initial = SubtitleBlockerRect(x: 20, y: 40, width: 60, height: 30)
        let container = CGSize(width: 400, height: 200)

        // Left edge right by 40px (+10%) -> x=30, width=50 (right stays 80)
        let leftResized = SubtitleBlockerDragMath.updatedRect(
            from: initial,
            translation: CGSize(width: 40, height: 0),
            containerSize: container,
            handle: .resizeLeft
        )
        XCTAssertEqual(leftResized.x, 30, accuracy: 0.01)
        XCTAssertEqual(leftResized.width, 50, accuracy: 0.01)
        XCTAssertEqual(leftResized.y, 40, accuracy: 0.01)

        // Right edge right by 40px (+10%) -> width=70
        let rightResized = SubtitleBlockerDragMath.updatedRect(
            from: initial,
            translation: CGSize(width: 40, height: 0),
            containerSize: container,
            handle: .resizeRight
        )
        XCTAssertEqual(rightResized.x, 20, accuracy: 0.01)
        XCTAssertEqual(rightResized.width, 70, accuracy: 0.01)

        // Top-left corner: dx=-40px (-10%), dy=-20px (-10%) -> x=10, y=30, w=70, h=40
        let topLeft = SubtitleBlockerDragMath.updatedRect(
            from: initial,
            translation: CGSize(width: -40, height: -20),
            containerSize: container,
            handle: .resizeTopLeft
        )
        XCTAssertEqual(topLeft.x, 10, accuracy: 0.01)
        XCTAssertEqual(topLeft.y, 30, accuracy: 0.01)
        XCTAssertEqual(topLeft.width, 70, accuracy: 0.01)
        XCTAssertEqual(topLeft.height, 40, accuracy: 0.01)

        // Bottom-right corner clamped to stage bounds (100x100)
        let bottomRight = SubtitleBlockerDragMath.updatedRect(
            from: initial,
            translation: CGSize(width: 500, height: 500),
            containerSize: container,
            handle: .resizeBottomRight
        )
        XCTAssertEqual(bottomRight.x, 20, accuracy: 0.01)
        XCTAssertEqual(bottomRight.y, 40, accuracy: 0.01)
        XCTAssertEqual(bottomRight.width, 80, accuracy: 0.01)
        XCTAssertEqual(bottomRight.height, 60, accuracy: 0.01)

        // Top-right corner shrinks width & height to minimums cleanly
        let topRightMin = SubtitleBlockerDragMath.updatedRect(
            from: initial,
            translation: CGSize(width: -500, height: 500),
            containerSize: container,
            handle: .resizeTopRight,
            minWidth: 8,
            minHeight: 6
        )
        XCTAssertEqual(topRightMin.x, 20, accuracy: 0.01)
        XCTAssertEqual(topRightMin.width, 8, accuracy: 0.01)
        XCTAssertEqual(topRightMin.y, 64, accuracy: 0.01)
        XCTAssertEqual(topRightMin.height, 6, accuracy: 0.01)

        // Bottom-left corner clamps left to 0 and height to bottom edge
        let bottomLeft = SubtitleBlockerDragMath.updatedRect(
            from: initial,
            translation: CGSize(width: -500, height: 500),
            containerSize: container,
            handle: .resizeBottomLeft
        )
        XCTAssertEqual(bottomLeft.x, 0, accuracy: 0.01)
        XCTAssertEqual(bottomLeft.width, 80, accuracy: 0.01)
        XCTAssertEqual(bottomLeft.y, 40, accuracy: 0.01)
        XCTAssertEqual(bottomLeft.height, 60, accuracy: 0.01)
    }

    func testBlockerIntensityClampPersistenceAndOpacities() {
        XCTAssertEqual(SubtitleBlockerIntensity.clamp(Double.nan), 80)
        XCTAssertEqual(SubtitleBlockerIntensity.clamp(0), 10)
        XCTAssertEqual(SubtitleBlockerIntensity.clamp(150), 100)
        XCTAssertEqual(SubtitleBlockerIntensity.clamp(64.6), 65)

        let suiteName = "SubtitleBlockerIntensityTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(SubtitleBlockerIntensity.load(from: defaults), 80)
        XCTAssertEqual(SubtitleBlockerIntensity.save(45, to: defaults), 45)
        XCTAssertEqual(SubtitleBlockerIntensity.load(from: defaults), 45)

        XCTAssertEqual(SubtitleBlockerIntensity.materialOpacity(for: 10), 0.45, accuracy: 0.001)
        XCTAssertEqual(SubtitleBlockerIntensity.materialOpacity(for: 100), 1.0, accuracy: 0.001)
        XCTAssertEqual(SubtitleBlockerIntensity.tintOpacity(for: 10), 0.28, accuracy: 0.001)
        XCTAssertEqual(SubtitleBlockerIntensity.tintOpacity(for: 100), 0.82, accuracy: 0.001)
    }

    func testWordFlowLayoutFillsProposedWidthAndDoesNotWrapSingleRowOnSubpixelDrift() {
        let sizes = [
            CGSize(width: 24.333, height: 28),
            CGSize(width: 68.667, height: 28),
            CGSize(width: 36.333, height: 28),
            CGSize(width: 72.333, height: 28),
        ]
        let proposedWidth: CGFloat = 340

        let arranged = WordFlowLayoutMath.arrange(
            sizes: sizes,
            maxWidth: proposedWidth,
            horizontalSpacing: 4,
            verticalSpacing: 6,
            fillProposedWidth: true
        )

        XCTAssertEqual(arranged.size.width, proposedWidth, accuracy: 0.01)
        XCTAssertEqual(arranged.size.height, 28, accuracy: 0.01)
        XCTAssertEqual(arranged.frames.count, 4)
        for frame in arranged.frames {
            XCTAssertEqual(frame.minY, 0, accuracy: 0.01)
        }

        // Re-running with slightly shrunk bounds (0.33pt subpixel rounding) still keeps 1 row.
        let tightSum = sizes.reduce(0) { $0 + $1.width } + 4 * 3
        let tightArranged = WordFlowLayoutMath.arrange(
            sizes: sizes,
            maxWidth: tightSum - 0.33,
            horizontalSpacing: 4,
            verticalSpacing: 6,
            fillProposedWidth: true
        )
        XCTAssertEqual(tightArranged.size.height, 28, accuracy: 0.01)
        XCTAssertEqual(tightArranged.frames.last?.minY ?? -1, 0, accuracy: 0.01)
    }

    func testWordFlowLayoutWrapsWhenExceedingWidthAndAllocatesFullHeight() {
        let sizes = [
            CGSize(width: 120, height: 28),
            CGSize(width: 120, height: 28),
            CGSize(width: 120, height: 28),
        ]
        let arranged = WordFlowLayoutMath.arrange(
            sizes: sizes,
            maxWidth: 260,
            horizontalSpacing: 4,
            verticalSpacing: 6,
            fillProposedWidth: true
        )

        XCTAssertEqual(arranged.size.width, 260, accuracy: 0.01)
        XCTAssertEqual(arranged.size.height, 28 + 6 + 28, accuracy: 0.01)
        XCTAssertEqual(arranged.frames[0].origin, CGPoint(x: 0, y: 0))
        XCTAssertEqual(arranged.frames[1].origin, CGPoint(x: 124, y: 0))
        XCTAssertEqual(arranged.frames[2].origin, CGPoint(x: 0, y: 34))
    }

    func testVideoMosaicCropMappingMapsAspectFillAndFlipsYForCoreImage() {
        // 16:9 video (1920x1080) inside 400x225 stage (exact 16:9) — fit and fill coincide.
        let blocker = SubtitleBlockerRect(x: 10, y: 80, width: 80, height: 10)
        let mapping = VideoMosaicMath.cropMapping(
            blockerRect: blocker,
            containerSize: CGSize(width: 400, height: 225),
            videoExtent: CGRect(x: 0, y: 0, width: 1920, height: 1080)
        )

        XCTAssertNotNil(mapping)
        guard let mapping else { return }
        XCTAssertEqual(mapping.ciCropRect.minX, 192, accuracy: 0.5)
        XCTAssertEqual(mapping.ciCropRect.width, 1536, accuracy: 0.5)
        // Top 80%..90% in UIKit -> bottom 10%..20% in Core Image (y = 108, h = 108)
        XCTAssertEqual(mapping.ciCropRect.minY, 108, accuracy: 0.5)
        XCTAssertEqual(mapping.ciCropRect.height, 108, accuracy: 0.5)
        XCTAssertEqual(mapping.normalizedOverlayFrame, CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertGreaterThan(mapping.pixelScale, 20)
    }

    func testVideoMosaicAspectFillRectCropsPillarbox() {
        // 16:9 video (1600x900) inside 400x400 square -> fill scales to height, crops sides.
        let fill = VideoMosaicMath.aspectFillRect(
            videoSize: CGSize(width: 1600, height: 900),
            in: CGSize(width: 400, height: 400)
        )
        XCTAssertEqual(fill.minX, (400 - 1600 * (400.0 / 900.0)) * 0.5, accuracy: 0.01)
        XCTAssertEqual(fill.minY, 0, accuracy: 0.01)
        XCTAssertEqual(fill.height, 400, accuracy: 0.01)
        XCTAssertEqual(fill.width, 1600 * (400.0 / 900.0), accuracy: 0.01)

        // Aspect-fit still letterboxes for callers that need it.
        let fit = VideoMosaicMath.aspectFitRect(
            videoSize: CGSize(width: 1600, height: 900),
            in: CGSize(width: 400, height: 400)
        )
        XCTAssertEqual(fit.minX, 0, accuracy: 0.01)
        XCTAssertEqual(fit.minY, 87.5, accuracy: 0.01)
        XCTAssertEqual(fit.width, 400, accuracy: 0.01)
        XCTAssertEqual(fit.height, 225, accuracy: 0.01)

        // With aspect-fill the top strip still intersects the filled video frame.
        let topBlocker = SubtitleBlockerRect(x: 10, y: 0, width: 80, height: 10)
        XCTAssertNotNil(
            VideoMosaicMath.cropMapping(
                blockerRect: topBlocker,
                containerSize: CGSize(width: 400, height: 400),
                videoExtent: CGRect(x: 0, y: 0, width: 1600, height: 900)
            )
        )
    }

    func testVideoMosaicCropMappingAccountsForOverlayTopInset() {
        // Overlay is 400x200 under a 50pt top bleed; visual stage is 400x250.
        // 16:9 video aspect-fills by height (scale = 250/900): display ~444.44x250,
        // horizontally centered at x = (400-444.44)/2 ≈ -22.22, y = 0.
        let fill = VideoMosaicMath.aspectFillRect(
            videoSize: CGSize(width: 1600, height: 900),
            in: CGSize(width: 400, height: 250)
        )
        let expectedFillWidth = 1600.0 * (250.0 / 900.0)
        let expectedFillMinX = (400.0 - expectedFillWidth) * 0.5
        XCTAssertEqual(fill.minX, expectedFillMinX, accuracy: 0.01)
        XCTAssertEqual(fill.minY, 0, accuracy: 0.01)
        XCTAssertEqual(fill.width, expectedFillWidth, accuracy: 0.01)
        XCTAssertEqual(fill.height, 250, accuracy: 0.01)

        // Blocker at overlay y=0..10% (0..20pt) maps to visual y=50..70 after inset.
        // Intersection in visual coords: x=40..360, y=50..70 against display x≈-22.22..422.22, y=0..250.
        let blocker = SubtitleBlockerRect(x: 10, y: 0, width: 80, height: 10)
        let mapping = VideoMosaicMath.cropMapping(
            blockerRect: blocker,
            containerSize: CGSize(width: 400, height: 200),
            videoExtent: CGRect(x: 0, y: 0, width: 1600, height: 900),
            overlayTopInset: 50
        )
        XCTAssertNotNil(mapping)
        guard let mapping else { return }

        let expectedRelX = (40.0 - expectedFillMinX) / expectedFillWidth
        let expectedRelYTop = 50.0 / 250.0
        let expectedRelW = 320.0 / expectedFillWidth
        let expectedRelH = 20.0 / 250.0
        XCTAssertEqual(mapping.ciCropRect.minX, expectedRelX * 1600.0, accuracy: 0.5)
        XCTAssertEqual(mapping.ciCropRect.width, expectedRelW * 1600.0, accuracy: 0.5)
        XCTAssertEqual(mapping.ciCropRect.minY, (1.0 - expectedRelYTop - expectedRelH) * 900.0, accuracy: 0.5)
        XCTAssertEqual(mapping.ciCropRect.height, expectedRelH * 900.0, accuracy: 0.5)
        XCTAssertEqual(mapping.normalizedOverlayFrame, CGRect(x: 0, y: 0, width: 1, height: 1))
    }
}
