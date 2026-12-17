import AVFoundation
import Foundation
import OSLog

extension PlayerSession {
    private static let castLogger = Logger(subsystem: "dev.yuler.ear", category: "player.cast")

    var isCastingActive: Bool {
        isExternalPlaybackActive || dlnaController.isCasting
    }

    var castingDeviceName: String? {
        if dlnaController.isCasting {
            return dlnaController.activeDevice?.name
        }
        return externalPlaybackDeviceName
    }

    func configureAirPlayPlayback() {
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        installExternalPlaybackObservers()
        installDLNACallbacks()
    }

    func enableAirPlayExternalPlayback() {
        if !player.allowsExternalPlayback {
            player.allowsExternalPlayback = true
        }
    }

    func castToDLNA(_ device: DLNADevice) async throws {
        guard let url = mediaURL else { return }
        // Pause local AVPlayer and pull back AirPlay if active so only DLNA plays.
        player.pause()
        if player.isExternalPlaybackActive {
            player.allowsExternalPlayback = false
        }
        let title = activeItem?.title ?? "Ear"
        let startSec = currentTimeSec
        try await dlnaController.cast(fileURL: url, title: title, startPositionSec: startSec, to: device)
        isBoosted2x = false
        isPlaybackEnded = false
        isPlaying = true
        updateNowPlaying()
    }

    func stopCasting() {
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
            externalPlaybackDeviceName = nil
        }
    }

    func resumeLocalAfterDLNA(at seconds: Double, shouldPlay: Bool) {
        let clamped = max(0, durationSec > 0 ? min(durationSec, seconds) : seconds)
        let cm = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
        if shouldPlay {
            isPlaying = true
            startLocalPlayback()
        } else {
            isPlaying = false
            player.pause()
        }
        updateNowPlaying()
    }

    func startLocalPlayback() {
        if isExternalPlaybackActive {
            // Avoid `playImmediately` while AirPlay is active so AVPlayer can buffer cleanly.
            player.play()
            if effectivePlaybackRate != 1.0 {
                player.rate = effectivePlaybackRate
            }
        } else {
            player.playImmediately(atRate: effectivePlaybackRate)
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
            let nextIdx = CaptionPlayback.findSentenceIndexAtTime(self.sentences, currentTimeSec: posSec)
            if nextIdx != self.activeIndex {
                self.activeIndex = nextIdx
                self.refreshActiveTokens()
                if self.selectedWord != nil { self.selectedWord = nil }
            }
            self.refreshPlaybackTime(timeSec: posSec)
            self.updateNowPlaying()
        }

        dlnaController.onRemoteStopped = { [weak self] in
            guard let self else { return }
            self.isPlaying = false
            self.saveLastPosition()
            self.updateNowPlaying()
        }
    }

    private func installExternalPlaybackObservers() {
        externalPlaybackObservation = player.observe(\.isExternalPlaybackActive, options: [.initial, .new]) { [weak self] avPlayer, _ in
            let active = avPlayer.isExternalPlaybackActive
            let reason = avPlayer.reasonForWaitingToPlay?.rawValue ?? "none"
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isExternalPlaybackActive = active
                self.refreshExternalPlaybackRouteName()
                Self.castLogger.info("AirPlay externalPlaybackActive=\(active) waitingReason=\(reason, privacy: .public)")
                if active, self.dlnaController.isCasting {
                    self.dlnaController.stopImmediate()
                }
            }
        }
        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshExternalPlaybackRouteName()
            }
        }
    }

    func refreshExternalPlaybackRouteName() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        if let airplay = outputs.first(where: { $0.portType == .airPlay }) {
            externalPlaybackDeviceName = airplay.portName
        } else if isExternalPlaybackActive {
            externalPlaybackDeviceName = outputs.first?.portName
        } else {
            externalPlaybackDeviceName = nil
        }
    }
}
