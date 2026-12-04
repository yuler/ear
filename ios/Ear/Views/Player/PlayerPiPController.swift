import AVFoundation
import AVKit
import Observation

@MainActor
@Observable
final class PlayerPiPController: NSObject, AVPictureInPictureControllerDelegate {
    private(set) var isSupported: Bool = AVPictureInPictureController.isPictureInPictureSupported()
    private(set) var isPossible: Bool = false
    private(set) var isActive: Bool = false

    var onPlaybackStateChange: ((Bool) -> Void)?

    private var pipController: AVPictureInPictureController?
    private weak var attachedLayer: AVPlayerLayer?
    private var possibleObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?

    func attach(to layer: AVPlayerLayer, enabled: Bool) {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isSupported = false
            isPossible = false
            return
        }
        isSupported = true

        if attachedLayer === layer, let existing = pipController {
            existing.canStartPictureInPictureAutomaticallyFromInline = enabled
            observePlayer(layer.player)
            return
        }

        detach()
        attachedLayer = layer
        observePlayer(layer.player)

        guard let controller = AVPictureInPictureController(playerLayer: layer) else {
            isPossible = false
            return
        }
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = enabled
        pipController = controller
        isPossible = controller.isPictureInPicturePossible
        possibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.new]) { [weak self] ctrl, _ in
            let possible = ctrl.isPictureInPicturePossible
            Task { @MainActor [weak self] in
                self?.isPossible = possible
            }
        }
    }

    func setEnabled(_ enabled: Bool) {
        pipController?.canStartPictureInPictureAutomaticallyFromInline = enabled
        if !enabled, isActive {
            pipController?.stopPictureInPicture()
        }
    }

    func togglePiP() {
        guard let controller = pipController else { return }
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else if controller.isPictureInPicturePossible {
            controller.startPictureInPicture()
        }
    }

    func detach() {
        if let controller = pipController, controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        }
        possibleObservation?.invalidate()
        possibleObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        pipController?.delegate = nil
        pipController = nil
        attachedLayer = nil
        isPossible = false
        isActive = false
    }

    private func observePlayer(_ player: AVPlayer?) {
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        guard let player else { return }
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] avPlayer, _ in
            let status = avPlayer.timeControlStatus
            Task { @MainActor [weak self] in
                guard let self, self.isActive else { return }
                switch status {
                case .playing:
                    self.onPlaybackStateChange?(true)
                case .paused:
                    self.onPlaybackStateChange?(false)
                default:
                    break
                }
            }
        }
    }

    nonisolated func pictureInPictureControllerWillStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.isActive = true
        }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.isActive = true
        }
    }

    nonisolated func pictureInPictureControllerWillStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.isActive = false
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.isActive = false
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor in
            self.isActive = false
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        Task { @MainActor in
            completionHandler(true)
        }
    }
}
