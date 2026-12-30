import Foundation

extension PlayerController {
    /// Executes an incoming remote playback command on the currently loaded player.
    public func applyRemoteCommand(_ command: RemoteControlCommand) {
        switch command.action {
        case .play:
            play()
        case .pause:
            pause()
        case .togglePlay:
            togglePlay()
        case .seek:
            if let pos = command.positionSec, pos.isFinite {
                seek(to: max(0, pos))
            }
        case .nextSentence:
            nextSentence()
        case .prevSentence:
            prevSentence()
        case .setRate:
            if let rawRate = command.rate, rawRate.isFinite {
                setRate(Self.nearestPlaybackRate(for: rawRate))
            }
        case .toggleABLoop:
            toggleLoopSentence()
        case .openVideo:
            break
        }
    }

    /// Builds a wire-compatible `RemotePlaybackState` snapshot of the current player.
    public func makeRemotePlaybackState(
        deviceId: String,
        deviceName: String,
        role: DeviceRole = .hub
    ) -> RemotePlaybackState {
        RemotePlaybackState(
            deviceId: deviceId,
            deviceName: deviceName,
            role: role,
            videoId: entry?.videoId,
            title: entry?.title,
            isPlaying: isPlaying,
            positionSec: currentTimeSec,
            durationSec: durationSec > 0 ? durationSec : nil,
            rate: rate.rawValue,
            sentenceIndex: sentences.isEmpty ? nil : activeIndex,
            totalSentences: sentences.isEmpty ? nil : sentences.count,
            abLoopActive: loopSentence,
            updatedAt: SyncedStudyState.nowEpochSec()
        )
    }

    func publishRemoteStateNow(clearing: Bool = false) {
        if clearing || entry == nil {
            onPublishRemoteState?(nil)
            return
        }
        let identity = currentLocalDeviceIdentity()
        onPublishRemoteState?(
            makeRemotePlaybackState(
                deviceId: identity.id,
                deviceName: identity.name,
                role: identity.role
            )
        )
    }

    /// Clamps a remote playback rate into `0.5...2.0` and snaps to the nearest `PlaybackRate`.
    static func nearestPlaybackRate(for rawRate: Double) -> PlaybackRate {
        let clamped = max(0.5, min(2.0, rawRate))
        return PlaybackRate.allCases.min { lhs, rhs in
            abs(lhs.rawValue - clamped) < abs(rhs.rawValue - clamped)
        } ?? .x1_0
    }
}
