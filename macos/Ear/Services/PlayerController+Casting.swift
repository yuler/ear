import AVFoundation
import Foundation
import OSLog

extension PlayerController {
    private static let castLogger = Logger(subsystem: "dev.yuler.ear", category: "macos.player.cast")

    public var isCastingActive: Bool {
        isExternalPlaybackActive || dlnaController.isCasting
    }

    public var castingDeviceName: String? {
        if dlnaController.isCasting {
            return dlnaController.activeDevice?.name
        }
        return isExternalPlaybackActive ? "AirPlay" : nil
    }

    func configureCasting() {
        player.allowsExternalPlayback = true
        installExternalPlaybackObserver()
        installDLNACallbacks()
    }

    public func enableAirPlayExternalPlayback() {
        if !player.allowsExternalPlayback {
            player.allowsExternalPlayback = true
        }
    }

    public func castToDLNA(_ device: DLNADevice) async throws {
        guard let url = mediaURL else { return }
        player.pause()
        if player.isExternalPlaybackActive {
            player.allowsExternalPlayback = false
        }
        let title = entry?.title ?? "Ear"
        let startSec = currentTimeSec
        try await dlnaController.cast(fileURL: url, title: title, startPositionSec: startSec, to: device)
        isPlaying = true
    }

    public func stopCasting() {
        if dlnaController.isCasting {
            let resumeSec = currentTimeSec
            let wasPlaying = isPlaying
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.dlnaController.stop()
                self.resumeLocalAfterDLNA(at: resumeSec, shouldPlay: wasPlaying)
            }
            return
        }
        if isExternalPlaybackActive || player.isExternalPlaybackActive {
            Self.castLogger.info("Stopping AirPlay external playback on user request")
            player.allowsExternalPlayback = false
            isExternalPlaybackActive = false
        }
    }

    func startLocalPlayback() {
        if isExternalPlaybackActive {
            player.play()
            let r = Float(rate.rawValue)
            if r != 1.0 {
                player.rate = r
            }
        } else {
            player.playImmediately(atRate: Float(rate.rawValue))
        }
    }

    private func resumeLocalAfterDLNA(at seconds: Double, shouldPlay: Bool) {
        let clamped = max(0, durationSec > 0 ? min(durationSec, seconds) : seconds)
        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTimeSec = clamped
        if shouldPlay {
            isPlaying = true
            startLocalPlayback()
        } else {
            isPlaying = false
            player.pause()
        }
    }

    private func installExternalPlaybackObserver() {
        externalPlaybackObservation = player.observe(\.isExternalPlaybackActive, options: [.initial, .new]) { [weak self] avPlayer, _ in
            let active = avPlayer.isExternalPlaybackActive
            let reason = avPlayer.reasonForWaitingToPlay?.rawValue ?? "none"
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isExternalPlaybackActive = active
                Self.castLogger.info("AirPlay externalPlaybackActive=\(active) waitingReason=\(reason, privacy: .public)")
                if active, self.dlnaController.isCasting {
                    self.dlnaController.stopImmediate()
                }
            }
        }
    }

    private func installDLNACallbacks() {
        dlnaController.onPositionUpdate = { [weak self] posSec, remoteDurSec, remotePlaying in
            guard let self, self.dlnaController.isCasting else { return }
            if remoteDurSec > 0, self.durationSec <= 0 {
                self.durationSec = remoteDurSec
            }
            if self.isPlaying != remotePlaying {
                self.isPlaying = remotePlaying
            }
            self.currentTimeSec = posSec
            let nextIdx = CaptionPlayback.findSentenceIndexAtTime(self.sentences, currentTimeSec: posSec)
            if nextIdx != self.activeIndex {
                self.activeIndex = nextIdx
            }
        }

        dlnaController.onRemoteStopped = { [weak self] in
            self?.isPlaying = false
        }
    }
}
