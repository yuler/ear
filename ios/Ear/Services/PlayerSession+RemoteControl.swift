import Foundation

extension PlayerSession {
    func applyRemoteCommand(_ command: RemoteControlCommand) {
        switch command.action {
        case .play:
            if !isPlaying {
                togglePlay()
            }
        case .pause:
            if isPlaying {
                pausePlayback()
            }
        case .togglePlay:
            togglePlay()
        case .seek:
            if let positionSec = command.positionSec, positionSec.isFinite {
                seek(to: max(0, positionSec))
            }
        case .nextSentence:
            nextSentence()
        case .prevSentence:
            prevSentence()
        case .setRate:
            if let rawRate = command.rate, rawRate.isFinite {
                applyRemoteRate(rawRate)
            }
        case .toggleABLoop:
            toggleSentencePause()
            publishRemotePlaybackState()
        case .openVideo:
            // Handled at LibraryView level so uncached videos stream-then-mirror cleanly.
            break
        }
    }

    func applyRemoteRate(_ rawRate: Double) {
        let clamped = min(2.0, max(0.5, rawRate))
        remoteRateOverride = clamped
        rate = PlaybackRate.allCases.min {
            abs($0.rawValue - clamped) < abs($1.rawValue - clamped)
        } ?? .x1_0
        if isPlaying {
            player.rate = effectivePlaybackRate
        }
        updateNowPlaying()
    }

    func publishRemotePlaybackState() {
        guard let engine, engine.isInGroup else { return }
        engine.publishLocalRemoteState(
            videoId: videoId,
            title: videoId != nil ? activeTitle : nil,
            isPlaying: isPlaying,
            positionSec: max(0, currentTimeSec),
            durationSec: durationSec > 0 ? durationSec : nil,
            rate: Double(effectivePlaybackRate),
            sentenceIndex: sentences.isEmpty ? nil : activeIndex,
            totalSentences: sentences.isEmpty ? nil : sentences.count,
            abLoopActive: sentencePause
        )
    }
}
