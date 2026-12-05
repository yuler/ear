import AVFoundation
import Observation
import XCTest
@testable import Ear

@MainActor
final class PlayerPiPControllerTests: XCTestCase {
    func testRepeatedAttachDoesNotTriggerSynchronousObservationInvalidation() {
        let controller = PlayerPiPController()
        let player = AVPlayer()
        let layer = AVPlayerLayer(player: player)

        var invalidations = 0
        withObservationTracking {
            _ = controller.isSupported
            _ = controller.isPossible
            _ = controller.isActive
        } onChange: {
            invalidations += 1
        }

        // Simulates InlineAVPlayerLayerView.makeUIView followed by repeated updateUIView calls.
        controller.attach(to: layer, enabled: true)
        XCTAssertEqual(invalidations, 0, "Initial attach must not synchronously mutate @Observable properties during view updates")

        for _ in 0..<5 {
            withObservationTracking {
                _ = controller.isSupported
                _ = controller.isPossible
                _ = controller.isActive
            } onChange: {
                invalidations += 1
            }
            controller.attach(to: layer, enabled: true)
        }

        XCTAssertEqual(invalidations, 0, "Repeated attach on the same layer must not trigger SwiftUI re-render loops")
        controller.detach()
    }

    func testDetachWhenAlreadyIdleDoesNotTriggerObservationInvalidation() {
        let controller = PlayerPiPController()

        var invalidations = 0
        withObservationTracking {
            _ = controller.isSupported
            _ = controller.isPossible
            _ = controller.isActive
        } onChange: {
            invalidations += 1
        }

        controller.detach()
        XCTAssertEqual(invalidations, 0)
    }
}
