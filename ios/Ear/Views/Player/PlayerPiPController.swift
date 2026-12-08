import AVFoundation
import AVKit
import Observation

@MainActor
@Observable
final class PlayerPiPController: NSObject, AVPictureInPictureControllerDelegate {
    let isSupported: Bool = AVPictureInPictureController.isPictureInPictureSupported()
    private(set) var isPossible: Bool = false
    private(set) var isActive: Bool = false

    @ObservationIgnored var onPlaybackStateChange: ((Bool) -> Void)?
    @ObservationIgnored var onRestoreUserInterface: (() -> Void)?

    @ObservationIgnored private var pipController: AVPictureInPictureController?
    @ObservationIgnored private weak var attachedLayer: AVPlayerLayer?
    @ObservationIgnored private weak var observedPlayer: AVPlayer?
    @ObservationIgnored private var possibleObservation: NSKeyValueObservation?
    @ObservationIgnored private var timeControlObservation: NSKeyValueObservation?

    func attach(to layer: AVPlayerLayer, enabled: Bool) {
        guard isSupported else { return }

        if attachedLayer === layer, let existing = pipController {
            if existing.canStartPictureInPictureAutomaticallyFromInline != enabled {
                existing.canStartPictureInPictureAutomaticallyFromInline = enabled
            }
            observePlayer(layer.player)
            return
        }

        tearDownAttachment(updatePublishedState: false)
        attachedLayer = layer
        observePlayer(layer.player)

        guard let controller = AVPictureInPictureController(playerLayer: layer) else {
            scheduleStateSync()
            return
        }
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = enabled
        pipController = controller
        scheduleStateSync()
        possibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.new]) { [weak self] ctrl, _ in
            let possible = ctrl.isPictureInPicturePossible
            Task { @MainActor [weak self] in
                self?.setPossible(possible)
            }
        }
    }

    func setEnabled(_ enabled: Bool) {
        if let controller = pipController, controller.canStartPictureInPictureAutomaticallyFromInline != enabled {
            controller.canStartPictureInPictureAutomaticallyFromInline = enabled
        }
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
        tearDownAttachment(updatePublishedState: true)
    }

    private func tearDownAttachment(updatePublishedState: Bool) {
        if let controller = pipController, controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        }
        possibleObservation?.invalidate()
        possibleObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        observedPlayer = nil
        pipController?.delegate = nil
        pipController = nil
        attachedLayer = nil
        if updatePublishedState {
            setPossible(false)
            setActive(false)
        }
    }

    private func scheduleStateSync() {
        let targetPossible = pipController?.isPictureInPicturePossible ?? false
        let targetActive = pipController?.isPictureInPictureActive ?? false
        guard isPossible != targetPossible || isActive != targetActive else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.setPossible(self.pipController?.isPictureInPicturePossible ?? false)
            self.setActive(self.pipController?.isPictureInPictureActive ?? false)
        }
    }

    private func setPossible(_ value: Bool) {
        if isPossible != value {
            isPossible = value
        }
    }

    private func setActive(_ value: Bool) {
        if isActive != value {
            isActive = value
        }
    }

    private func observePlayer(_ player: AVPlayer?) {
        guard observedPlayer !== player else { return }
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        observedPlayer = player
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
            self.setActive(true)
        }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.setActive(true)
        }
    }

    nonisolated func pictureInPictureControllerWillStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.setActive(false)
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.setActive(false)
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor in
            self.setActive(false)
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        Task { @MainActor in
            self.onRestoreUserInterface?()
            completionHandler(true)
        }
    }
}
