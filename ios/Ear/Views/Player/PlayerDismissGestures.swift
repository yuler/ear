// Overlay coordinator & hosts: PlayerOverlayPresentation.swift
import Observation
import SwiftUI
import UIKit

/// Pure math for the video-stage vertical pull-down-to-dismiss gesture.
public enum PlayerPullDownDismissMath {
    public static let edgeExclusionWidth: CGFloat = 28
    public static let dismissDistanceThreshold: CGFloat = 84
    public static let dismissPredictedThreshold: CGFloat = 150
    public static let verticalDominanceRatio: CGFloat = 1.3

    public static func shouldAcceptStart(locationX: CGFloat) -> Bool {
        locationX >= edgeExclusionWidth
    }

    public static func shouldAcceptStart(location: CGPoint, excluding excludedFrames: [CGRect] = []) -> Bool {
        shouldAcceptStart(locationX: location.x) && !excludedFrames.contains { $0.contains(location) }
    }

    public static func isVerticalPullDown(translation: CGSize) -> Bool {
        translation.height > 0 && translation.height >= abs(translation.width) * verticalDominanceRatio
    }

    public static func visualOffset(for translationY: CGFloat) -> CGFloat {
        let clamped = max(0, translationY)
        if clamped <= 120 {
            return clamped
        }
        return 120 + (clamped - 120) * 0.45
    }

    public static func visualScale(for offsetY: CGFloat) -> CGFloat {
        max(0.92, 1.0 - (max(0, offsetY) / 1400.0))
    }

    public static func shouldDismiss(translationY: CGFloat, predictedEndTranslationY: CGFloat) -> Bool {
        translationY >= dismissDistanceThreshold || predictedEndTranslationY >= dismissPredictedThreshold
    }

    public static func isLeftEdgeSwipeStart(locationX: CGFloat) -> Bool {
        locationX >= 0 && locationX <= edgeExclusionWidth
    }

    public static func isHorizontalRightSwipe(translation: CGSize) -> Bool {
        translation.width > 0 && translation.width >= abs(translation.height) * verticalDominanceRatio
    }

    public static func shouldDismissEdgeSwipe(translationX: CGFloat, predictedEndTranslationX: CGFloat) -> Bool {
        translationX >= dismissDistanceThreshold || predictedEndTranslationX >= dismissPredictedThreshold
    }

    /// Maps an interactive drag distance (pull-down or left-edge swipe) into a 0...0.95 collapse progress.
    /// Tracks 1:1 through 0.8 and gently damps above 0.8 so the gesture never hits a hard wall mid-screen.
    public static func interactiveProgress(for distance: CGFloat, travelDistance: CGFloat = 320) -> CGFloat {
        guard travelDistance > 0 else { return 0 }
        let clamped = max(0, distance)
        let raw = clamped / travelDistance
        if raw <= 0.8 {
            return raw
        }
        return min(0.95, 0.8 + (raw - 0.8) * 0.25)
    }

    /// Offset required to align a full-bleed child inside a safe-area-inset GeometryReader
    /// (whose origin sits at `(insets.leading, insets.top)`) to screen `(0, 0)`.
    public static func edgeToEdgeOffset(for insets: EdgeInsets) -> CGSize {
        CGSize(width: -insets.leading, height: -insets.top)
    }
}

@MainActor
@Observable
final class PlayerPullDownState {
    var offset: CGFloat = 0
    var horizontalOffset: CGFloat = 0
    var collapseProgress: CGFloat = 0
    var isDragging: Bool = false
    private var hapticFired = false

    func handleChanged(_ translationY: CGFloat) {
        isDragging = true
        offset = PlayerPullDownDismissMath.visualOffset(for: translationY)
        horizontalOffset = 0
        collapseProgress = PlayerPullDownDismissMath.interactiveProgress(for: offset)
        updateHaptic(reachedThreshold: translationY >= PlayerPullDownDismissMath.dismissDistanceThreshold)
    }

    func handleEnded(translationY: CGFloat, predictedY: CGFloat, onDismiss: () -> Void) {
        hapticFired = false
        isDragging = false
        if PlayerPullDownDismissMath.shouldDismiss(
            translationY: translationY,
            predictedEndTranslationY: predictedY
        ) {
            onDismiss()
        } else {
            resetInteractive()
        }
    }

    func handleEdgeSwipeChanged(_ translationX: CGFloat) {
        isDragging = true
        let clamped = max(0, translationX)
        horizontalOffset = 0
        offset = clamped * 0.45
        collapseProgress = PlayerPullDownDismissMath.interactiveProgress(for: clamped, travelDistance: 260)
        updateHaptic(reachedThreshold: clamped >= PlayerPullDownDismissMath.dismissDistanceThreshold)
    }

    func handleEdgeSwipeEnded(translationX: CGFloat, predictedX: CGFloat, onDismiss: () -> Void) {
        hapticFired = false
        isDragging = false
        if PlayerPullDownDismissMath.shouldDismissEdgeSwipe(
            translationX: translationX,
            predictedEndTranslationX: predictedX
        ) {
            onDismiss()
        } else {
            resetInteractive()
        }
    }

    func resetInteractive() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            offset = 0
            horizontalOffset = 0
            collapseProgress = 0
        }
    }

    func resetImmediate() {
        offset = 0
        horizontalOffset = 0
        collapseProgress = 0
        isDragging = false
        hapticFired = false
    }

    private func updateHaptic(reachedThreshold: Bool) {
        if reachedThreshold {
            if !hapticFired {
                hapticFired = true
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        } else {
            hapticFired = false
        }
    }
}

struct PlayerDismissModifier: ViewModifier {
    let pullDown: PlayerPullDownState
    var isEnabled: Bool = true
    let onDismiss: () -> Void

    @GestureState private var isGestureActive = false
    @State private var edgeSwipeActive = false
    @State private var edgeSwipeRejected = false

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .global)
                    .updating($isGestureActive) { _, state, _ in
                        state = true
                    }
                    .onChanged { value in
                        if !edgeSwipeActive && !edgeSwipeRejected {
                            guard PlayerPullDownDismissMath.isLeftEdgeSwipeStart(locationX: value.startLocation.x),
                                  PlayerPullDownDismissMath.isHorizontalRightSwipe(translation: value.translation) else {
                                edgeSwipeRejected = true
                                return
                            }
                            edgeSwipeActive = true
                        }
                        guard edgeSwipeActive else { return }
                        pullDown.handleEdgeSwipeChanged(value.translation.width)
                    }
                    .onEnded { value in
                        defer {
                            edgeSwipeActive = false
                            edgeSwipeRejected = false
                        }
                        guard edgeSwipeActive else { return }
                        pullDown.handleEdgeSwipeEnded(
                            translationX: value.translation.width,
                            predictedX: value.predictedEndTranslation.width,
                            onDismiss: onDismiss
                        )
                    },
                including: isEnabled ? .all : .none
            )
            .onChange(of: isGestureActive) { _, active in
                // If iOS cancels the DragGesture (e.g. system edge gesture or rotation), `onEnded`
                // never fires. Reset local tracking and interactive progress so the player never locks up.
                if !active && (edgeSwipeActive || edgeSwipeRejected || pullDown.isDragging) {
                    edgeSwipeActive = false
                    edgeSwipeRejected = false
                    if pullDown.isDragging {
                        pullDown.isDragging = false
                        pullDown.resetInteractive()
                    }
                }
            }
            .onChange(of: isEnabled) { _, enabled in
                if !enabled {
                    edgeSwipeActive = false
                    edgeSwipeRejected = false
                }
            }
    }
}
