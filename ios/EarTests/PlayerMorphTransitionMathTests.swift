import SwiftUI
import XCTest
@testable import Ear

final class PlayerMorphTransitionMathTests: XCTestCase {
    func testMiniBarFrameMatchesCompactAndRegularWidths() {
        let phoneSize = CGSize(width: 393, height: 852)
        let phoneInsets = EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0)
        let phoneRect = PlayerMorphTransitionMath.miniBarFrame(
            screenSize: phoneSize,
            safeAreaInsets: phoneInsets,
            isRegularWidth: false
        )
        XCTAssertEqual(phoneRect.width, 369, accuracy: 0.01)
        XCTAssertEqual(phoneRect.height, PlayerMorphTransitionMath.miniBarHeight, accuracy: 0.01)
        XCTAssertEqual(phoneRect.minX, 12, accuracy: 0.01)
        XCTAssertEqual(phoneRect.maxY, 852 - 34 - 10, accuracy: 0.01)

        let padSize = CGSize(width: 1024, height: 1366)
        let padInsets = EdgeInsets(top: 24, leading: 0, bottom: 20, trailing: 0)
        let padRect = PlayerMorphTransitionMath.miniBarFrame(
            screenSize: padSize,
            safeAreaInsets: padInsets,
            isRegularWidth: true
        )
        XCTAssertEqual(padRect.width, 460, accuracy: 0.01)
        XCTAssertEqual(padRect.minX, (1024 - 460) * 0.5, accuracy: 0.01)
    }

    func testCardGeometryShrinksWidthAndHeightToMiniBarAndDampsHorizontalDrag() {
        let screen = CGSize(width: 393, height: 852)
        let insets = EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0)

        let start = PlayerMorphTransitionMath.cardGeometry(
            progress: 0,
            screenSize: screen,
            safeAreaInsets: insets,
            isRegularWidth: false,
            horizontalDragOffset: 40
        )
        XCTAssertEqual(start.rect.width, 393, accuracy: 0.01)
        XCTAssertEqual(start.rect.height, 852, accuracy: 0.01)
        XCTAssertEqual(start.rect.minX, 40, accuracy: 0.01)
        XCTAssertEqual(start.cornerRadius, 0, accuracy: 0.01)

        let mid = PlayerMorphTransitionMath.cardGeometry(
            progress: 0.5,
            screenSize: screen,
            safeAreaInsets: insets,
            isRegularWidth: false,
            horizontalDragOffset: 40
        )
        XCTAssertLessThan(mid.rect.height, 500)
        XCTAssertGreaterThan(mid.rect.width, 370)
        XCTAssertGreaterThan(mid.cornerRadius, 14)

        let end = PlayerMorphTransitionMath.cardGeometry(
            progress: 1.0,
            screenSize: screen,
            safeAreaInsets: insets,
            isRegularWidth: false,
            horizontalDragOffset: 40
        )
        let expectedMini = PlayerMorphTransitionMath.miniBarFrame(
            screenSize: screen,
            safeAreaInsets: insets,
            isRegularWidth: false
        )
        XCTAssertEqual(end.rect.minX, expectedMini.minX, accuracy: 0.01)
        XCTAssertEqual(end.rect.minY, expectedMini.minY, accuracy: 0.01)
        XCTAssertEqual(end.rect.width, expectedMini.width, accuracy: 0.01)
        XCTAssertEqual(end.rect.height, expectedMini.height, accuracy: 0.01)
        XCTAssertEqual(end.cornerRadius, PlayerMorphTransitionMath.miniBarCornerRadius, accuracy: 0.01)
    }

    func testCardGeometrySupportsSourceCardExpansion() {
        let screen = CGSize(width: 393, height: 852)
        let insets = EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0)
        let source = CGRect(x: 16, y: 210, width: 174, height: 140)

        let collapsed = PlayerMorphTransitionMath.cardGeometry(
            progress: 1.0,
            screenSize: screen,
            safeAreaInsets: insets,
            isRegularWidth: false,
            targetRect: source
        )
        XCTAssertEqual(collapsed.rect, source)
        XCTAssertEqual(collapsed.cornerRadius, PlayerMorphTransitionMath.sourceCardCornerRadius, accuracy: 0.01)
    }

    func testVideoStageGeometryAnchorsDirectlyIntoMiniPlayerThumbnailSlot() {
        let expanded = CGRect(x: 0, y: 0, width: 393, height: 280)

        let start = PlayerMorphTransitionMath.videoStageGeometry(progress: 0, expandedStageRect: expanded)
        XCTAssertEqual(start.rect, expanded)
        XCTAssertEqual(start.cornerRadius, 0, accuracy: 0.01)
        XCTAssertEqual(start.detailChromeOpacity, 1.0, accuracy: 0.01)
        XCTAssertEqual(start.studioPaneOpacity, 1.0, accuracy: 0.01)
        XCTAssertEqual(start.miniChromeOpacity, 0.0, accuracy: 0.01)

        let end = PlayerMorphTransitionMath.videoStageGeometry(progress: 1.0, expandedStageRect: expanded)
        XCTAssertEqual(end.rect, PlayerMorphTransitionMath.miniThumbSlot)
        XCTAssertEqual(end.cornerRadius, PlayerMorphTransitionMath.miniThumbCornerRadius, accuracy: 0.01)
        XCTAssertEqual(end.detailChromeOpacity, 0.0, accuracy: 0.01)
        XCTAssertEqual(end.studioPaneOpacity, 0.0, accuracy: 0.01)
        XCTAssertEqual(end.miniChromeOpacity, 1.0, accuracy: 0.01)

        let early = PlayerMorphTransitionMath.videoStageGeometry(
            progress: PlayerMorphTransitionMath.contentFadeEndProgress,
            expandedStageRect: expanded
        )
        XCTAssertEqual(early.studioPaneOpacity, 0.0, accuracy: 0.01)
        XCTAssertEqual(early.miniChromeOpacity, 0.0, accuracy: 0.01)
    }

    func testDetailMorphGeometryMorphsStageIntoWholeSourceCard() {
        let expanded = CGRect(x: 0, y: 0, width: 393, height: 280)
        let card = CGSize(width: 174, height: 140)

        let start = PlayerMorphTransitionMath.detailMorphGeometry(
            progress: 0,
            isMiniPlayerMorph: false,
            expandedStageRect: expanded,
            cardSize: card
        )
        XCTAssertEqual(start.rect, expanded)
        XCTAssertEqual(start.studioPaneOpacity, 1.0, accuracy: 0.01)

        let end = PlayerMorphTransitionMath.detailMorphGeometry(
            progress: 1,
            isMiniPlayerMorph: false,
            expandedStageRect: expanded,
            cardSize: card
        )
        XCTAssertEqual(end.rect, CGRect(origin: .zero, size: card))
        XCTAssertEqual(end.cornerRadius, PlayerMorphTransitionMath.sourceCardCornerRadius, accuracy: 0.01)
        XCTAssertEqual(end.studioPaneOpacity, 0.0, accuracy: 0.01)
        XCTAssertEqual(end.miniChromeOpacity, 0.0, accuracy: 0.01)
    }

    func testMiniBarRevealOpacityStaysHiddenUntilFinalLandingPhase() {
        XCTAssertEqual(PlayerMorphTransitionMath.miniBarRevealOpacity(progress: 0.0), 0.0, accuracy: 0.01)
        XCTAssertEqual(PlayerMorphTransitionMath.miniBarRevealOpacity(progress: 0.65), 0.0, accuracy: 0.01)
        XCTAssertGreaterThan(PlayerMorphTransitionMath.miniBarRevealOpacity(progress: 0.82), 0.4)
        XCTAssertEqual(PlayerMorphTransitionMath.miniBarRevealOpacity(progress: 1.0), 1.0, accuracy: 0.01)
    }

    func testResolveMiniBarTargetRectPrefersMeasuredSearchBarShiftedFrame() {
        let screen = CGSize(width: 393, height: 852)
        let insets = EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0)
        // Simulated iOS 26 frame shifted upward above the bottom `.searchable` bar.
        let shifted = CGRect(x: 12, y: 688, width: 369, height: 66.5)

        let resolved = PlayerMorphTransitionMath.resolveMiniBarTargetRect(
            measuredFrame: shifted,
            screenSize: screen,
            safeAreaInsets: insets,
            isRegularWidth: false
        )
        XCTAssertEqual(resolved, shifted)

        let endCard = PlayerMorphTransitionMath.cardGeometry(
            progress: 1.0,
            screenSize: screen,
            safeAreaInsets: insets,
            isRegularWidth: false,
            targetRect: resolved,
            targetCornerRadius: PlayerMorphTransitionMath.miniBarCornerRadius
        )
        XCTAssertEqual(endCard.rect, shifted)
        XCTAssertEqual(endCard.cornerRadius, PlayerMorphTransitionMath.miniBarCornerRadius, accuracy: 0.01)

        // Falls back cleanly when unmeasured or degenerate.
        let fallback = PlayerMorphTransitionMath.resolveMiniBarTargetRect(
            measuredFrame: .zero,
            screenSize: screen,
            safeAreaInsets: insets,
            isRegularWidth: false
        )
        XCTAssertEqual(
            fallback,
            PlayerMorphTransitionMath.miniBarFrame(
                screenSize: screen,
                safeAreaInsets: insets,
                isRegularWidth: false
            )
        )
    }
}
