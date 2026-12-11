import SwiftUI
import UIKit

/// Reliable UIKit-backed tap / double-tap / long-press / fullscreen vertical-pan layer for the video stage.
/// Keeping all stage touch recognizers inside one UIView avoids SwiftUI DragGesture vs UIKit tap conflicts
/// (especially in fullscreen where tapping must always toggle controls cleanly).
struct VideoStageGestureLayer: UIViewRepresentable {
    var enabled: Bool = true
    var verticalPanEnabled: Bool = false
    var excludedPanFrame: CGRect = .zero
    var excludedTouchFrames: [CGRect] = []
    let onSingleTap: () -> Void
    let onDoubleTap: (DoubleTapSeekZone, CGPoint) -> Void
    let onLongPressChanged: (Bool) -> Void
    let onVerticalPanBegan: (FullscreenVerticalControlSide) -> Void
    let onVerticalPanChanged: (FullscreenVerticalControlSide, CGFloat) -> Void
    let onVerticalPanEnded: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onSingleTap: onSingleTap,
            onDoubleTap: onDoubleTap,
            onLongPressChanged: onLongPressChanged,
            onVerticalPanBegan: onVerticalPanBegan,
            onVerticalPanChanged: onVerticalPanChanged,
            onVerticalPanEnded: onVerticalPanEnded
        )
    }

    func makeUIView(context: Context) -> StageGestureHostView {
        let view = StageGestureHostView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isUserInteractionEnabled = true
        view.isMultipleTouchEnabled = false
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        doubleTap.delegate = context.coordinator

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        singleTap.cancelsTouchesInView = false
        singleTap.delegate = context.coordinator

        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.35
        longPress.allowableMovement = 18
        longPress.cancelsTouchesInView = false
        longPress.delegate = context.coordinator

        let verticalPan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleVerticalPan(_:)))
        verticalPan.maximumNumberOfTouches = 1
        verticalPan.cancelsTouchesInView = false
        verticalPan.delegate = context.coordinator

        view.addGestureRecognizer(doubleTap)
        view.addGestureRecognizer(singleTap)
        view.addGestureRecognizer(longPress)
        view.addGestureRecognizer(verticalPan)

        context.coordinator.singleTap = singleTap
        context.coordinator.doubleTap = doubleTap
        context.coordinator.longPress = longPress
        context.coordinator.verticalPan = verticalPan
        context.coordinator.excludedPanFrame = excludedPanFrame
        context.coordinator.excludedTouchFrames = excludedTouchFrames
        context.coordinator.setEnabled(enabled, verticalPanEnabled: verticalPanEnabled)
        return view
    }

    func updateUIView(_ uiView: StageGestureHostView, context: Context) {
        context.coordinator.onSingleTap = onSingleTap
        context.coordinator.onDoubleTap = onDoubleTap
        context.coordinator.onLongPressChanged = onLongPressChanged
        context.coordinator.onVerticalPanBegan = onVerticalPanBegan
        context.coordinator.onVerticalPanChanged = onVerticalPanChanged
        context.coordinator.onVerticalPanEnded = onVerticalPanEnded
        context.coordinator.excludedPanFrame = excludedPanFrame
        context.coordinator.excludedTouchFrames = excludedTouchFrames
        context.coordinator.setEnabled(enabled, verticalPanEnabled: verticalPanEnabled)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: StageGestureHostView, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height, width.isFinite, height.isFinite else {
            return nil
        }
        return CGSize(width: max(0, width), height: max(0, height))
    }

    final class StageGestureHostView: UIView {}

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onSingleTap: () -> Void
        var onDoubleTap: (DoubleTapSeekZone, CGPoint) -> Void
        var onLongPressChanged: (Bool) -> Void
        var onVerticalPanBegan: (FullscreenVerticalControlSide) -> Void
        var onVerticalPanChanged: (FullscreenVerticalControlSide, CGFloat) -> Void
        var onVerticalPanEnded: () -> Void
        var excludedPanFrame: CGRect = .zero
        var excludedTouchFrames: [CGRect] = []

        weak var singleTap: UITapGestureRecognizer?
        weak var doubleTap: UITapGestureRecognizer?
        weak var longPress: UILongPressGestureRecognizer?
        weak var verticalPan: UIPanGestureRecognizer?

        private var isLongPressing = false
        private var activeVerticalSide: FullscreenVerticalControlSide?

        init(
            onSingleTap: @escaping () -> Void,
            onDoubleTap: @escaping (DoubleTapSeekZone, CGPoint) -> Void,
            onLongPressChanged: @escaping (Bool) -> Void,
            onVerticalPanBegan: @escaping (FullscreenVerticalControlSide) -> Void,
            onVerticalPanChanged: @escaping (FullscreenVerticalControlSide, CGFloat) -> Void,
            onVerticalPanEnded: @escaping () -> Void
        ) {
            self.onSingleTap = onSingleTap
            self.onDoubleTap = onDoubleTap
            self.onLongPressChanged = onLongPressChanged
            self.onVerticalPanBegan = onVerticalPanBegan
            self.onVerticalPanChanged = onVerticalPanChanged
            self.onVerticalPanEnded = onVerticalPanEnded
        }

        func setEnabled(_ enabled: Bool, verticalPanEnabled: Bool) {
            singleTap?.isEnabled = enabled
            doubleTap?.isEnabled = enabled
            longPress?.isEnabled = enabled
            verticalPan?.isEnabled = enabled && verticalPanEnabled
            if !enabled && isLongPressing {
                isLongPressing = false
                onLongPressChanged(false)
            }
            if !(enabled && verticalPanEnabled), activeVerticalSide != nil {
                activeVerticalSide = nil
                onVerticalPanEnded()
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view = gestureRecognizer.view else { return true }
            let location = touch.location(in: view)
            if excludedTouchFrames.contains(where: { !$0.isEmpty && $0.contains(location) }) {
                return false
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Keep our own stage recognizers mutually exclusive, but allow simultaneous recognition
            // with ancestor SwiftUI gestures (e.g. left-edge dismiss DragGesture) so they never block
            // stage taps or vertical brightness/volume pans.
            guard let view = gestureRecognizer.view else { return false }
            return otherGestureRecognizer.view !== view
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === verticalPan,
                  let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let view = pan.view else {
                return true
            }
            let location = pan.location(in: view)
            // Preserve left-edge swipe-right to dismiss / exit fullscreen.
            if location.x <= PlayerPullDownDismissMath.edgeExclusionWidth {
                return false
            }
            if !excludedPanFrame.isEmpty && excludedPanFrame.contains(location) {
                return false
            }
            if excludedTouchFrames.contains(where: { !$0.isEmpty && $0.contains(location) }) {
                return false
            }
            let velocity = pan.velocity(in: view)
            return abs(velocity.y) >= abs(velocity.x) * 1.2
        }

        @objc func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended else { return }
            onSingleTap()
        }

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let view = recognizer.view else { return }
            let loc = recognizer.location(in: view)
            let zone = PlayerGestureMath.doubleTapZone(locationX: loc.x, width: view.bounds.width)
            onDoubleTap(zone, loc)
        }

        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began:
                isLongPressing = true
                onLongPressChanged(true)
            case .ended, .cancelled, .failed:
                if isLongPressing {
                    isLongPressing = false
                    onLongPressChanged(false)
                }
            default:
                break
            }
        }

        @objc func handleVerticalPan(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            switch recognizer.state {
            case .began:
                let loc = recognizer.location(in: view)
                let side = PlayerGestureMath.fullscreenVerticalSide(locationX: loc.x, width: max(1, view.bounds.width))
                activeVerticalSide = side
                onVerticalPanBegan(side)
            case .changed:
                guard let side = activeVerticalSide else { return }
                let translationY = recognizer.translation(in: view).y
                onVerticalPanChanged(side, translationY)
            case .ended, .cancelled, .failed:
                if activeVerticalSide != nil {
                    activeVerticalSide = nil
                    onVerticalPanEnded()
                }
            default:
                break
            }
        }
    }
}
