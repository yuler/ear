import SwiftUI
import XCTest
@testable import Ear

final class PlayerPullDownDismissMathTests: XCTestCase {
    func testLeftEdgeExclusionPreservesInteractivePopGesture() {
        XCTAssertFalse(PlayerPullDownDismissMath.shouldAcceptStart(locationX: 0))
        XCTAssertFalse(PlayerPullDownDismissMath.shouldAcceptStart(locationX: 27.9))
        XCTAssertTrue(PlayerPullDownDismissMath.shouldAcceptStart(locationX: 28))
        XCTAssertTrue(PlayerPullDownDismissMath.shouldAcceptStart(locationX: 120))
    }

    func testSeekBarFrameIsExcludedFromPullDownStart() {
        let seekBar = CGRect(x: 16, y: 700, width: 360, height: 18)
        XCTAssertFalse(
            PlayerPullDownDismissMath.shouldAcceptStart(
                location: CGPoint(x: 120, y: 708),
                excluding: [seekBar]
            )
        )
        XCTAssertTrue(
            PlayerPullDownDismissMath.shouldAcceptStart(
                location: CGPoint(x: 120, y: 640),
                excluding: [seekBar]
            )
        )
        XCTAssertFalse(
            PlayerPullDownDismissMath.shouldAcceptStart(
                location: CGPoint(x: 10, y: 640),
                excluding: [seekBar]
            )
        )
    }

    func testVerticalDominanceRejectsUpwardAndHorizontalDrags() {
        XCTAssertFalse(PlayerPullDownDismissMath.isVerticalPullDown(translation: CGSize(width: 0, height: -20)))
        XCTAssertFalse(PlayerPullDownDismissMath.isVerticalPullDown(translation: CGSize(width: 0, height: 0)))
        XCTAssertFalse(PlayerPullDownDismissMath.isVerticalPullDown(translation: CGSize(width: 30, height: 25)))
        XCTAssertFalse(PlayerPullDownDismissMath.isVerticalPullDown(translation: CGSize(width: -20, height: 20)))
        XCTAssertTrue(PlayerPullDownDismissMath.isVerticalPullDown(translation: CGSize(width: 0, height: 20)))
        XCTAssertTrue(PlayerPullDownDismissMath.isVerticalPullDown(translation: CGSize(width: 15, height: 25)))
        XCTAssertTrue(PlayerPullDownDismissMath.isVerticalPullDown(translation: CGSize(width: -15, height: 25)))
    }

    func testVisualOffsetTracksLinearlyThenDamps() {
        XCTAssertEqual(PlayerPullDownDismissMath.visualOffset(for: -10), 0)
        XCTAssertEqual(PlayerPullDownDismissMath.visualOffset(for: 60), 60, accuracy: 0.001)
        XCTAssertEqual(PlayerPullDownDismissMath.visualOffset(for: 120), 120, accuracy: 0.001)
        XCTAssertEqual(PlayerPullDownDismissMath.visualOffset(for: 220), 165, accuracy: 0.001)
    }

    func testVisualScaleStaysWithinBounds() {
        XCTAssertEqual(PlayerPullDownDismissMath.visualScale(for: 0), 1.0, accuracy: 0.001)
        let mid = PlayerPullDownDismissMath.visualScale(for: 84)
        XCTAssertLessThan(mid, 1.0)
        XCTAssertGreaterThan(mid, 0.92)
        XCTAssertEqual(PlayerPullDownDismissMath.visualScale(for: 500), 0.92, accuracy: 0.001)
    }

    func testShouldDismissOnDistanceOrVelocity() {
        XCTAssertFalse(PlayerPullDownDismissMath.shouldDismiss(translationY: 40, predictedEndTranslationY: 90))
        XCTAssertTrue(PlayerPullDownDismissMath.shouldDismiss(translationY: 84, predictedEndTranslationY: 90))
        XCTAssertTrue(PlayerPullDownDismissMath.shouldDismiss(translationY: 30, predictedEndTranslationY: 150))
    }

    func testLeftEdgeSwipeStartAndDirection() {
        XCTAssertTrue(PlayerPullDownDismissMath.isLeftEdgeSwipeStart(locationX: 0))
        XCTAssertTrue(PlayerPullDownDismissMath.isLeftEdgeSwipeStart(locationX: 28))
        XCTAssertFalse(PlayerPullDownDismissMath.isLeftEdgeSwipeStart(locationX: 28.5))
        XCTAssertFalse(PlayerPullDownDismissMath.isLeftEdgeSwipeStart(locationX: -1))

        XCTAssertTrue(PlayerPullDownDismissMath.isHorizontalRightSwipe(translation: CGSize(width: 30, height: 10)))
        XCTAssertFalse(PlayerPullDownDismissMath.isHorizontalRightSwipe(translation: CGSize(width: -30, height: 0)))
        XCTAssertFalse(PlayerPullDownDismissMath.isHorizontalRightSwipe(translation: CGSize(width: 20, height: 30)))
    }

    func testEdgeSwipeDismissThresholdAndInteractiveProgress() {
        XCTAssertFalse(PlayerPullDownDismissMath.shouldDismissEdgeSwipe(translationX: 40, predictedEndTranslationX: 80))
        XCTAssertTrue(PlayerPullDownDismissMath.shouldDismissEdgeSwipe(translationX: 84, predictedEndTranslationX: 84))
        XCTAssertTrue(PlayerPullDownDismissMath.shouldDismissEdgeSwipe(translationX: 30, predictedEndTranslationX: 150))

        XCTAssertEqual(PlayerPullDownDismissMath.interactiveProgress(for: -10), 0, accuracy: 0.001)
        XCTAssertEqual(PlayerPullDownDismissMath.interactiveProgress(for: 160, travelDistance: 320), 0.5, accuracy: 0.001)
        XCTAssertEqual(PlayerPullDownDismissMath.interactiveProgress(for: 256, travelDistance: 320), 0.8, accuracy: 0.001)
        XCTAssertEqual(PlayerPullDownDismissMath.interactiveProgress(for: 320, travelDistance: 320), 0.85, accuracy: 0.001)
        XCTAssertEqual(PlayerPullDownDismissMath.interactiveProgress(for: 800, travelDistance: 320), 0.95, accuracy: 0.001)
    }

    func testEdgeToEdgeOffsetCancelsLeadingAndTopSafeArea() {
        let portrait = EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0)
        XCTAssertEqual(PlayerPullDownDismissMath.edgeToEdgeOffset(for: portrait), CGSize(width: 0, height: -59))

        let landscapeSymmetric = EdgeInsets(top: 0, leading: 59, bottom: 21, trailing: 59)
        XCTAssertEqual(PlayerPullDownDismissMath.edgeToEdgeOffset(for: landscapeSymmetric), CGSize(width: -59, height: 0))

        let landscapeAsymmetric = EdgeInsets(top: 0, leading: 59, bottom: 21, trailing: 0)
        XCTAssertEqual(PlayerPullDownDismissMath.edgeToEdgeOffset(for: landscapeAsymmetric), CGSize(width: -59, height: 0))
    }
}
