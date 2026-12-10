import SwiftUI
import UIKit

/// Reliable UIKit-backed tap / double-tap / long-press layer for the video stage.
/// Separates single tap (toggle controls), double tap with location (left/center/right 1/3),
/// and press-and-hold (temporary 2x speed) without fighting SwiftUI drag gestures.
struct VideoStageGestureLayer: UIViewRepresentable {
    var enabled: Bool = true
    let onSingleTap: () -> Void
    let onDoubleTap: (DoubleTapSeekZone, CGPoint) -> Void
    let onLongPressChanged: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onSingleTap: onSingleTap,
            onDoubleTap: onDoubleTap,
            onLongPressChanged: onLongPressChanged
        )
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        singleTap.cancelsTouchesInView = false

        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.35
        longPress.allowableMovement = 18
        longPress.cancelsTouchesInView = false

        view.addGestureRecognizer(doubleTap)
        view.addGestureRecognizer(singleTap)
        view.addGestureRecognizer(longPress)

        context.coordinator.singleTap = singleTap
        context.coordinator.doubleTap = doubleTap
        context.coordinator.longPress = longPress
        context.coordinator.setEnabled(enabled)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onSingleTap = onSingleTap
        context.coordinator.onDoubleTap = onDoubleTap
        context.coordinator.onLongPressChanged = onLongPressChanged
        context.coordinator.setEnabled(enabled)
    }

    final class Coordinator: NSObject {
        var onSingleTap: () -> Void
        var onDoubleTap: (DoubleTapSeekZone, CGPoint) -> Void
        var onLongPressChanged: (Bool) -> Void

        weak var singleTap: UITapGestureRecognizer?
        weak var doubleTap: UITapGestureRecognizer?
        weak var longPress: UILongPressGestureRecognizer?
        private var isLongPressing = false

        init(
            onSingleTap: @escaping () -> Void,
            onDoubleTap: @escaping (DoubleTapSeekZone, CGPoint) -> Void,
            onLongPressChanged: @escaping (Bool) -> Void
        ) {
            self.onSingleTap = onSingleTap
            self.onDoubleTap = onDoubleTap
            self.onLongPressChanged = onLongPressChanged
        }

        func setEnabled(_ enabled: Bool) {
            singleTap?.isEnabled = enabled
            doubleTap?.isEnabled = enabled
            longPress?.isEnabled = enabled
            if !enabled && isLongPressing {
                isLongPressing = false
                onLongPressChanged(false)
            }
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
    }
}
