import SwiftUI
import UIKit

/// Independent fullscreen escape-hatch gestures mounted outside `VideoStageGestureLayer`:
/// 1. Two-finger pinch-in exits fullscreen back to the detail page.
/// 2. Safe-area-aware left-edge swipe right exits fullscreen back to the detail page
///    without shrinking the view toward the Home mini-player.
/// 3. Hardware keyboard Escape exits fullscreen when no modal sheet is presented.
struct FullscreenEscapeModifier: ViewModifier {
    let isFullscreen: Bool
    let leadingSafeArea: CGFloat
    let allowEscapeKey: Bool
    let onExitFullscreen: () -> Void

    @GestureState private var isPinchActive = false
    @State private var pinchScale: CGFloat = 1.0
    @State private var pinchHapticFired = false

    @GestureState private var isEdgeDragActive = false
    @State private var edgeSwipeActive = false
    @State private var edgeSwipeRejected = false
    @State private var edgeTranslationX: CGFloat = 0
    @State private var edgeHapticFired = false

    private var activeVisualScale: CGFloat {
        guard isFullscreen else { return 1.0 }
        if pinchScale < 0.999 {
            return FullscreenEscapeMath.visualScale(forPinchScale: pinchScale)
        }
        if edgeSwipeActive {
            return FullscreenEscapeMath.visualEdgeSwipeFeedback(translationX: edgeTranslationX).scale
        }
        return 1.0
    }

    private var activeVisualOffsetX: CGFloat {
        guard isFullscreen, edgeSwipeActive else { return 0 }
        return FullscreenEscapeMath.visualEdgeSwipeFeedback(translationX: edgeTranslationX).offsetX
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(activeVisualScale)
            .offset(x: activeVisualOffsetX)
            .simultaneousGesture(
                MagnifyGesture()
                    .updating($isPinchActive) { _, state, _ in
                        state = true
                    }
                    .onChanged { value in
                        pinchScale = value.magnification
                        let reached = FullscreenEscapeMath.shouldExitForPinch(scale: value.magnification)
                        if reached {
                            if !pinchHapticFired {
                                pinchHapticFired = true
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                        } else {
                            pinchHapticFired = false
                        }
                    }
                    .onEnded { value in
                        let shouldExit = FullscreenEscapeMath.shouldExitForPinch(scale: value.magnification)
                        pinchHapticFired = false
                        if shouldExit {
                            PlayerGestureLog.logger.debug(
                                "fullscreen escape: pinch-in magnification=\(Double(value.magnification))"
                            )
                            pinchScale = 1.0
                            onExitFullscreen()
                        } else {
                            resetPinchInteractive()
                        }
                    },
                including: isFullscreen ? .all : .none
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .global)
                    .updating($isEdgeDragActive) { _, state, _ in
                        state = true
                    }
                    .onChanged { value in
                        if !edgeSwipeActive && !edgeSwipeRejected {
                            guard FullscreenEscapeMath.isFullscreenLeftEdgeStart(
                                locationX: value.startLocation.x,
                                leadingSafeArea: leadingSafeArea
                            ),
                                PlayerPullDownDismissMath.isHorizontalRightSwipe(translation: value.translation) else {
                                edgeSwipeRejected = true
                                return
                            }
                            edgeSwipeActive = true
                        }
                        guard edgeSwipeActive else { return }
                        let clamped = max(0, value.translation.width)
                        edgeTranslationX = clamped
                        if clamped >= PlayerPullDownDismissMath.dismissDistanceThreshold {
                            if !edgeHapticFired {
                                edgeHapticFired = true
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                        } else {
                            edgeHapticFired = false
                        }
                    }
                    .onEnded { value in
                        let wasActive = edgeSwipeActive
                        edgeSwipeActive = false
                        edgeSwipeRejected = false
                        edgeHapticFired = false
                        guard wasActive else { return }
                        if PlayerPullDownDismissMath.shouldDismissEdgeSwipe(
                            translationX: value.translation.width,
                            predictedEndTranslationX: value.predictedEndTranslation.width
                        ) {
                            PlayerGestureLog.logger.debug(
                                "fullscreen escape: left-edge swipe dx=\(Double(value.translation.width))"
                            )
                            edgeTranslationX = 0
                            onExitFullscreen()
                        } else {
                            resetEdgeInteractive()
                        }
                    },
                including: isFullscreen ? .all : .none
            )
            .background {
                if isFullscreen && allowEscapeKey {
                    Button("") {
                        PlayerGestureLog.logger.debug("fullscreen escape: hardware Escape key")
                        onExitFullscreen()
                    }
                    .keyboardShortcut(.escape, modifiers: [])
                    .labelsHidden()
                    .frame(width: 0, height: 0)
                    .opacity(0.001)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .onChange(of: isPinchActive) { _, active in
                if !active && (pinchScale != 1.0 || pinchHapticFired) {
                    pinchHapticFired = false
                    resetPinchInteractive()
                }
            }
            .onChange(of: isEdgeDragActive) { _, active in
                if !active && (edgeSwipeActive || edgeSwipeRejected || edgeTranslationX != 0 || edgeHapticFired) {
                    edgeSwipeActive = false
                    edgeSwipeRejected = false
                    edgeHapticFired = false
                    resetEdgeInteractive()
                }
            }
            .onChange(of: isFullscreen) { _, _ in
                pinchScale = 1.0
                pinchHapticFired = false
                edgeSwipeActive = false
                edgeSwipeRejected = false
                edgeTranslationX = 0
                edgeHapticFired = false
            }
    }

    private func resetPinchInteractive() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            pinchScale = 1.0
        }
    }

    private func resetEdgeInteractive() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            edgeTranslationX = 0
        }
    }
}
