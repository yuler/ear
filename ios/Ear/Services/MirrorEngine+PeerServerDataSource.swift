import Foundation

extension MirrorEngine: GroupPeerServerDataSource {
    public var currentGroupIdentity: GroupIdentity? {
        group
    }

    public var currentGroupSecret: String? {
        guard let group else { return nil }
        return tokens.loadGroupSecret(forGroupId: group.groupId)
    }

    public var currentNowPlaying: NowPlayingPresence? {
        localNowPlaying
    }

    public var currentActiveSessions: [NowPlayingPresence] {
        let nowSec = Int64(Date().timeIntervalSince1970)
        var sessions = remoteActiveSessions
        if let local = localNowPlaying, nowSec - local.updatedAt <= 90 {
            sessions.append(local)
        }
        var latestByDevice: [String: NowPlayingPresence] = [:]
        for session in sessions where !session.deviceId.isEmpty && !session.videoId.isEmpty {
            if let existing = latestByDevice[session.deviceId] {
                if session.updatedAt >= existing.updatedAt {
                    latestByDevice[session.deviceId] = session
                }
            } else {
                latestByDevice[session.deviceId] = session
            }
        }
        return latestByDevice.values.sorted { lhs, rhs in
            if lhs.isPlaying != rhs.isPlaying { return lhs.isPlaying }
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            return lhs.deviceId < rhs.deviceId
        }
    }

    public func readyCatalogItems() -> [RemoteCatalogItem] {
        localItems.values
            .filter { $0.state == .ready && $0.localFileName != nil }
            .sorted { $0.updatedAt > $1.updatedAt }
            .map { rec in
                RemoteCatalogItem(
                    videoId: rec.videoId,
                    title: rec.title,
                    thumbnailUrl: rec.thumbnailUrl,
                    url: rec.url,
                    site: rec.site,
                    durationMs: rec.durationMs,
                    videoWidth: rec.videoWidth,
                    videoHeight: rec.videoHeight,
                    sizeBytes: rec.sizeBytes,
                    contentSha256: rec.contentSha256,
                    quality: rec.quality,
                    subtitleLabel: rec.subtitleLabel,
                    subtitleIsAuto: rec.subtitleIsAuto,
                    secondarySubtitleLabel: rec.secondarySubtitleLabel,
                    secondarySubtitleIsAuto: rec.secondarySubtitleIsAuto,
                    mediaExt: rec.mediaExt,
                    mimeType: rec.mimeType,
                    hasCaptions: rec.captionsFileName != nil || rec.hasCaptions,
                    hasSecondaryCaptions: rec.secondaryCaptionsFileName != nil || rec.hasSecondaryCaptions == true,
                    captionsSha256: rec.captionsSha256,
                    secondaryCaptionsSha256: rec.secondaryCaptionsSha256,
                    hasPoster: rec.thumbnailFileName != nil,
                    createdAt: rec.createdAt,
                    updatedAt: rec.updatedAt
                )
            }
    }

    public func mediaFileInfo(videoId: String) -> (fileURL: URL, contentSha256: String?, mimeType: String)? {
        guard MirrorValidation.isSafeVideoId(videoId),
              let rec = localItems[videoId],
              rec.state == .ready,
              let fileName = rec.localFileName,
              Self.isSafeSingleFileName(fileName) else {
            return nil
        }
        let fm = FileManager.default
        let publicURL = files.documentsDirectoryURL.appendingPathComponent(fileName)
        if fm.fileExists(atPath: publicURL.path) {
            return (publicURL, rec.contentSha256, rec.mimeType)
        }
        if let disk = files as? DiskMirrorFileStore {
            let legacyURL = disk.rootURL
                .appendingPathComponent("library", isDirectory: true)
                .appendingPathComponent(videoId, isDirectory: true)
                .appendingPathComponent(fileName)
            if fm.fileExists(atPath: legacyURL.path) {
                return (legacyURL, rec.contentSha256, rec.mimeType)
            }
        }
        return nil
    }

    public func captionsFileURL(videoId: String, secondary: Bool) -> URL? {
        guard MirrorValidation.isSafeVideoId(videoId),
              let rec = localItems[videoId],
              rec.state == .ready else {
            return nil
        }
        let fm = FileManager.default
        let relPath = secondary ? rec.secondaryCaptionsFileName : rec.captionsFileName
        if let relPath, let publicURL = resolvePublicRelativeURL(relPath, allowedSubdir: "subtitles"),
           fm.fileExists(atPath: publicURL.path) {
            return publicURL
        }
        if let disk = files as? DiskMirrorFileStore {
            let legacyName = secondary ? "captions.secondary.json" : "captions.json"
            let legacyURL = disk.rootURL
                .appendingPathComponent("library", isDirectory: true)
                .appendingPathComponent(videoId, isDirectory: true)
                .appendingPathComponent(legacyName)
            if fm.fileExists(atPath: legacyURL.path) {
                return legacyURL
            }
        }
        return nil
    }

    public func posterFileURL(videoId: String) -> URL? {
        guard MirrorValidation.isSafeVideoId(videoId),
              let rec = localItems[videoId],
              let relPath = rec.thumbnailFileName else {
            return nil
        }
        let fm = FileManager.default
        if let publicURL = resolvePublicRelativeURL(relPath, allowedSubdir: "posters"),
           fm.fileExists(atPath: publicURL.path) {
            return publicURL
        }
        if let disk = files as? DiskMirrorFileStore, Self.isSafeSingleFileName(relPath) {
            let legacyURL = disk.rootURL
                .appendingPathComponent("library", isDirectory: true)
                .appendingPathComponent(videoId, isDirectory: true)
                .appendingPathComponent(relPath)
            if fm.fileExists(atPath: legacyURL.path) {
                return legacyURL
            }
        }
        return nil
    }

    public func handleIncomingGroupJoin(
        deviceId: String,
        deviceName: String,
        role: DeviceRole,
        endpoints: [DeviceEndpoint]
    ) -> GroupJoinResponse? {
        guard var currentGroup = group,
              let secret = tokens.loadGroupSecret(forGroupId: currentGroup.groupId) else {
            return nil
        }
        let resolvedDeviceId = deviceId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? UUID().uuidString
            : deviceId
        if currentGroup.revocations.contains(where: { $0.deviceId == resolvedDeviceId }) {
            return nil
        }

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let cleanName = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let existingJoiner = currentGroup.members.first(where: { $0.id == resolvedDeviceId })
        let joiningMember = GroupMember(
            id: resolvedDeviceId,
            name: cleanName.isEmpty ? "Device" : cleanName,
            role: role,
            endpoints: GroupStateMerge.mergeEndpoints(endpoints, existingJoiner?.endpoints ?? []),
            joinedAt: existingJoiner?.joinedAt ?? nowMs,
            lastSeenAt: nowMs,
            syncedCount: existingJoiner?.syncedCount ?? 0,
            totalCount: existingJoiner?.totalCount ?? 0,
            background: false,
            online: true,
            inventory: existingJoiner?.inventory,
            inventoryUpdatedAt: existingJoiner?.inventoryUpdatedAt
        )

        let selfMember = buildSelfGroupMember(in: currentGroup, nowMs: nowMs)
        currentGroup.members = GroupStateMerge.mergeMembers(
            currentGroup.members,
            [selfMember, joiningMember],
            revocations: currentGroup.revocations
        )
        self.group = currentGroup

        if role == .mobile && resolvedDeviceId != currentGroup.selfDeviceId {
            onlinePeerIds.insert(resolvedDeviceId)
            if let ep = endpoints.first {
                activeEndpointByMacId[resolvedDeviceId] = ep
                endpointRouter.recordSuccess(ep, forDeviceId: resolvedDeviceId)
            }
        } else if role == .hub {
            syncHubMacsFromGroup(currentGroup, fallbackEndpoint: endpoints.first)
        }
        persist()

        return GroupJoinResponse(
            groupId: currentGroup.groupId,
            groupName: currentGroup.groupName,
            groupSecret: secret,
            keyVersion: currentGroup.keyVersion,
            deviceId: resolvedDeviceId,
            hostDevice: selfMember,
            members: currentGroup.members,
            revocations: currentGroup.revocations
        )
    }

    public func handleIncomingGroupSync(
        callerDeviceId: String,
        request: GroupSyncRequest
    ) -> GroupSyncResponse? {
        guard var currentGroup = group else { return nil }
        let mergedRevocations = GroupStateMerge.mergeRevocations(
            currentGroup.revocations,
            request.revocations ?? []
        )
        if mergedRevocations.contains(where: { $0.deviceId == currentGroup.selfDeviceId }) {
            handleSelfRevoked()
            return nil
        }
        if mergedRevocations.contains(where: { $0.deviceId == callerDeviceId }) {
            return nil
        }

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let existingCaller = currentGroup.members.first(where: { $0.id == callerDeviceId })
        let callerMember = GroupMember(
            id: callerDeviceId,
            name: request.deviceName.isEmpty ? (existingCaller?.name ?? callerDeviceId) : request.deviceName,
            role: request.role,
            endpoints: GroupStateMerge.mergeEndpoints(request.endpoints, existingCaller?.endpoints ?? []),
            joinedAt: existingCaller?.joinedAt ?? nowMs,
            lastSeenAt: nowMs,
            syncedCount: request.syncedCount,
            totalCount: request.totalCount,
            background: request.background,
            online: true,
            inventory: request.inventory ?? existingCaller?.inventory,
            inventoryUpdatedAt: request.inventory != nil ? nowMs : existingCaller?.inventoryUpdatedAt
        )

        let selfMember = buildSelfGroupMember(in: currentGroup, nowMs: nowMs)
        let incomingMembers = [selfMember, callerMember] + (request.members ?? [])
        currentGroup.revocations = mergedRevocations
        currentGroup.members = GroupStateMerge.mergeMembers(
            currentGroup.members,
            incomingMembers,
            revocations: mergedRevocations
        )
        self.group = currentGroup

        if request.role == .mobile && callerDeviceId != currentGroup.selfDeviceId {
            onlinePeerIds.insert(callerDeviceId)
            if let ep = request.endpoints.first {
                activeEndpointByMacId[callerDeviceId] = ep
                endpointRouter.recordSuccess(ep, forDeviceId: callerDeviceId)
            }
            flushPendingPeerPulls(forPeerId: callerDeviceId)
        }
        syncHubMacsFromGroup(currentGroup, fallbackEndpoint: nil)

        if let np = request.nowPlaying {
            updateRemoteActiveSessions([np], fromHub: callerDeviceId)
        } else if request.clearNowPlaying == true {
            updateRemoteActiveSessions([], fromHub: callerDeviceId)
        }
        persist()

        return GroupSyncResponse(
            ok: true,
            groupId: currentGroup.groupId,
            groupName: currentGroup.groupName,
            keyVersion: currentGroup.keyVersion,
            hostDevice: selfMember,
            members: currentGroup.members,
            revocations: currentGroup.revocations,
            libraryCount: readyCatalogItems().count,
            activeSessions: currentActiveSessions
        )
    }

    public func handleIncomingStudySync(request: StudySyncRequest) -> StudySyncResponse {
        let nowSec = Int64(Date().timeIntervalSince1970)
        let selfDeviceId = effectiveSelfDeviceId
        var progressChanged = false

        for incoming in request.states where MirrorValidation.isSafeVideoId(incoming.videoId) {
            let localCRDT = cachedSyncedStudyStates[incoming.videoId] ?? SyncedStudyState(videoId: incoming.videoId)
            let merged = StudyStateMerge.merge(localCRDT, incoming)
            cachedSyncedStudyStates[incoming.videoId] = merged

            let fallbackDur = resolvedDurationSec(for: incoming.videoId)
            let existingLocal = readLocalStudyStateSyncIfAvailable(videoId: incoming.videoId) ?? VideoStudyState()
            let applied = StudyStateMerge.applyMerged(
                merged,
                onto: existingLocal,
                selfDeviceId: selfDeviceId,
                fallbackDurationSec: fallbackDur
            )
            if let summary = applied.summary, studyProgress[incoming.videoId] != summary {
                studyProgress[incoming.videoId] = summary
                progressChanged = true
            }
            writeSyncedStudyFilesSyncIfAvailable(videoId: incoming.videoId, merged: merged, localState: applied.state)

            Task { [weak self] in
                guard let self else { return }
                await self.files.saveSyncedStudyState(merged)
                let currentLocal = await self.files.loadStudyState(videoId: incoming.videoId)
                let reapplied = StudyStateMerge.applyMerged(
                    merged,
                    onto: currentLocal,
                    selfDeviceId: selfDeviceId,
                    fallbackDurationSec: fallbackDur
                )
                if reapplied.state != currentLocal {
                    await self.files.saveStudyState(videoId: incoming.videoId, state: reapplied.state)
                }
            }
        }

        if progressChanged {
            persist()
        }

        let since = request.since ?? 0
        let outgoing = cachedSyncedStudyStates.values
            .filter { since <= 0 || $0.computedMaxUpdatedAt > since }
            .sorted { $0.videoId < $1.videoId }

        return StudySyncResponse(ok: true, serverTime: nowSec, states: outgoing)
    }

    // MARK: - Private Helpers

    private func buildSelfGroupMember(in currentGroup: GroupIdentity, nowMs: Int64) -> GroupMember {
        let existingSelf = currentGroup.members.first(where: { $0.id == currentGroup.selfDeviceId })
        let readyCount = localItems.values.filter { $0.state == .ready }.count
        return GroupMember(
            id: currentGroup.selfDeviceId,
            name: currentGroup.selfDeviceName,
            role: currentGroup.selfRole,
            endpoints: GroupStateMerge.mergeEndpoints(currentSelfEndpoints(), existingSelf?.endpoints ?? []),
            joinedAt: existingSelf?.joinedAt ?? nowMs,
            lastSeenAt: nowMs,
            syncedCount: readyCount,
            totalCount: readyCount,
            background: pausedInBackground,
            online: true,
            inventory: buildDeviceInventory(),
            inventoryUpdatedAt: nowMs
        )
    }

    private func resolvePublicRelativeURL(_ relativePath: String, allowedSubdir: String) -> URL? {
        guard !relativePath.isEmpty,
              !relativePath.hasPrefix("/"),
              !relativePath.hasPrefix("\\"),
              !relativePath.contains("\\"),
              !relativePath.contains("\0") else { return nil }
        let prefix = "\(allowedSubdir)/"
        if relativePath.hasPrefix(prefix) {
            let leaf = String(relativePath.dropFirst(prefix.count))
            guard Self.isSafeSingleFileName(leaf) else { return nil }
            return files.documentsDirectoryURL
                .appendingPathComponent(allowedSubdir, isDirectory: true)
                .appendingPathComponent(leaf)
        }
        guard Self.isSafeSingleFileName(relativePath) else { return nil }
        return files.documentsDirectoryURL.appendingPathComponent(relativePath)
    }

    private static func isSafeSingleFileName(_ name: String) -> Bool {
        guard !name.isEmpty, !name.contains("\0") else { return false }
        if name.contains("/") || name.contains("\\") { return false }
        if name == "." || name == ".." { return false }
        return true
    }

    private func readLocalStudyStateSyncIfAvailable(videoId: String) -> VideoStudyState? {
        guard let disk = files as? DiskMirrorFileStore else { return nil }
        let url = disk.rootURL
            .appendingPathComponent("library", isDirectory: true)
            .appendingPathComponent(videoId, isDirectory: true)
            .appendingPathComponent("study.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(VideoStudyState.self, from: data)
    }

    private func writeSyncedStudyFilesSyncIfAvailable(
        videoId: String,
        merged: SyncedStudyState,
        localState: VideoStudyState
    ) {
        guard let disk = files as? DiskMirrorFileStore else { return }
        let dir = disk.rootURL
            .appendingPathComponent("library", isDirectory: true)
            .appendingPathComponent(videoId, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let crdtData = try? JSONEncoder().encode(merged) {
            try? crdtData.write(to: dir.appendingPathComponent("study-crdt.json"), options: .atomic)
        }
        if let localData = try? JSONEncoder().encode(localState) {
            try? localData.write(to: dir.appendingPathComponent("study.json"), options: .atomic)
        }
    }
}
