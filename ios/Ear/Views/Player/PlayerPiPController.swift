import AVFoundation
import AVKit
import Observation

/// Video surfaces that can host the shared PiP attachment, ordered by priority.
/// While custom fullscreen is presented it owns PiP; once its layer is dismantled,
/// the inline detail stage (then the Home miniplayer) takes PiP back.
enum PlayerPiPSurface: Int, Comparable, Sendable {
    case miniplayer = 0
    case inlineStage = 1
    case fullscreen = 2

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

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
    @ObservationIgnored private var surfaces: [SurfaceRegistration] = []
    @ObservationIgnored private var registrationOrder: UInt64 = 0

    private struct SurfaceRegistration {
        weak var layer: AVPlayerLayer?
        var enabled: Bool
        var surface: PlayerPiPSurface
        var order: UInt64
    }

    @ObservationIgnored private weak var observedPlayer: AVPlayer?
    @ObservationIgnored private var possibleObservation: NSKeyValueObservation?
    @ObservationIgnored private var timeControlObservation: NSKeyValueObservation?

    /// The layer the shared PiP controller is currently bound to (weak; nil once that layer is gone).
    var boundLayer: AVPlayerLayer? { attachedLayer }

    /// Registers `layer` as a PiP host for `surface` and binds PiP to the highest-priority live host.
    func attach(to layer: AVPlayerLayer, enabled: Bool, surface: PlayerPiPSurface = .inlineStage) {
        registerSurface(layer: layer, enabled: enabled, surface: surface)
        guard isSupported else { return }
        reconcileAttachment()
    }

    /// Removes `layer` from the PiP hosts (call when its view is dismantled) and hands PiP
    /// back to the next highest-priority live host, e.g. fullscreen -> inline stage.
    func detach(from layer: AVPlayerLayer) {
        surfaces.removeAll { $0.layer == nil || $0.layer === layer }
        guard isSupported else { return }
        reconcileAttachment()
    }

    private func registerSurface(layer: AVPlayerLayer, enabled: Bool, surface: PlayerPiPSurface) {
        surfaces.removeAll { $0.layer == nil }
        if let index = surfaces.firstIndex(where: { $0.layer === layer }) {
            surfaces[index].enabled = enabled
            surfaces[index].surface = surface
            return
        }
        registrationOrder &+= 1
        surfaces.append(
            SurfaceRegistration(layer: layer, enabled: enabled, surface: surface, order: registrationOrder)
        )
    }

    /// Highest-priority live registered host (ties: most recently registered).
    private var preferredSurface: SurfaceRegistration? {
        surfaces.filter { $0.layer != nil }.max { lhs, rhs in
            if lhs.surface != rhs.surface {
                return lhs.surface < rhs.surface
            }
            return lhs.order < rhs.order
        }
    }

    /// The host PiP should be bound to right now, independent of device PiP support.
    var preferredLayer: AVPlayerLayer? { preferredSurface?.layer }

    private func reconcileAttachment() {
        surfaces.removeAll { $0.layer == nil }
        guard let best = preferredSurface, let layer = best.layer else {
            if pipController != nil || attachedLayer != nil {
                tearDownAttachment(updatePublishedState: true)
            }
            return
        }
        bind(to: layer, enabled: best.enabled)
    }

    private func bind(to layer: AVPlayerLayer, enabled: Bool) {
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
        surfaces.removeAll()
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
