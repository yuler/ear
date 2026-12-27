import AVFoundation
import Foundation

extension PlayerController {
    private static let studyProgressSaveIntervalSec: TimeInterval = 5.0
    private static let nowPlayingReportIntervalSec: TimeInterval = 5.0

    public var resolvedStudyStore: StudyStore {
        injectedStudyStore ?? activeStudyStore ?? StudyStore()
    }

    public func dismissSyncedFromDeviceBanner() {
        syncedFromDeviceBanner = nil
    }

    func currentLocalDeviceIdentity() -> (id: String, name: String, role: DeviceRole) {
        if let provided = localDeviceIdentity?(), !provided.id.isEmpty {
            return provided
        }
        return (
            id: "macos-local",
            name: Host.current().localizedName ?? "Mac",
            role: .hub
        )
    }

    /// Resolves the initial playback position from an explicit Handoff seek or persisted study state.
    func resolveInitialPlaybackPosition(for entry: LibraryEntry, startAtSec: Double?) -> Double {
        syncedFromDeviceBanner = nil

        if let startAtSec, startAtSec > 0 {
            return durationSec > 0 ? min(durationSec, startAtSec) : startAtSec
        }

        let loaded = resolvedStudyStore.load(videoId: entry.videoId)
        guard let progress = loaded.progress, progress.positionSec > 1 else {
            return 0
        }

        let safePos: Double
        if durationSec > 0 {
            safePos = min(progress.positionSec, max(0, durationSec - 1))
        } else {
            safePos = progress.positionSec
        }
        guard safePos > 1 else { return 0 }

        let localId = currentLocalDeviceIdentity().id
        if !progress.deviceId.isEmpty,
           progress.deviceId != localId,
           progress.deviceId != "macos-local" {
            let sourceName = progress.deviceName.isEmpty ? progress.deviceId : progress.deviceName
            syncedFromDeviceBanner = L(
                "player.resumed_from_device",
                sourceName,
                NowPlayingPresence.formatTimestamp(safePos)
            )
        }
        return safePos
    }

    func maybePersistProgressAndPresenceThrottled() {
        let now = Date()
        if lastProgressSavedAt == nil || now.timeIntervalSince(lastProgressSavedAt!) >= Self.studyProgressSaveIntervalSec {
            persistStudyProgressNow(at: now)
        }
        if lastPresenceSentAt == nil || now.timeIntervalSince(lastPresenceSentAt!) >= Self.nowPlayingReportIntervalSec {
            reportNowPlayingNow(playing: true, at: now)
        }
    }

    public func persistStudyProgressNow(at now: Date = Date()) {
        guard let entry, !entry.videoId.isEmpty, currentTimeSec > 0 else { return }
        lastProgressSavedAt = now
        let identity = currentLocalDeviceIdentity()
        let record = StudyProgressRecord(
            positionSec: currentTimeSec,
            durationSec: durationSec,
            sentenceIndex: activeIndex,
            totalSentences: sentences.count,
            updatedAt: SyncedStudyState.nowEpochSec(),
            deviceId: identity.id,
            deviceName: identity.name
        )
        _ = resolvedStudyStore.updateProgress(videoId: entry.videoId, progress: record)
    }

    func reportNowPlayingNow(playing: Bool, at now: Date = Date()) {
        if !playing {
            lastPresenceSentAt = nil
            onReportNowPlaying?(nil)
            publishRemoteStateNow()
            return
        }
        guard let entry, !entry.videoId.isEmpty else { return }
        lastPresenceSentAt = now
        let identity = currentLocalDeviceIdentity()
        let presence = NowPlayingPresence(
            deviceId: identity.id,
            deviceName: identity.name,
            role: identity.role,
            videoId: entry.videoId,
            title: entry.title,
            positionSec: currentTimeSec,
            durationSec: durationSec,
            isPlaying: true,
            updatedAt: SyncedStudyState.nowEpochSec()
        )
        onReportNowPlaying?(presence)
        publishRemoteStateNow()
    }
}
