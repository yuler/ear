import AVFoundation
import Foundation

extension PlayerSession {
    func installTimeControlObserver() {
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] avPlayer, _ in
            let status = avPlayer.timeControlStatus
            Task { @MainActor [weak self] in
                guard let self, self.mediaURL != nil, !self.dlnaController.isCasting else { return }
                switch status {
                case .playing:
                    if self.isPlaybackEnded {
                        self.isPlaybackEnded = false
                    }
                    if !self.isPlaying {
                        self.isPlaying = true
                        self.updateNowPlaying()
                        self.startPresenceHeartbeat()
                    }
                case .paused:
                    if self.isPlaying {
                        self.isPlaying = false
                        self.isBoosted2x = false
                        self.saveLastPosition()
                        self.stopPresenceHeartbeat(clearRemote: true)
                        self.updateNowPlaying()
                    }
                case .waitingToPlayAtSpecifiedRate:
                    break
                @unknown default:
                    break
                }
            }
        }
    }

    func configureAudioAndObservers(for avItem: AVPlayerItem) {
        audioController.onPlay = { [weak self] in
            guard let self, !self.isPlaying else { return }
            self.togglePlay()
        }
        audioController.onPause = { [weak self] in
            guard let self, self.isPlaying else { return }
            self.togglePlay()
        }
        audioController.onTogglePlayPause = { [weak self] in
            self?.togglePlay()
        }
        audioController.onPreviousSentence = { [weak self] in
            self?.prevSentence()
        }
        audioController.onNextSentence = { [weak self] in
            self?.nextSentence()
        }
        audioController.activate()

        let interval = CMTime(seconds: 0.08, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, !self.isSeekInFlight, !self.dlnaController.isCasting else { return }
                let sec = time.seconds.isFinite ? max(0, time.seconds) : 0
                let eval = CaptionPlayback.evaluatePlaybackProgress(
                    currentTimeSec: sec,
                    sentences: self.sentences,
                    paused: !self.isPlaying,
                    sentencePause: self.sentencePause,
                    clipEndMs: self.clipEndMs,
                    activeIndex: self.activeIndex
                )
                switch eval {
                case .pause(let clearClip):
                    self.pausePlayback()
                    if clearClip { self.clipEndMs = nil }
                case .advance(let nextIdx, let newEnd, let shouldUpdate):
                    self.activeIndex = nextIdx
                    self.refreshActiveTokens()
                    // Assign only on change: @Observable notifies on every write, even nil → nil.
                    if self.selectedWord != nil { self.selectedWord = nil }
                    if shouldUpdate { self.clipEndMs = newEnd }
                    self.updateNowPlaying()
                case .none(let newEnd, let shouldUpdate):
                    if shouldUpdate { self.clipEndMs = newEnd }
                }
                self.refreshPlaybackTime(timeSec: sec)
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: avItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !self.sentences.isEmpty {
                    self.activeIndex = self.sentences.count - 1
                    self.refreshActiveTokens()
                }
                if self.durationSec > 0 {
                    self.refreshPlaybackTime(timeSec: self.durationSec)
                }
                self.pausePlayback(reachedEnd: true)
                self.clipEndMs = nil
            }
        }
    }

    func teardownActiveItem(deactivateAudio: Bool) {
        pendingSeekGeneration += 1
        isSeekInFlight = false
        if dlnaController.isCasting {
            dlnaController.stopImmediate()
        }
        pipController.detach()
        player.pause()
        player.replaceCurrentItem(with: nil)
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if deactivateAudio {
            audioController.deactivate()
        }
    }
}
