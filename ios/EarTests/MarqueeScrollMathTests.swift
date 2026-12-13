import XCTest
@testable import Ear

final class MarqueeScrollMathTests: XCTestCase {
    func testDoesNotScrollWhenContentFitsContainer() {
        XCTAssertFalse(MarqueeScrollMath.shouldScroll(contentWidth: 180, containerWidth: 200))
        XCTAssertFalse(MarqueeScrollMath.shouldScroll(contentWidth: 200.5, containerWidth: 200))
        XCTAssertFalse(MarqueeScrollMath.shouldScroll(contentWidth: 200, containerWidth: 0))

        let frame = MarqueeScrollMath.frame(
            elapsed: 5.0,
            contentWidth: 180,
            containerWidth: 200
        )
        XCTAssertEqual(frame, MarqueeScrollMath.Frame(offset: 0, leadingFadeStrength: 0))
    }

    func testHoldsDuringInitialPauseThenScrollsAtConstantSpeed() {
        let contentWidth: CGFloat = 300
        let containerWidth: CGFloat = 200
        let gap: CGFloat = 40
        let speed: CGFloat = 32
        let pause: TimeInterval = 1.8

        XCTAssertTrue(MarqueeScrollMath.shouldScroll(contentWidth: contentWidth, containerWidth: containerWidth))

        let duringPause = MarqueeScrollMath.frame(
            elapsed: 1.5,
            contentWidth: contentWidth,
            containerWidth: containerWidth,
            gap: gap,
            speed: speed,
            pauseDuration: pause
        )
        XCTAssertEqual(duringPause.offset, 0, accuracy: 0.001)
        XCTAssertEqual(duringPause.leadingFadeStrength, 0, accuracy: 0.001)

        // 1s after pause: scrolled 32pt, leading fade fully active
        let scrolling = MarqueeScrollMath.frame(
            elapsed: pause + 1.0,
            contentWidth: contentWidth,
            containerWidth: containerWidth,
            gap: gap,
            speed: speed,
            pauseDuration: pause
        )
        XCTAssertEqual(scrolling.offset, -32, accuracy: 0.001)
        XCTAssertEqual(scrolling.leadingFadeStrength, 1, accuracy: 0.001)
    }

    func testLeadingFadeClearsBeforeDuplicateWrapsToOrigin() {
        let contentWidth: CGFloat = 300
        let containerWidth: CGFloat = 200
        let gap: CGFloat = 40
        let speed: CGFloat = 30
        let pause: TimeInterval = 1.0

        // Once first copy has exited (scrollDistance = 300 -> 10s after pause),
        // gap is crossing leading edge so leading fade must be 0 for seamless wrap.
        let inGap = MarqueeScrollMath.frame(
            elapsed: pause + 10.5,
            contentWidth: contentWidth,
            containerWidth: containerWidth,
            gap: gap,
            speed: speed,
            pauseDuration: pause
        )
        XCTAssertEqual(inGap.offset, -315, accuracy: 0.001)
        XCTAssertEqual(inGap.leadingFadeStrength, 0, accuracy: 0.001)

        // Full cycle = pause (1.0) + (300 + 40) / 30 = 12.3333...s -> wraps back to paused origin.
        let cycleDuration = pause + TimeInterval((contentWidth + gap) / speed)
        let nextCyclePause = MarqueeScrollMath.frame(
            elapsed: cycleDuration + 0.5,
            contentWidth: contentWidth,
            containerWidth: containerWidth,
            gap: gap,
            speed: speed,
            pauseDuration: pause
        )
        XCTAssertEqual(nextCyclePause.offset, 0, accuracy: 0.001)
        XCTAssertEqual(nextCyclePause.leadingFadeStrength, 0, accuracy: 0.001)
    }
}
