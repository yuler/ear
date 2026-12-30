import Foundation
import UIKit

extension MirrorEngine {
    func loadStudySyncStateOnHydrate() async {
        let meta = await files.loadStudySyncMetadata()
        lastStudySyncAt = meta.lastStudySyncAt
        dirtyStudyVideoIds = meta.dirtyVideoIds
        let allSynced = await files.loadAllSyncedStudyStates()
        var map: [String: SyncedStudyState] = [:]
        for item in allSynced {
            map[item.videoId] = item
        }
        cachedSyncedStudyStates = map
    }

    func backfillStudyProgressIfNeeded() async {
        for (videoId, rec) in localItems where rec.state == .ready && studyProgress[videoId] == nil {
            let state = await files.loadStudyState(videoId: videoId)
            let durationSec: Double? = {
                if let ms = rec.durationMs, ms > 0 { return Double(ms) / 1000.0 }
                return nil
            }()
            let summary = StudyProgressSummary(
                lastOpenedAt: state.lastOpenedAt,
                lastPositionSec: state.lastPositionSec,
                durationSec: durationSec,
                lastSentenceIndex: state.lastSentenceIndex,
                totalSentences: state.totalSentences
            )
            if summary.hasStarted {
                studyProgress[videoId] = summary
            }
        }
    }

    public var effectiveSelfDeviceId: String {
        group?.selfDeviceId ?? macs.first?.deviceId ?? "ios-local"
    }

    public var effectiveSelfDeviceName: String {
        if let name = group?.selfDeviceName, !name.isEmpty { return name }
        return UIDevice.current.name
    }

    public func recordStudyProgress(
        videoId: String,
        positionSec: Double,
        durationSec: Double? = nil,
        sentenceIndex: Int? = nil,
        totalSentences: Int? = nil
    ) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let effectiveDuration: Double? = {
            if let durationSec, durationSec > 0 { return durationSec }
            if let ms = localItems[videoId]?.durationMs, ms > 0 { return Double(ms) / 1000.0 }
            return studyProgress[videoId]?.durationSec
        }()
        let summary = StudyProgressSummary(
            lastOpenedAt: nowMs,
            lastPositionSec: positionSec,
            durationSec: effectiveDuration,
            lastSentenceIndex: sentenceIndex ?? studyProgress[videoId]?.lastSentenceIndex,
            totalSentences: totalSentences ?? studyProgress[videoId]?.totalSentences
        )
        studyProgress[videoId] = summary
        persist()

        let deviceId = effectiveSelfDeviceId
        let deviceName = effectiveSelfDeviceName
        let nowSec = Int64(Date().timeIntervalSince1970)
        dirtyStudyVideoIds.insert(videoId)
        let metaSnapshot = StudySyncMetadata(lastStudySyncAt: lastStudySyncAt, dirtyVideoIds: dirtyStudyVideoIds)

        Task { [weak self] in
            guard let self else { return }
            var local = await self.files.loadStudyState(videoId: videoId)
            local.lastOpenedAt = nowMs
            local.lastPositionSec = positionSec
            if let sentenceIndex { local.lastSentenceIndex = sentenceIndex }
            if let totalSentences { local.totalSentences = totalSentences }
            await self.files.saveStudyState(videoId: videoId, state: local)

            let prevCRDT = await self.files.loadSyncedStudyState(videoId: videoId)
            let updatedCRDT = StudyStateMerge.recordLocalChanges(
                videoId: videoId,
                local: local,
                previousCRDT: prevCRDT,
                durationSec: effectiveDuration,
                deviceId: deviceId,
                deviceName: deviceName,
                nowSec: nowSec
            )
            await self.files.saveSyncedStudyState(updatedCRDT)
            self.cachedSyncedStudyStates[videoId] = updatedCRDT
            await self.files.saveStudySyncMetadata(metaSnapshot)
            self.scheduleBackgroundStudySync()
        }
    }

    public func recordStudyStateChange(
        _ state: VideoStudyState,
        for videoId: String,
        durationSec: Double? = nil
    ) {
        let deviceId = effectiveSelfDeviceId
        let deviceName = effectiveSelfDeviceName
        let nowSec = Int64(Date().timeIntervalSince1970)
        dirtyStudyVideoIds.insert(videoId)
        let metaSnapshot = StudySyncMetadata(lastStudySyncAt: lastStudySyncAt, dirtyVideoIds: dirtyStudyVideoIds)

        Task { [weak self] in
            guard let self else { return }
            await self.files.saveStudyState(videoId: videoId, state: state)
            let prevCRDT = await self.files.loadSyncedStudyState(videoId: videoId)
            let updatedCRDT = StudyStateMerge.recordLocalChanges(
                videoId: videoId,
                local: state,
                previousCRDT: prevCRDT,
                durationSec: durationSec,
                deviceId: deviceId,
                deviceName: deviceName,
                nowSec: nowSec
            )
            await self.files.saveSyncedStudyState(updatedCRDT)
            self.cachedSyncedStudyStates[videoId] = updatedCRDT
            await self.files.saveStudySyncMetadata(metaSnapshot)
            self.scheduleBackgroundStudySync()
        }
    }

    func scheduleBackgroundStudySync() {
        guard isInGroup, !pausedInBackground, (!onlineMacIds.isEmpty || !onlinePeerIds.isEmpty) else { return }
        studySyncTask?.cancel()
        studySyncTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(750))
            guard let self, !Task.isCancelled else { return }
            await self.syncStudyStatesWithGroup()
        }
    }

    public func syncStudyStatesWithGroup() async {
        guard !studySyncInFlight,
              let auth = activeGroupAuth() else {
            return
        }
        let onlineHubs = macs.filter { onlineMacIds.contains($0.id) }
        let syncTargets = onlineHubs + onlineMobilePeerMacs()
        guard !syncTargets.isEmpty else { return }

        studySyncInFlight = true
        defer { studySyncInFlight = false }

        let dirtySnapshot = dirtyStudyVideoIds
        var outgoingById: [String: SyncedStudyState] = [:]

        if lastStudySyncAt == 0 {
            for state in await files.loadAllSyncedStudyStates() {
                outgoingById[state.videoId] = state
            }
        }
        for videoId in dirtySnapshot {
            if let existing = await files.loadSyncedStudyState(videoId: videoId) {
                outgoingById[videoId] = existing
            } else {
                let local = await files.loadStudyState(videoId: videoId)
                let dur = resolvedDurationSec(for: videoId)
                let built = StudyStateMerge.recordLocalChanges(
                    videoId: videoId,
                    local: local,
                    previousCRDT: nil,
                    durationSec: dur,
                    deviceId: auth.deviceId,
                    deviceName: effectiveSelfDeviceName
                )
                outgoingById[videoId] = built
                await files.saveSyncedStudyState(built)
            }
        }

        let request = StudySyncRequest(
            since: lastStudySyncAt > 0 ? lastStudySyncAt : nil,
            states: Array(outgoingById.values)
        )

        var anySuccess = false
        var maxServerTime = lastStudySyncAt
        var changedProgress = false

        for target in syncTargets {
            do {
                let response = try await api.syncStudyStates(to: target, auth: auth, request: request)
                anySuccess = true
                maxServerTime = max(maxServerTime, response.serverTime)
                for incoming in response.states {
                    let changed = await applyIncomingSyncedStudyState(incoming, selfDeviceId: auth.deviceId)
                    if changed { changedProgress = true }
                }
            } catch MirrorAPIError.revoked {
                handleSelfRevoked()
                return
            } catch {
                // Keep syncing remaining online peers/hubs if one fails transiently.
            }
        }

        if anySuccess {
            dirtyStudyVideoIds.subtract(dirtySnapshot)
            if maxServerTime > lastStudySyncAt {
                lastStudySyncAt = maxServerTime
            }
            await files.saveStudySyncMetadata(
                StudySyncMetadata(lastStudySyncAt: lastStudySyncAt, dirtyVideoIds: dirtyStudyVideoIds)
            )
            if changedProgress {
                persist()
            }
        }
    }

    @discardableResult
    func applyIncomingSyncedStudyState(_ incoming: SyncedStudyState, selfDeviceId: String) async -> Bool {
        guard MirrorValidation.isSafeVideoId(incoming.videoId) else { return false }
        let localCRDT = await files.loadSyncedStudyState(videoId: incoming.videoId)
            ?? SyncedStudyState(videoId: incoming.videoId)
        let merged = StudyStateMerge.merge(localCRDT, incoming)
        cachedSyncedStudyStates[incoming.videoId] = merged
        await files.saveSyncedStudyState(merged)

        let localStudy = await files.loadStudyState(videoId: incoming.videoId)
        let applied = StudyStateMerge.applyMerged(
            merged,
            onto: localStudy,
            selfDeviceId: selfDeviceId,
            fallbackDurationSec: resolvedDurationSec(for: incoming.videoId)
        )
        if applied.state != localStudy {
            await files.saveStudyState(videoId: incoming.videoId, state: applied.state)
        }
        if let summary = applied.summary, studyProgress[incoming.videoId] != summary {
            studyProgress[incoming.videoId] = summary
            return true
        }
        return false
    }

    public func syncedStudyNotice(for videoId: String) async -> (deviceName: String, positionSec: Double)? {
        guard let crdt = await files.loadSyncedStudyState(videoId: videoId),
              let prog = crdt.progress,
              prog.positionSec >= 1.0,
              !prog.deviceId.isEmpty,
              prog.deviceId != effectiveSelfDeviceId,
              !prog.deviceName.isEmpty else {
            return nil
        }
        return (prog.deviceName, prog.positionSec)
    }

    // MARK: - NowPlayingPresence

    public func reportNowPlaying(_ presence: NowPlayingPresence?) {
        if let presence {
            localNowPlaying = presence
            pendingClearNowPlaying = false
        } else {
            if localNowPlaying != nil {
                pendingClearNowPlaying = true
            }
            localNowPlaying = nil
        }
        schedulePresencePush()
    }

    public func updateRemoteActiveSessions(
        _ sessions: [NowPlayingPresence],
        fromHub hubId: String,
        nowSec: Int64 = Int64(Date().timeIntervalSince1970)
    ) {
        remoteActiveSessionsByHub[hubId] = sessions
        refreshRemoteActiveSessions(nowSec: nowSec)
    }

    public func refreshRemoteActiveSessions(nowSec: Int64 = Int64(Date().timeIntervalSince1970)) {
        let allSessions = remoteActiveSessionsByHub.values.flatMap { $0 }
        let filtered = NowPlayingPresence.filterRemoteActive(
            allSessions,
            selfDeviceId: group?.selfDeviceId,
            nowSec: nowSec
        )
        if remoteActiveSessions != filtered {
            remoteActiveSessions = filtered
        }
    }

    private func schedulePresencePush() {
        guard isInGroup, !pausedInBackground else { return }
        presencePushTask?.cancel()
        presencePushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, !Task.isCancelled else { return }
            guard let auth = self.activeGroupAuth(),
                  let target = self.macs.first(where: { self.onlineMacIds.contains($0.id) })
                    ?? self.onlineMobilePeerMacs().first else {
                return
            }
            await self.syncGroupStatus(for: target, auth: auth)
        }
    }

    func resolvedDurationSec(for videoId: String) -> Double? {
        if let ms = localItems[videoId]?.durationMs, ms > 0 {
            return Double(ms) / 1000.0
        }
        for items in catalogs.values {
            if let ms = items.first(where: { $0.videoId == videoId })?.durationMs, ms > 0 {
                return Double(ms) / 1000.0
            }
        }
        return studyProgress[videoId]?.durationSec
    }
}
