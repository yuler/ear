import Foundation

public struct PendingPeerPull: Codable, Equatable, Identifiable, Sendable {
    public let videoId: String
    public let peerId: String
    public let peerName: String
    public let title: String
    public let requestedAt: Int64

    public var id: String { "\(peerId)::\(videoId)" }

    public init(
        videoId: String,
        peerId: String,
        peerName: String,
        title: String,
        requestedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.videoId = videoId
        self.peerId = peerId
        self.peerName = peerName
        self.title = title
        self.requestedAt = requestedAt
    }
}

public enum PeerPullOutcome: Equatable, Sendable {
    case started
    case waitingForPeerOnline(peerName: String)
    case alreadyReady
    case unavailable
}

extension MirrorEngine {
    public var mobilePeers: [GroupMember] {
        guard let group else { return [] }
        return group.members.filter { $0.role == .mobile && $0.id != group.selfDeviceId }
    }

    public func isMobilePeerOnline(_ peerId: String) -> Bool {
        if onlinePeerIds.contains(peerId) || bonjourDiscoveredDeviceIds.contains(peerId) {
            return true
        }
        return mobilePeers.first(where: { $0.id == peerId })?.online == true
    }

    public func hasPendingPull(videoId: String, peerId: String) -> Bool {
        pendingPeerPulls.contains { $0.videoId == videoId && $0.peerId == peerId }
    }

    public func pendingPulls(forPeerId peerId: String) -> [PendingPeerPull] {
        pendingPeerPulls.filter { $0.peerId == peerId }
    }

    // MARK: - Peer HTTP Server Lifecycle

    public func startPeerServerIfNeeded() {
        guard enablePeerServer, let group else { return }
        if peerServer == nil {
            peerServer = GroupPeerHTTPServer(dataSource: self)
        }
        if peerServer?.isRunning != true {
            peerServer?.start(
                groupId: group.groupId,
                deviceId: group.selfDeviceId,
                deviceName: group.selfDeviceName
            )
        }
    }

    public func stopPeerServer() {
        peerServer?.stop()
        activeInviteSession = nil
    }

    public func updatePeerServerLifecycle(isBackground: Bool, hasActiveAudio: Bool) {
        guard isInGroup else {
            stopPeerServer()
            return
        }
        if isBackground && !hasActiveAudio {
            stopPeerServer()
        } else {
            startPeerServerIfNeeded()
        }
    }

    @discardableResult
    public func openGroupInvite() -> GroupPeerInviteSession? {
        guard isInGroup else { return nil }
        startPeerServerIfNeeded()
        let session = peerServer?.openInvite()
        activeInviteSession = session
        return session
    }

    public func closeGroupInvite() {
        peerServer?.closeInvite()
        activeInviteSession = nil
    }

    func currentSelfEndpoints() -> [DeviceEndpoint] {
        guard let endpoint = peerServer?.currentEndpoint else { return [] }
        return [endpoint]
    }

    func resetMobilePeerState() {
        stopPeerServer()
        onlinePeerIds.removeAll()
        pendingPeerPulls.removeAll()
        peerCatalogs.removeAll()
    }

    // MARK: - Mobile Peer Routing & Direct Gossip

    func resolvedEndpoints(for peer: GroupMember) -> [DeviceEndpoint] {
        endpointRouter.orderedCandidates(
            forDeviceId: peer.id,
            advertisedEndpoints: peer.endpoints
        )
    }

    func makePairedMac(for peer: GroupMember) -> PairedMac {
        let eps = resolvedEndpoints(for: peer)
        let primary = eps.first ?? peer.endpoints.first
        let host = primary?.host ?? "127.0.0.1"
        let port = primary?.port ?? MirrorConstants.defaultPort
        let short = String(peer.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
        return PairedMac(
            id: peer.id,
            name: peer.name,
            shortName: short.isEmpty ? "Peer" : short,
            transport: .lan,
            host: host,
            port: port,
            deviceId: effectiveSelfDeviceId,
            pairedAt: peer.joinedAt,
            lastSyncedAt: peer.lastSeenAt > 0 ? peer.lastSeenAt : nil,
            endpoints: eps.isEmpty ? peer.endpoints : eps,
            role: .mobile
        )
    }

    func onlineMobilePeerMacs() -> [PairedMac] {
        mobilePeers.compactMap { peer in
            guard isMobilePeerOnline(peer.id), !resolvedEndpoints(for: peer).isEmpty else {
                return nil
            }
            return makePairedMac(for: peer)
        }
    }

    func syncWithMobilePeers() async {
        guard let auth = activeGroupAuth() else { return }
        let peers = mobilePeers
        for peer in peers {
            let eps = resolvedEndpoints(for: peer)
            guard !eps.isEmpty else { continue }
            await syncWithMobilePeer(peer, auth: auth)
        }
    }

    func syncWithMobilePeer(_ peer: GroupMember, auth: GroupAuthContext) async {
        guard var currentGroup = group else { return }
        let peerMac = makePairedMac(for: peer)
        let readyCount = localItems.values.filter { $0.state == .ready }.count
        let req = GroupSyncRequest(
            deviceName: currentGroup.selfDeviceName,
            role: .mobile,
            endpoints: currentSelfEndpoints(),
            syncedCount: readyCount,
            totalCount: readyCount,
            background: pausedInBackground,
            inventory: buildDeviceInventory(),
            members: currentGroup.members,
            revocations: currentGroup.revocations,
            nowPlaying: localNowPlaying,
            clearNowPlaying: pendingClearNowPlaying ? true : nil
        )
        do {
            let (syncResp, usedEndpoint) = try await api.syncGroup(mac: peerMac, auth: auth, request: req)
            let wasOffline = !onlinePeerIds.contains(peer.id)
            onlinePeerIds.insert(peer.id)
            activeEndpointByMacId[peer.id] = usedEndpoint
            if pendingClearNowPlaying && localNowPlaying == nil {
                pendingClearNowPlaying = false
            }
            if let sessions = syncResp.activeSessions {
                updateRemoteActiveSessions(sessions, fromHub: peer.id)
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

            var incomingMembers = (syncResp.hostDevice.map { [$0] } ?? []) + syncResp.members
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            if let idx = incomingMembers.firstIndex(where: { $0.id == peer.id }) {
                incomingMembers[idx].online = true
                incomingMembers[idx].lastSeenAt = max(incomingMembers[idx].lastSeenAt, nowMs)
            }
            currentGroup.revocations = mergedRevocations
            currentGroup.members = GroupStateMerge.mergeMembers(
                currentGroup.members,
                incomingMembers,
                revocations: mergedRevocations
            )
            currentGroup.keyVersion = max(currentGroup.keyVersion, syncResp.keyVersion)
            if !syncResp.groupName.isEmpty {
                currentGroup.groupName = syncResp.groupName
            }
            self.group = currentGroup
            syncHubMacsFromGroup(currentGroup, fallbackEndpoint: nil)
            persist()

            if wasOffline || pendingPeerPulls.contains(where: { $0.peerId == peer.id }) {
                await flushPendingPeerPullsAsync(forPeerId: peer.id)
            }
        } catch MirrorAPIError.revoked {
            handleSelfRevoked()
        } catch {
            markMobilePeerOffline(peer.id)
        }
    }

    func markMobilePeerOffline(_ peerId: String) {
        onlinePeerIds.remove(peerId)
        if var currentGroup = group,
           let idx = currentGroup.members.firstIndex(where: { $0.id == peerId && $0.role == .mobile }) {
            currentGroup.members[idx].online = false
            group = currentGroup
        }
    }

    func handleBonjourMobilePeers(_ peersByDeviceId: [String: [DeviceEndpoint]], staleIds: Set<String>) {
        guard var currentGroup = group else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        var wokePeerIds: [String] = []
        var mutatedGroup = false

        for (deviceId, endpoints) in peersByDeviceId where deviceId != currentGroup.selfDeviceId {
            guard let idx = currentGroup.members.firstIndex(where: { $0.id == deviceId && $0.role == .mobile }) else {
                continue
            }
            let wasOffline = !onlinePeerIds.contains(deviceId)
            onlinePeerIds.insert(deviceId)
            if let firstEp = endpoints.first {
                activeEndpointByMacId[deviceId] = firstEp
            }
            currentGroup.members[idx].endpoints = GroupStateMerge.mergeEndpoints(
                endpoints,
                currentGroup.members[idx].endpoints
            )
            currentGroup.members[idx].online = true
            currentGroup.members[idx].lastSeenAt = max(currentGroup.members[idx].lastSeenAt, nowMs)
            mutatedGroup = true
            if wasOffline || pendingPeerPulls.contains(where: { $0.peerId == deviceId }) {
                wokePeerIds.append(deviceId)
            }
        }

        for staleId in staleIds {
            if let peer = currentGroup.members.first(where: { $0.id == staleId && $0.role == .mobile }),
               peer.endpoints.allSatisfy({ $0.kind == .bonjour }) {
                onlinePeerIds.remove(staleId)
                if let idx = currentGroup.members.firstIndex(where: { $0.id == staleId }) {
                    currentGroup.members[idx].online = false
                    mutatedGroup = true
                }
            }
        }

        if mutatedGroup {
            self.group = currentGroup
            persist()
        }

        for peerId in wokePeerIds where !pausedInBackground {
            flushPendingPeerPulls(forPeerId: peerId)
            if let peer = currentGroup.members.first(where: { $0.id == peerId }),
               let auth = activeGroupAuth() {
                Task { [weak self] in
                    await self?.syncWithMobilePeer(peer, auth: auth)
                    await self?.syncStudyStatesWithGroup()
                }
            }
        }
    }

    // MARK: - On-Demand Pull & Offline Wake-Up Queue

    @discardableResult
    public func pullVideoFromMobilePeer(videoId: String, peerId: String) async -> PeerPullOutcome {
        guard MirrorValidation.isSafeVideoId(videoId) else { return .unavailable }
        if localItems[videoId]?.state == .ready {
            pendingPeerPulls.removeAll { $0.videoId == videoId }
            return .alreadyReady
        }
        guard let peer = mobilePeers.first(where: { $0.id == peerId }),
              let auth = activeGroupAuth() else {
            return .unavailable
        }
        if activeVideoIds.contains(videoId) {
            return .started
        }

        guard isMobilePeerOnline(peerId) else {
            enqueuePendingPeerPull(videoId: videoId, peer: peer)
            return .waitingForPeerOnline(peerName: peer.name)
        }

        let peerMac = makePairedMac(for: peer)
        var remote = (peerCatalogs[peerId] ?? []).first(where: { $0.videoId == videoId })
        if remote == nil {
            do {
                let (libraryResp, endpoint) = try await api.fetchGroupLibrary(mac: peerMac, auth: auth)
                onlinePeerIds.insert(peerId)
                activeEndpointByMacId[peerId] = endpoint
                peerCatalogs[peerId] = libraryResp.items
                remote = libraryResp.items.first(where: { $0.videoId == videoId })
            } catch MirrorAPIError.revoked {
                handleSelfRevoked()
                return .unavailable
            } catch {
                markMobilePeerOffline(peerId)
                enqueuePendingPeerPull(videoId: videoId, peer: peer)
                return .waitingForPeerOnline(peerName: peer.name)
            }
        }

        guard let targetRemote = remote else {
            pendingPeerPulls.removeAll { $0.videoId == videoId && $0.peerId == peerId }
            return .unavailable
        }

        pendingPeerPulls.removeAll { $0.videoId == videoId }
        if localItems[videoId]?.state == .removed {
            localItems.removeValue(forKey: videoId)
        }
        finishedPosterAttempts.insert(videoId)
        startTransfer(remote: targetRemote, mac: peerMac, auth: .group(auth))
        return .started
    }

    public func refreshPeerLibrary(peerId: String) async {
        guard let peer = mobilePeers.first(where: { $0.id == peerId }),
              let auth = activeGroupAuth() else { return }
        let eps = resolvedEndpoints(for: peer)
        guard !eps.isEmpty else { return }
        let peerMac = makePairedMac(for: peer)
        do {
            let (libraryResp, endpoint) = try await api.fetchGroupLibrary(mac: peerMac, auth: auth)
            onlinePeerIds.insert(peerId)
            activeEndpointByMacId[peerId] = endpoint
            peerCatalogs[peerId] = libraryResp.items
            if var currentGroup = group,
               let idx = currentGroup.members.firstIndex(where: { $0.id == peerId }) {
                currentGroup.members[idx].online = true
                group = currentGroup
            }
            await flushPendingPeerPullsAsync(forPeerId: peerId)
        } catch MirrorAPIError.revoked {
            handleSelfRevoked()
        } catch {
            markMobilePeerOffline(peerId)
        }
    }

    public func cancelPendingPeerPull(videoId: String, peerId: String) {
        pendingPeerPulls.removeAll { $0.videoId == videoId && $0.peerId == peerId }
    }

    func flushPendingPeerPulls(forPeerId peerId: String) {
        guard pendingPeerPulls.contains(where: { $0.peerId == peerId }) else { return }
        Task { [weak self] in
            await self?.flushPendingPeerPullsAsync(forPeerId: peerId)
        }
    }

    func flushPendingPeerPullsAsync(forPeerId peerId: String) async {
        let matching = pendingPeerPulls.filter { $0.peerId == peerId }
        guard !matching.isEmpty else { return }
        for pull in matching {
            _ = await pullVideoFromMobilePeer(videoId: pull.videoId, peerId: peerId)
        }
    }

    private func enqueuePendingPeerPull(videoId: String, peer: GroupMember) {
        guard !pendingPeerPulls.contains(where: { $0.videoId == videoId && $0.peerId == peer.id }) else {
            return
        }
        let title = peer.inventory?.first(where: { $0.videoId == videoId })?.title
            ?? peerCatalogs[peer.id]?.first(where: { $0.videoId == videoId })?.title
            ?? videoId
        pendingPeerPulls.append(
            PendingPeerPull(
                videoId: videoId,
                peerId: peer.id,
                peerName: peer.name,
                title: title
            )
        )
    }
}
