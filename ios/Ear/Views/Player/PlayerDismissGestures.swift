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

    /// Maps an interactive drag distance (pull-down or left-edge swipe) into a 0...0.55 collapse progress.
    public static func interactiveProgress(for distance: CGFloat, travelDistance: CGFloat = 320) -> CGFloat {
        guard travelDistance > 0 else { return 0 }
        let clamped = max(0, distance)
        return min(0.55, clamped / travelDistance)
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
        horizontalOffset = min(56, clamped * 0.22)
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
    let onDismiss: () -> Void

    @State private var edgeSwipeActive = false
    @State private var edgeSwipeRejected = false

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .global)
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
                    }
            )
    }
}

@MainActor
@Observable
final class PlayerPresentationCoordinator {
    var selectedVideoId: String?
    var collapseProgress: CGFloat = 0
    let pullDown = PlayerPullDownState()

    private var transitionGeneration: Int = 0
    private var dismissTask: Task<Void, Never>?

    func present(videoId: String, fromMiniPlayer: Bool, session: PlayerSession) {
        transitionGeneration += 1
        let gen = transitionGeneration
        dismissTask?.cancel()
        pullDown.resetImmediate()

        if selectedVideoId == videoId {
            session.isDetailPresented = true
            withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                collapseProgress = 0
            }
            return
        }

        // Switching directly to another video while player is already open: no bounce transition.
        if selectedVideoId != nil && collapseProgress < 0.05 {
            selectedVideoId = videoId
            collapseProgress = 0
            return
        }

        collapseProgress = fromMiniPlayer ? 1.0 : 0.28
        selectedVideoId = videoId
        DispatchQueue.main.async { [weak self] in
            guard let self, self.transitionGeneration == gen else { return }
            withAnimation(.spring(response: fromMiniPlayer ? 0.36 : 0.30, dampingFraction: 0.88)) {
                self.collapseProgress = 0
            }
        }
    }

    func dismissToMiniPlayer(session: PlayerSession) {
        guard let videoId = selectedVideoId else { return }
        transitionGeneration += 1
        let gen = transitionGeneration
        dismissTask?.cancel()

        session.handleDetailDismissed(for: videoId)

        let startProgress = max(collapseProgress, pullDown.collapseProgress)
        collapseProgress = startProgress
        pullDown.resetImmediate()

        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            collapseProgress = 1.0
        }

        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(340))
            guard let self, !Task.isCancelled, self.transitionGeneration == gen else { return }
            self.selectedVideoId = nil
            self.collapseProgress = 0
        }
    }
}

struct PlayerOverlayContainer<Content: View>: View {
    let collapseProgress: CGFloat
    let pullDown: PlayerPullDownState
    let isRegularWidth: Bool
    @ViewBuilder let content: (EdgeInsets) -> Content

    var body: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let p = min(1, max(0, max(collapseProgress, pullDown.collapseProgress)))
            let fullH = max(1, geo.size.height + insets.top + insets.bottom)
            let fullW = max(1, geo.size.width + insets.leading + insets.trailing)
            let edgeOffset = PlayerPullDownDismissMath.edgeToEdgeOffset(for: insets)
            let miniBarHeight: CGFloat = 66
            let targetWidth = min(isRegularWidth ? 460 : fullW - 24, fullW - 24)
            let targetScale = max(0.18, min(0.85, min(targetWidth / fullW, miniBarHeight / fullH)))
            let scale = 1.0 - p * (1.0 - targetScale)
            let targetBottomY = geo.size.height - 10 - miniBarHeight * 0.5
            let fullCenterY = geo.size.height * 0.5
            let targetOffsetY = max(0, targetBottomY - fullCenterY)
            let offsetY = p * targetOffsetY
            let offsetX = pullDown.isDragging ? pullDown.horizontalOffset : 0
            let cornerRadius: CGFloat = p > 0.001 ? min(28, 12 + p * 16) : 0
            let opacity: Double = p <= 0.68 ? 1.0 : max(0, Double(1.0 - (p - 0.68) / 0.32))
            let scrimOpacity = Double(max(0, 1.0 - p * 1.4)) * 0.42

            ZStack {
                Color.black
                    .opacity(scrimOpacity)
                    .frame(width: fullW, height: fullH)
                    .offset(x: edgeOffset.width, y: edgeOffset.height)
                    .allowsHitTesting(false)

                content(insets)
                    .frame(width: fullW, height: fullH)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .shadow(color: .black.opacity(p > 0.01 ? 0.24 : 0), radius: 18, y: 8)
                    .scaleEffect(scale)
                    .offset(x: edgeOffset.width + offsetX, y: edgeOffset.height + offsetY)
                    .opacity(opacity)
            }
            .allowsHitTesting(collapseProgress < 0.5)
        }
    }
}
