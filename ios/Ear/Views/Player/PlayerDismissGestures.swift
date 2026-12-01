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
}

@MainActor
@Observable
final class PlayerPullDownState {
    var offset: CGFloat = 0
    private var hapticFired = false

    func handleChanged(_ translationY: CGFloat) {
        offset = PlayerPullDownDismissMath.visualOffset(for: translationY)
        if translationY >= PlayerPullDownDismissMath.dismissDistanceThreshold {
            if !hapticFired {
                hapticFired = true
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        } else {
            hapticFired = false
        }
    }

    func handleEnded(translationY: CGFloat, predictedY: CGFloat, onDismiss: () -> Void) {
        hapticFired = false
        if PlayerPullDownDismissMath.shouldDismiss(
            translationY: translationY,
            predictedEndTranslationY: predictedY
        ) {
            onDismiss()
        } else {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                offset = 0
            }
        }
    }
}

struct PlayerDismissModifier: ViewModifier {
    let pullDown: PlayerPullDownState

    func body(content: Content) -> some View {
        content
            .scaleEffect(PlayerPullDownDismissMath.visualScale(for: pullDown.offset))
            .offset(y: pullDown.offset)
            .background {
                InteractivePopGestureEnabler()
                    .frame(width: 0, height: 0)
            }
    }
}

/// Re-enables UIKit's native left-edge swipe-back gesture on a NavigationStack destination
/// that hides its navigation bar via `.toolbar(.hidden, for: .navigationBar)`.
struct InteractivePopGestureEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> EnablerViewController {
        EnablerViewController()
    }

    func updateUIViewController(_ uiViewController: EnablerViewController, context: Context) {
        uiViewController.attachIfNeeded()
    }

    final class EnablerViewController: UIViewController, UIGestureRecognizerDelegate {
        private weak var attachedNavController: UINavigationController?
        private weak var previousDelegate: (any UIGestureRecognizerDelegate)?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            attachIfNeeded()
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent == nil {
                restoreIfNeeded()
            } else {
                attachIfNeeded()
            }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            restoreIfNeeded()
        }

        func attachIfNeeded() {
            guard let nav = navigationController, let pop = nav.interactivePopGestureRecognizer else { return }
            if attachedNavController !== nav {
                restoreIfNeeded()
                attachedNavController = nav
                previousDelegate = pop.delegate
            }
            pop.isEnabled = true
            if pop.delegate !== self {
                pop.delegate = self
            }
        }

        private func restoreIfNeeded() {
            guard let nav = attachedNavController, let pop = nav.interactivePopGestureRecognizer else { return }
            if pop.delegate === self {
                pop.delegate = previousDelegate
            }
            attachedNavController = nil
            previousDelegate = nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let nav = attachedNavController else { return false }
            return nav.viewControllers.count > 1
        }
    }
}
