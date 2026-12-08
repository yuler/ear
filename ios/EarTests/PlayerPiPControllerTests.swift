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

    func testFullscreenDismissHandsPiPBackToInlineStage() {
        let controller = PlayerPiPController()
        let player = AVPlayer()
        let stageLayer = AVPlayerLayer(player: player)
        let fullscreenLayer = AVPlayerLayer(player: player)

        // Detail stage mounts.
        controller.attach(to: stageLayer, enabled: true, surface: .inlineStage)
        XCTAssertTrue(controller.preferredLayer === stageLayer)

        // Custom fullscreen opens and takes over the shared PiP attachment.
        controller.attach(to: fullscreenLayer, enabled: true, surface: .fullscreen)
        XCTAssertTrue(controller.preferredLayer === fullscreenLayer)

        // Stage re-renders while fullscreen is up: it must not steal PiP back.
        controller.attach(to: stageLayer, enabled: true, surface: .inlineStage)
        XCTAssertTrue(controller.preferredLayer === fullscreenLayer)

        // Fullscreen layer view is dismantled: PiP goes back to the still-mounted stage
        // without waiting for a stage updateUIView pass.
        controller.detach(from: fullscreenLayer)
        XCTAssertTrue(controller.preferredLayer === stageLayer)
        if controller.isSupported {
            XCTAssertTrue(controller.boundLayer === stageLayer)
        }
    }

    func testStageRemovalFallsBackToMiniplayer() {
        let controller = PlayerPiPController()
        let player = AVPlayer()
        let miniLayer = AVPlayerLayer(player: player)
        let stageLayer = AVPlayerLayer(player: player)

        controller.attach(to: miniLayer, enabled: true, surface: .miniplayer)
        controller.attach(to: stageLayer, enabled: true, surface: .inlineStage)
        XCTAssertTrue(controller.preferredLayer === stageLayer)

        controller.detach(from: stageLayer)
        XCTAssertTrue(controller.preferredLayer === miniLayer)
    }

    func testSessionDetachClearsAllHosts() {
        let controller = PlayerPiPController()
        let player = AVPlayer()
        let stageLayer = AVPlayerLayer(player: player)
        let fullscreenLayer = AVPlayerLayer(player: player)

        controller.attach(to: stageLayer, enabled: true, surface: .inlineStage)
        controller.attach(to: fullscreenLayer, enabled: true, surface: .fullscreen)

        // Session teardown (close) drops every host so nothing is revived later.
        controller.detach()
        XCTAssertNil(controller.preferredLayer)
        XCTAssertNil(controller.boundLayer)

        controller.detach(from: fullscreenLayer)
        XCTAssertNil(controller.preferredLayer)
    }
}
