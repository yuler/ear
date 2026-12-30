import Foundation
import UIKit

extension MirrorEngine {
    public var isInGroup: Bool {
        group != nil
    }

    public var activeGroupRouteKind: EndpointKind? {
        let kinds = onlineMacIds.compactMap { activeEndpointByMacId[$0]?.kind }
        return kinds.min { $0.priorityRank < $1.priorityRank }
    }

    public var onlineGroupMemberCount: Int {
        guard let group else { return 0 }
        var count = 0
        for member in group.members {
            if member.id == group.selfDeviceId {
                count += 1
            } else if member.role == .hub {
                if onlineMacIds.contains(member.id) || member.online {
                    count += 1
                }
            } else if onlinePeerIds.contains(member.id) || member.online {
                count += 1
            }
        }
        return max(1, count)
    }

    func activeGroupAuth() -> GroupAuthContext? {
        guard let group,
              let secret = tokens.loadGroupSecret(forGroupId: group.groupId) else {
            return nil
        }
        return GroupAuthContext(
            groupId: group.groupId,
            deviceId: group.selfDeviceId,
            groupSecret: secret
        )
    }

    func resolveTransferAuth(for macId: String) -> TransferAuth? {
        if let auth = activeGroupAuth() {
            return .group(auth)
        }
        if let token = tokens.token(forServerId: macId) {
            return .legacy(token)
        }
        return nil
    }

    @discardableResult
    public func joinGroup(
        host: String,
        port: Int,
        code: String,
        scheme: String = "http",
        deviceName: String = UIDevice.current.name
    ) async throws -> GroupIdentity {
        let kind: EndpointKind = scheme.lowercased() == "https" ? .manual : .lan
        let payload = GroupJoinPayload(
            endpoints: [DeviceEndpoint(kind: kind, scheme: scheme, host: host, port: port)],
            code: code
        )
        return try await joinGroup(payload: payload, deviceName: deviceName)
    }

    @discardableResult
    public func joinGroup(
        payload: GroupJoinPayload,
        deviceName: String = UIDevice.current.name
    ) async throws -> GroupIdentity {
        let existingDeviceId = group?.selfDeviceId ?? macs.first?.deviceId
        let (response, usedEndpoint) = try await api.joinGroup(
            endpoints: payload.endpoints,
            code: payload.code,
            deviceName: deviceName,
            deviceId: existingDeviceId,
            selfEndpoints: currentSelfEndpoints()
        )

        // Clean break: stop previous group / legacy pairing state while preserving local .ready media & study state.
        if let previousGroup = group, previousGroup.groupId != response.groupId {
            stopGroupBonjour()
            tokens.deleteGroupSecret(forGroupId: previousGroup.groupId)
        }
        for oldMac in macs {
            tokens.removeToken(forServerId: oldMac.id)
        }
        cancelAllTransfers()
        catalogs.removeAll()
        onlineMacIds.removeAll()
        activeEndpointByMacId.removeAll()

        tokens.saveGroupSecret(response.groupSecret, forGroupId: response.groupId)

        var hostWithEndpoint = response.hostDevice
        hostWithEndpoint.endpoints = GroupStateMerge.mergeEndpoints(
            hostWithEndpoint.endpoints,
            [usedEndpoint]
        )
        hostWithEndpoint.online = true

        let mergedRevocations = GroupStateMerge.mergeRevocations([], response.revocations)
        let mergedMembers = GroupStateMerge.mergeMembers(
            [hostWithEndpoint],
            response.members,
            revocations: mergedRevocations
        )

        let identity = GroupIdentity(
            groupId: response.groupId,
            groupName: response.groupName.isEmpty ? response.groupId : response.groupName,
            keyVersion: response.keyVersion,
            selfDeviceId: response.deviceId,
            selfDeviceName: deviceName,
            selfRole: .mobile,
            members: mergedMembers,
            revocations: mergedRevocations,
            manualEndpoints: []
        )
        self.group = identity
        endpointRouter.setManualEndpoints([])
        endpointRouter.recordSuccess(usedEndpoint, forDeviceId: hostWithEndpoint.id)

        macs = []
        syncHubMacsFromGroup(identity, fallbackEndpoint: usedEndpoint)
        onlineMacIds.insert(hostWithEndpoint.id)
        activeEndpointByMacId[hostWithEndpoint.id] = usedEndpoint

        persist()
        startGroupBonjourIfNeeded()
        startPeerServerIfNeeded()
        await pollAllMacs()
        return self.group ?? identity
    }

    func pollGroupHub(_ mac: PairedMac, group: GroupIdentity, secret: String) async {
        let auth = GroupAuthContext(
            groupId: group.groupId,
            deviceId: group.selfDeviceId,
            groupSecret: secret
        )
        do {
            let (libraryResp, libEndpoint) = try await api.fetchGroupLibrary(mac: mac, auth: auth)
            onlineMacIds.insert(mac.id)
            activeEndpointByMacId[mac.id] = libEndpoint
            catalogs[mac.id] = libraryResp.items

            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            if let idx = macs.firstIndex(where: { $0.id == mac.id }) {
                macs[idx].lastSyncedAt = nowMs
                if !libraryResp.deviceName.isEmpty {
                    macs[idx].name = libraryResp.deviceName
                    macs[idx].shortName = Self.shortName(from: libraryResp.deviceName)
                }
            }

            let catalogAdapter = CatalogResponse(
                serverId: mac.id,
                serverName: libraryResp.deviceName,
                shortName: Self.shortName(from: libraryResp.deviceName),
                items: libraryResp.items,
                captionUpdates: libraryResp.captionUpdates
            )
            await syncUpdatedCaptionsIfNeeded(for: mac, auth: .group(auth), catalog: catalogAdapter)
            await syncGroupStatus(for: mac, auth: auth)
            refreshRemoteControlConnection()
            persist()
        } catch MirrorAPIError.revoked {
            handleSelfRevoked()
        } catch MirrorAPIError.unpaired {
            onlineMacIds.remove(mac.id)
        } catch {
            onlineMacIds.remove(mac.id)
        }
    }

    func syncGroupStatus(for mac: PairedMac, auth: GroupAuthContext) async {
        guard var currentGroup = group else { return }
        let counts = macSyncCounts(for: mac.id)
        let req = GroupSyncRequest(
            deviceName: currentGroup.selfDeviceName,
            role: .mobile,
            endpoints: currentSelfEndpoints(),
            syncedCount: counts.done,
            totalCount: counts.total,
            background: pausedInBackground,
            inventory: buildDeviceInventory(),
            members: currentGroup.members,
            revocations: currentGroup.revocations,
            nowPlaying: localNowPlaying,
            clearNowPlaying: pendingClearNowPlaying ? true : nil
        )
        do {
            let (syncResp, syncEndpoint) = try await api.syncGroup(mac: mac, auth: auth, request: req)
            activeEndpointByMacId[mac.id] = syncEndpoint
            if pendingClearNowPlaying && localNowPlaying == nil {
                pendingClearNowPlaying = false
            }
            if let sessions = syncResp.activeSessions {
                updateRemoteActiveSessions(sessions, fromHub: mac.id)
            } else {
                refreshRemoteActiveSessions()
            }
            let mergedRevocations = GroupStateMerge.mergeRevocations(
                currentGroup.revocations,
                syncResp.revocations
            )
            if mergedRevocations.contains(where: { $0.deviceId == currentGroup.selfDeviceId }) {
                handleSelfRevoked()
                return
            }
            let incomingMembers = (syncResp.hostDevice.map { [$0] } ?? []) + syncResp.members
            let mergedMembers = GroupStateMerge.mergeMembers(
                currentGroup.members,
                incomingMembers,
                revocations: mergedRevocations
            )
            currentGroup.revocations = mergedRevocations
            currentGroup.members = mergedMembers
            currentGroup.keyVersion = max(currentGroup.keyVersion, syncResp.keyVersion)
            if !syncResp.groupName.isEmpty {
                currentGroup.groupName = syncResp.groupName
            }
            self.group = currentGroup
            syncHubMacsFromGroup(currentGroup, fallbackEndpoint: syncEndpoint)
            persist()
        } catch MirrorAPIError.revoked {
            handleSelfRevoked()
        } catch {
            // Keep polling resilient if sync fails transiently.
        }
    }

    public func revokeDevice(deviceId targetDeviceId: String) async throws {
        guard var currentGroup = group,
              let auth = activeGroupAuth() else {
            return
        }

        if targetDeviceId == currentGroup.selfDeviceId {
            if let hub = macs.first(where: { onlineMacIds.contains($0.id) }) ?? macs.first {
                _ = try? await api.revokeGroupDevice(mac: hub, auth: auth, targetDeviceId: targetDeviceId)
            }
            leaveGroup(notifyRevoked: false)
            return
        }

        let orderedHubs = macs.filter { onlineMacIds.contains($0.id) }
            + macs.filter { !onlineMacIds.contains($0.id) }

        var remoteRevocations: [RevokedDevice] = []
        var lastError: Error?
        var succeeded = false
        for hub in orderedHubs {
            do {
                let resp = try await api.revokeGroupDevice(mac: hub, auth: auth, targetDeviceId: targetDeviceId)
                remoteRevocations = resp.revocations
                succeeded = true
                break
            } catch MirrorAPIError.revoked {
                handleSelfRevoked()
                return
            } catch {
                lastError = error
            }
        }
        if !succeeded, let lastError {
            throw lastError
        }

        let nowSec = Int64(Date().timeIntervalSince1970)
        let nextVersion = (currentGroup.revocations.map(\.version).max() ?? 0) + 1
        let localRecord = RevokedDevice(
            deviceId: targetDeviceId,
            revokedAt: nowSec,
            revokedBy: currentGroup.selfDeviceId,
            version: nextVersion
        )
        let mergedRevocations = GroupStateMerge.mergeRevocations(
            currentGroup.revocations + [localRecord],
            remoteRevocations
        )
        currentGroup.revocations = mergedRevocations
        currentGroup.members = GroupStateMerge.mergeMembers(
            currentGroup.members,
            [],
            revocations: mergedRevocations
        )
        self.group = currentGroup
        syncHubMacsFromGroup(currentGroup, fallbackEndpoint: nil)
        persist()
    }

    public func leaveGroup(notifyRevoked: Bool = false) {
        let oldGroupName = group?.groupName ?? ""
        if let oldGroupId = group?.groupId {
            tokens.deleteGroupSecret(forGroupId: oldGroupId)
        }
        stopGroupBonjour()
        disconnectRemoteControl()
        resetMobilePeerState()
        endpointRouter.setManualEndpoints([])
        group = nil

        let oldMacIds = macs.map(\.id)
        for id in oldMacIds {
            tokens.removeToken(forServerId: id)
            endpointRouter.reset(forDeviceId: id)
        }
        macs.removeAll()
        onlineMacIds.removeAll()
        catalogs.removeAll()
        activeEndpointByMacId.removeAll()
        remoteActiveSessions = []
        remoteActiveSessionsByHub.removeAll()
        localNowPlaying = nil
        pendingClearNowPlaying = false
        studySyncTask?.cancel()
        studySyncTask = nil
        presencePushTask?.cancel()
        presencePushTask = nil
        cancelAllTransfers()

        // Remove partial files; keep all .ready files and study progress intact.
        for (vid, rec) in localItems where rec.state == .partial {
            localItems.removeValue(forKey: vid)
            Task {
                await files.removeVideoFiles(
                    videoId: vid,
                    localFileName: rec.localFileName,
                    captionsFileName: rec.captionsFileName,
                    secondaryCaptionsFileName: rec.secondaryCaptionsFileName,
                    thumbnailFileName: rec.thumbnailFileName,
                    preserveStudyState: true
                )
            }
        }

        if notifyRevoked {
            lastNotice = .revokedFromGroup(groupName: oldGroupName)
        }
        persist()
    }

    func handleSelfRevoked() {
        leaveGroup(notifyRevoked: true)
    }

    public func deleteVideoFromGroup(videoId: String) async {
        activeTasks[videoId]?.cancel()
        activeTasks.removeValue(forKey: videoId)
        activeTransferMacs.removeValue(forKey: videoId)
        activeVideoIds.remove(videoId)
        cancelPosterAttempt(videoId: videoId)
        if activeVideoIds.isEmpty { transferBytesPerSecond = 0 }
        priorityQueue.removeAll { $0 == videoId }
        pendingDeleteFileRefs.removeValue(forKey: videoId)

        var attemptedHubs = 0
        var failedHubs = 0
        if let auth = activeGroupAuth() {
            let hubsWithVideo = macs.filter { mac in
                (catalogs[mac.id] ?? []).contains(where: { $0.videoId == videoId })
            }
            let targetHubs = hubsWithVideo.isEmpty
                ? macs.filter { onlineMacIds.contains($0.id) }
                : hubsWithVideo
            for hub in targetHubs {
                attemptedHubs += 1
                do {
                    _ = try await api.deleteGroupVideo(mac: hub, auth: auth, videoId: videoId)
                } catch MirrorAPIError.httpError(let status, _) where status == 404 {
                    // Already absent on that hub.
                } catch MirrorAPIError.revoked {
                    failedHubs += 1
                    handleSelfRevoked()
                    continue
                } catch {
                    failedHubs += 1
                    continue
                }
                if var list = catalogs[hub.id] {
                    list.removeAll { $0.videoId == videoId }
                    catalogs[hub.id] = list
                }
            }
        }

        let existing = localItems[videoId]
        // If any hub still holds the video (offline or delete failed), keep a .removed
        // tombstone like local delete does, so the next catalog poll does not re-download it.
        // An offline hub is not contacted, so it may still hold the video and re-advertise it later.
        let hasOfflineHub = macs.contains { !onlineMacIds.contains($0.id) }
        let remoteDeleteIncomplete = attemptedHubs == 0 || failedHubs > 0 || hasOfflineHub
        if remoteDeleteIncomplete {
            let before = existing ?? library.first(where: { $0.videoId == videoId }).map { item in
                LocalItemRecord(
                    videoId: item.videoId,
                    state: .removed,
                    title: item.title,
                    thumbnailUrl: item.thumbnailUrl,
                    url: item.url,
                    site: item.site,
                    durationMs: item.durationMs,
                    videoWidth: item.videoWidth,
                    videoHeight: item.videoHeight,
                    quality: item.quality,
                    subtitleLabel: item.subtitleLabel,
                    subtitleIsAuto: item.subtitleIsAuto,
                    sizeBytes: item.sizeBytes,
                    contentSha256: item.contentSha256,
                    downloadedBytes: 0,
                    mediaExt: item.mediaExt,
                    mimeType: item.mimeType,
                    hasCaptions: item.hasCaptions,
                    createdAt: item.createdAt,
                    updatedAt: item.updatedAt
                )
            }
            if var tombstone = before {
                tombstone.state = .removed
                tombstone.downloadedBytes = 0
                tombstone.localFileName = nil
                tombstone.captionsFileName = nil
                tombstone.secondaryCaptionsFileName = nil
                tombstone.thumbnailFileName = nil
                localItems[videoId] = tombstone
            } else {
                localItems.removeValue(forKey: videoId)
            }
        } else {
            localItems.removeValue(forKey: videoId)
        }
        await files.removeVideoFiles(
            videoId: videoId,
            localFileName: existing?.localFileName,
            captionsFileName: existing?.captionsFileName,
            secondaryCaptionsFileName: existing?.secondaryCaptionsFileName,
            thumbnailFileName: existing?.thumbnailFileName,
            preserveStudyState: true
        )
        persist()
        await refreshAvailableDeviceBytes()
    }

    public func addManualEndpoint(_ endpoint: DeviceEndpoint) {
        guard var currentGroup = group else { return }
        var list = currentGroup.manualEndpoints
        if !list.contains(where: { $0.routeKey == endpoint.routeKey }) {
            list.append(endpoint)
            currentGroup.manualEndpoints = list
            group = currentGroup
            endpointRouter.setManualEndpoints(list)
            persist()
            Task { await pollAllMacs() }
        }
    }

    public func removeManualEndpoint(_ endpoint: DeviceEndpoint) {
        guard var currentGroup = group else { return }
        currentGroup.manualEndpoints.removeAll { $0.routeKey == endpoint.routeKey }
        group = currentGroup
        endpointRouter.setManualEndpoints(currentGroup.manualEndpoints)
        persist()
    }

    // MARK: - Bonjour & Multi-Hub Roster Sync

    func startGroupBonjourIfNeeded() {
        guard enableBonjour, let group else { return }
        if bonjourBrowser == nil {
            bonjourBrowser = GroupBonjourBrowser()
        }
        bonjourBrowser?.start(
            groupId: group.groupId,
            selfDeviceId: group.selfDeviceId
        ) { [weak self] peersByDeviceId in
            Task { @MainActor [weak self] in
                self?.applyBonjourPeers(peersByDeviceId)
            }
        }
    }

    func stopGroupBonjour() {
        bonjourBrowser?.stop()
        bonjourBrowser = nil
        bonjourDiscoveredDeviceIds.removeAll()
        endpointRouter.clearBonjourEndpoints()
    }

    func applyBonjourPeers(_ peersByDeviceId: [String: [DeviceEndpoint]]) {
        let currentIds = Set(peersByDeviceId.keys)
        let staleIds = bonjourDiscoveredDeviceIds.subtracting(currentIds)
        for staleId in staleIds {
            endpointRouter.removeBonjourEndpoints(forDeviceId: staleId)
        }
        var wokeOfflineHub = false
        for (deviceId, endpoints) in peersByDeviceId {
            endpointRouter.updateBonjourEndpoints(endpoints, forDeviceId: deviceId)
            if macs.contains(where: { $0.id == deviceId }) && !onlineMacIds.contains(deviceId) {
                wokeOfflineHub = true
            }
        }
        bonjourDiscoveredDeviceIds = currentIds
        handleBonjourMobilePeers(peersByDeviceId, staleIds: staleIds)
        if wokeOfflineHub && !pausedInBackground {
            Task { await pollAllMacs() }
        }
    }

    func syncHubMacsFromGroup(_ identity: GroupIdentity, fallbackEndpoint: DeviceEndpoint?) {
        let revokedIds = Set(identity.revocations.map(\.deviceId))
        let hubMembers = identity.members.filter { $0.role == .hub && !revokedIds.contains($0.id) }
        let hubIds = Set(hubMembers.map(\.id))

        // Remove any hubs that were revoked or dropped.
        let droppedMacIds = macs.map(\.id).filter { !hubIds.contains($0) }
        for droppedId in droppedMacIds {
            macs.removeAll { $0.id == droppedId }
            onlineMacIds.remove(droppedId)
            catalogs.removeValue(forKey: droppedId)
            activeEndpointByMacId.removeValue(forKey: droppedId)
            endpointRouter.reset(forDeviceId: droppedId)
            for (videoId, taskMacId) in activeTransferMacs where taskMacId == droppedId {
                activeTasks[videoId]?.cancel()
                activeTasks.removeValue(forKey: videoId)
                activeTransferMacs.removeValue(forKey: videoId)
                activeVideoIds.remove(videoId)
            }
        }
        if activeVideoIds.isEmpty { transferBytesPerSecond = 0 }

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        for hub in hubMembers {
            let primaryEp = hub.endpoints.first ?? fallbackEndpoint
            let host = primaryEp?.host ?? "127.0.0.1"
            let port = primaryEp?.port ?? MirrorConstants.defaultPort
            let endpoints = hub.endpoints.isEmpty ? (fallbackEndpoint.map { [$0] } ?? []) : hub.endpoints

            if let idx = macs.firstIndex(where: { $0.id == hub.id }) {
                macs[idx].name = hub.name
                macs[idx].shortName = Self.shortName(from: hub.name)
                if !endpoints.isEmpty {
                    macs[idx].endpoints = endpoints
                    macs[idx].host = host
                    macs[idx].port = port
                }
                macs[idx].role = .hub
            } else {
                macs.append(
                    PairedMac(
                        id: hub.id,
                        name: hub.name,
                        shortName: Self.shortName(from: hub.name),
                        transport: .lan,
                        host: host,
                        port: port,
                        deviceId: identity.selfDeviceId,
                        pairedAt: hub.joinedAt > 0 ? hub.joinedAt : nowMs,
                        lastSyncedAt: nil,
                        endpoints: endpoints.isEmpty ? nil : endpoints,
                        role: .hub
                    )
                )
            }
        }
    }

    private static func shortName(from name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Hub" }
        return String(trimmed.prefix(32))
    }
}
