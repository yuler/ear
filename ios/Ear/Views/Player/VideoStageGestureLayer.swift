import OSLog
import SwiftUI
import UIKit

/// Debug logging for stage touches; read on device with Console.app (enable "Include Debug Messages").
enum PlayerGestureLog {
    static let logger = Logger(subsystem: "dev.yuler.ear", category: "player.gestures")
}

/// Reliable UIKit-backed tap / double-tap / long-press / fullscreen vertical-pan layer for the video stage.
/// Keeping all stage touch recognizers inside one UIView avoids SwiftUI DragGesture vs UIKit tap conflicts
/// (especially in fullscreen where tapping must always toggle controls cleanly).
struct VideoStageGestureLayer: UIViewRepresentable {
    var enabled: Bool = true
    var verticalPanEnabled: Bool = false
    var resetToken: Int = 0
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
        // Multi-touch must stay enabled: with it off, UIKit drops every touch that starts while another
        // finger (e.g. a thumb gripping the edge of the full-bleed fullscreen stage) is still down.
        view.isMultipleTouchEnabled = true
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        doubleTap.delaysTouchesBegan = false
        doubleTap.delaysTouchesEnded = false
        doubleTap.delegate = context.coordinator

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        singleTap.cancelsTouchesInView = false
        singleTap.delaysTouchesBegan = false
        singleTap.delaysTouchesEnded = false
        singleTap.delegate = context.coordinator

        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.35
        longPress.allowableMovement = 18
        longPress.cancelsTouchesInView = false
        longPress.delaysTouchesBegan = false
        longPress.delaysTouchesEnded = false
        longPress.delegate = context.coordinator

        let verticalPan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleVerticalPan(_:)))
        verticalPan.maximumNumberOfTouches = 1
        verticalPan.cancelsTouchesInView = false
        verticalPan.delaysTouchesBegan = false
        verticalPan.delaysTouchesEnded = false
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
        context.coordinator.lastResetToken = resetToken
        view.coordinator = context.coordinator
        context.coordinator.setEnabled(enabled, verticalPanEnabled: verticalPanEnabled)
        return view
    }

    func updateUIView(_ uiView: StageGestureHostView, context: Context) {
        uiView.coordinator = context.coordinator
        context.coordinator.onSingleTap = onSingleTap
        context.coordinator.onDoubleTap = onDoubleTap
        context.coordinator.onLongPressChanged = onLongPressChanged
        context.coordinator.onVerticalPanBegan = onVerticalPanBegan
        context.coordinator.onVerticalPanChanged = onVerticalPanChanged
        context.coordinator.onVerticalPanEnded = onVerticalPanEnded
        context.coordinator.excludedPanFrame = excludedPanFrame
        context.coordinator.excludedTouchFrames = excludedTouchFrames
        if context.coordinator.lastResetToken != resetToken {
            context.coordinator.lastResetToken = resetToken
            context.coordinator.resetRecognizers(in: uiView, enabled: enabled, verticalPanEnabled: verticalPanEnabled)
        } else {
            context.coordinator.setEnabled(enabled, verticalPanEnabled: verticalPanEnabled)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: StageGestureHostView, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height, width.isFinite, height.isFinite else {
            return nil
        }
        return CGSize(width: max(0, width), height: max(0, height))
    }

    final class StageGestureHostView: UIView {
        private struct TrackedTouch {
            let startTime: TimeInterval
            let startLocation: CGPoint
            var maxDistance: CGFloat
            let startedWithOtherTouches: Bool
        }

        weak var coordinator: Coordinator?
        private var trackedTouches: [ObjectIdentifier: TrackedTouch] = [:]

        func resetTrackedTouches() {
            trackedTouches.removeAll()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                trackedTouches.removeAll()
            }
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            let hadOther = !trackedTouches.isEmpty
            for touch in touches {
                let loc = touch.location(in: self)
                trackedTouches[ObjectIdentifier(touch)] = TrackedTouch(
                    startTime: touch.timestamp,
                    startLocation: loc,
                    maxDistance: 0,
                    startedWithOtherTouches: hadOther
                )
            }
            if let touch = touches.first {
                let loc = touch.location(in: self)
                PlayerGestureLog.logger.debug(
                    "stage touch began at (\(Double(loc.x)), \(Double(loc.y))) in \(Double(self.bounds.width))x\(Double(self.bounds.height)) activeTouches=\(self.trackedTouches.count)"
                )
            }
            super.touchesBegan(touches, with: event)
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                let id = ObjectIdentifier(touch)
                guard var entry = trackedTouches[id] else { continue }
                let loc = touch.location(in: self)
                let dist = hypot(loc.x - entry.startLocation.x, loc.y - entry.startLocation.y)
                if dist > entry.maxDistance {
                    entry.maxDistance = dist
                    trackedTouches[id] = entry
                }
            }
            super.touchesMoved(touches, with: event)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            var endedEntries: [(UITouch, TrackedTouch)] = []
            for touch in touches {
                if let entry = trackedTouches.removeValue(forKey: ObjectIdentifier(touch)) {
                    endedEntries.append((touch, entry))
                }
            }
            super.touchesEnded(touches, with: event)

            guard let coordinator, endedEntries.count == 1, let (touch, entry) = endedEntries.first else {
                return
            }
            let location = touch.location(in: self)
            let duration = max(0, touch.timestamp - entry.startTime)
            // Treat remaining touches as a resting palm/thumb only if at least one landed before
            // this tap (avoiding false taps during simultaneous two-finger pinch gestures).
            let hasRestingOtherTouch = trackedTouches.values.contains { other in
                (entry.startTime - other.startTime) >= 0.12 || other.maxDistance <= 24
            } && entry.startedWithOtherTouches
            coordinator.handleTouchEndedFallback(
                location: location,
                duration: duration,
                maxTravel: entry.maxDistance,
                hadOtherTouch: hasRestingOtherTouch,
                remainingTouches: trackedTouches.count
            )
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                trackedTouches.removeValue(forKey: ObjectIdentifier(touch))
            }
            super.touchesCancelled(touches, with: event)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onSingleTap: () -> Void
        var onDoubleTap: (DoubleTapSeekZone, CGPoint) -> Void
        var onLongPressChanged: (Bool) -> Void
        var onVerticalPanBegan: (FullscreenVerticalControlSide) -> Void
        var onVerticalPanChanged: (FullscreenVerticalControlSide, CGFloat) -> Void
        var onVerticalPanEnded: () -> Void
        var excludedPanFrame: CGRect = .zero
        var excludedTouchFrames: [CGRect] = []
        var lastResetToken: Int = 0

        weak var singleTap: UITapGestureRecognizer?
        weak var doubleTap: UITapGestureRecognizer?
        weak var longPress: UILongPressGestureRecognizer?
        weak var verticalPan: UIPanGestureRecognizer?

        private var isEnabled = true
        private var isLongPressing = false
        private var activeVerticalSide: FullscreenVerticalControlSide?
        private var lastRecognizerActionTime: TimeInterval = 0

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
            isEnabled = enabled
            let panEnabled = enabled && verticalPanEnabled
            if singleTap?.isEnabled != enabled { singleTap?.isEnabled = enabled }
            if doubleTap?.isEnabled != enabled { doubleTap?.isEnabled = enabled }
            if longPress?.isEnabled != enabled { longPress?.isEnabled = enabled }
            if verticalPan?.isEnabled != panEnabled { verticalPan?.isEnabled = panEnabled }
            if !enabled && isLongPressing {
                isLongPressing = false
                onLongPressChanged(false)
            }
            if !panEnabled, activeVerticalSide != nil {
                activeVerticalSide = nil
                onVerticalPanEnded()
            }
        }

        /// Cycles all recognizers off and back on so no UIKit recognizer stays wedged in
        /// `.began`/`.changed`/`.failed` across orientation changes or system interruptions.
        func resetRecognizers(in view: StageGestureHostView, enabled: Bool, verticalPanEnabled: Bool) {
            PlayerGestureLog.logger.debug("resetting stage gesture recognizers (enabled=\(enabled))")
            view.resetTrackedTouches()
            singleTap?.isEnabled = false
            doubleTap?.isEnabled = false
            longPress?.isEnabled = false
            verticalPan?.isEnabled = false
            if isLongPressing {
                isLongPressing = false
                onLongPressChanged(false)
            }
            if activeVerticalSide != nil {
                activeVerticalSide = nil
                onVerticalPanEnded()
            }
            isEnabled = enabled
            let panEnabled = enabled && verticalPanEnabled
            singleTap?.isEnabled = enabled
            doubleTap?.isEnabled = enabled
            longPress?.isEnabled = enabled
            verticalPan?.isEnabled = panEnabled
        }

        func handleTouchEndedFallback(
            location: CGPoint,
            duration: TimeInterval,
            maxTravel: CGFloat,
            hadOtherTouch: Bool,
            remainingTouches: Int
        ) {
            let inExcluded = excludedTouchFrames.contains { !$0.isEmpty && $0.contains(location) }
            let sinceAction = CACurrentMediaTime() - lastRecognizerActionTime
            guard PlayerGestureMath.shouldTriggerMultiTouchTapFallback(
                enabled: isEnabled,
                hadOtherTouch: hadOtherTouch,
                duration: duration,
                maxTravel: maxTravel,
                inExcludedFrame: inExcluded,
                secondsSinceRecognizerAction: sinceAction
            ) else {
                return
            }
            lastRecognizerActionTime = CACurrentMediaTime()
            PlayerGestureLog.logger.debug(
                "multi-touch tap fallback fired at (\(Double(location.x)), \(Double(location.y))) remainingTouches=\(remainingTouches)"
            )
            onSingleTap()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view = gestureRecognizer.view else { return true }
            let location = touch.location(in: view)
            if let frame = excludedTouchFrames.first(where: { !$0.isEmpty && $0.contains(location) }) {
                PlayerGestureLog.logger.debug(
                    "\(self.name(of: gestureRecognizer), privacy: .public) rejected touch at (\(Double(location.x)), \(Double(location.y))): inside control bar \(String(describing: frame), privacy: .public), bounds \(String(describing: view.bounds), privacy: .public)"
                )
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
                PlayerGestureLog.logger.debug("vertical pan rejected: starts in left-edge dismiss zone x=\(Double(location.x))")
                return false
            }
            if !excludedPanFrame.isEmpty && excludedPanFrame.contains(location) {
                PlayerGestureLog.logger.debug("vertical pan rejected: starts on seek bar")
                return false
            }
            if excludedTouchFrames.contains(where: { !$0.isEmpty && $0.contains(location) }) {
                PlayerGestureLog.logger.debug("vertical pan rejected: starts on a control bar")
                return false
            }
            let velocity = pan.velocity(in: view)
            let isVertical = abs(velocity.y) >= abs(velocity.x) * 1.2
            if !isVertical {
                PlayerGestureLog.logger.debug("vertical pan rejected: mostly horizontal")
            }
            return isVertical
        }

        @objc func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended else { return }
            lastRecognizerActionTime = CACurrentMediaTime()
            PlayerGestureLog.logger.debug("single tap recognized")
            onSingleTap()
        }

        private func name(of recognizer: UIGestureRecognizer) -> String {
            if recognizer === singleTap { return "singleTap" }
            if recognizer === doubleTap { return "doubleTap" }
            if recognizer === longPress { return "longPress" }
            if recognizer === verticalPan { return "verticalPan" }
            return String(describing: type(of: recognizer))
        }

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let view = recognizer.view else { return }
            lastRecognizerActionTime = CACurrentMediaTime()
            let loc = recognizer.location(in: view)
            let zone = PlayerGestureMath.doubleTapZone(locationX: loc.x, width: view.bounds.width)
            onDoubleTap(zone, loc)
        }

        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began:
                lastRecognizerActionTime = CACurrentMediaTime()
                isLongPressing = true
                onLongPressChanged(true)
            case .ended, .cancelled, .failed:
                if isLongPressing {
                    lastRecognizerActionTime = CACurrentMediaTime()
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
                lastRecognizerActionTime = CACurrentMediaTime()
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
                    lastRecognizerActionTime = CACurrentMediaTime()
                    activeVerticalSide = nil
                    onVerticalPanEnded()
                }
            default:
                break
            }
        }
    }
}
