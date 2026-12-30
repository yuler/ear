import Foundation

// MARK: - Default Group & Study Sync Protocol Implementations

public extension MirrorAPIClientProtocol {
    func joinGroup(
        endpoints: [DeviceEndpoint],
        code: String,
        deviceName: String,
        deviceId: String?,
        selfEndpoints: [DeviceEndpoint]
    ) async throws -> (response: GroupJoinResponse, endpoint: DeviceEndpoint) {
        throw MirrorAPIError.httpError(status: 501, detail: "Group API not implemented")
    }

    func syncGroup(
        mac: PairedMac,
        auth: GroupAuthContext,
        request: GroupSyncRequest
    ) async throws -> (response: GroupSyncResponse, endpoint: DeviceEndpoint) {
        throw MirrorAPIError.httpError(status: 501, detail: "Group API not implemented")
    }

    func revokeGroupDevice(
        mac: PairedMac,
        auth: GroupAuthContext,
        targetDeviceId: String
    ) async throws -> GroupRevokeResponse {
        throw MirrorAPIError.httpError(status: 501, detail: "Group API not implemented")
    }

    func fetchGroupLibrary(
        mac: PairedMac,
        auth: GroupAuthContext
    ) async throws -> (response: GroupLibraryResponse, endpoint: DeviceEndpoint) {
        throw MirrorAPIError.httpError(status: 501, detail: "Group API not implemented")
    }

    func deleteGroupVideo(
        mac: PairedMac,
        auth: GroupAuthContext,
        videoId: String
    ) async throws -> GroupDeleteVideoResponse {
        throw MirrorAPIError.httpError(status: 501, detail: "Group API not implemented")
    }

    func fetchGroupMediaRange(
        mac: PairedMac,
        auth: GroupAuthContext,
        videoId: String,
        start: Int64,
        end: Int64,
        options: MediaRangeOptions
    ) async throws -> Data {
        try await fetchMediaRange(
            mac: mac,
            token: auth.groupSecret,
            videoId: videoId,
            start: start,
            end: end,
            options: options
        )
    }

    func fetchGroupCaptions(mac: PairedMac, auth: GroupAuthContext, videoId: String) async throws -> Data? {
        try await fetchCaptions(mac: mac, token: auth.groupSecret, videoId: videoId)
    }

    func fetchGroupSecondaryCaptions(mac: PairedMac, auth: GroupAuthContext, videoId: String) async throws -> Data? {
        try await fetchSecondaryCaptions(mac: mac, token: auth.groupSecret, videoId: videoId)
    }

    func fetchGroupPoster(mac: PairedMac, auth: GroupAuthContext, videoId: String) async throws -> Data? {
        try await fetchPoster(mac: mac, token: auth.groupSecret, videoId: videoId)
    }

    func syncStudyStates(
        to mac: PairedMac,
        auth: GroupAuthContext,
        request: StudySyncRequest
    ) async throws -> StudySyncResponse {
        StudySyncResponse(ok: true, serverTime: Int64(Date().timeIntervalSince1970), states: [])
    }

    func fetchStudyState(
        from mac: PairedMac,
        auth: GroupAuthContext,
        videoId: String
    ) async throws -> SyncedStudyState? {
        nil
    }

    func buildSignedStreamRequest(
        for mac: PairedMac,
        videoId: String,
        auth: GroupAuthContext
    ) -> (url: URL, headers: [String: String])? {
        guard MirrorValidation.isSafeVideoId(videoId),
              let endpoint = mac.resolvedEndpoints.first else {
            return nil
        }
        let encodedId = videoId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? videoId
        let path = "/v2/videos/\(encodedId)/media"
        guard let url = endpoint.url(path: path) else { return nil }
        let headers = GroupCrypto.signRequest(
            method: "GET",
            path: path,
            body: Data(),
            groupId: auth.groupId,
            deviceId: auth.deviceId,
            groupSecret: auth.groupSecret
        )
        return (url, headers)
    }
}

// MARK: - HTTPMirrorAPIClient M2 Study Sync & Signed Stream Requests

extension HTTPMirrorAPIClient {
    public func syncStudyStates(
        to mac: PairedMac,
        auth: GroupAuthContext,
        request: StudySyncRequest
    ) async throws -> StudySyncResponse {
        let body = try JSONEncoder().encode(request)
        let result = try await router.executeWithFailover(
            forDeviceId: mac.id,
            advertisedEndpoints: mac.resolvedEndpoints
        ) { endpoint in
            let req = try self.makeSignedGroupRequest(
                endpoint: endpoint,
                path: "/v2/study/sync",
                method: "POST",
                body: body,
                timeout: 8,
                auth: auth
            )
            let (data, http) = try await self.execute(req)
            if http.statusCode == 401 { throw self.classifyUnauthorized(data) }
            guard (200...299).contains(http.statusCode) else {
                let errObj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                throw MirrorAPIError.httpError(status: http.statusCode, detail: errObj?["error"] as? String)
            }
            guard let decoded = try? JSONDecoder().decode(StudySyncResponse.self, from: data) else {
                throw MirrorAPIError.httpError(status: http.statusCode, detail: "Malformed study sync response")
            }
            return decoded
        }
        return result.value
    }

    public func fetchStudyState(
        from mac: PairedMac,
        auth: GroupAuthContext,
        videoId: String
    ) async throws -> SyncedStudyState? {
        guard MirrorValidation.isSafeVideoId(videoId) else {
            throw MirrorAPIError.httpError(status: 400, detail: "Invalid videoId")
        }
        let path = "/v2/study/\(encodePathId(videoId))"
        let result = try await router.executeWithFailover(
            forDeviceId: mac.id,
            advertisedEndpoints: mac.resolvedEndpoints
        ) { endpoint in
            let req = try self.makeSignedGroupRequest(
                endpoint: endpoint,
                path: path,
                method: "GET",
                body: Data(),
                timeout: 6,
                auth: auth
            )
            let (data, http) = try await self.execute(req)
            if http.statusCode == 404 { return nil as SyncedStudyState? }
            if http.statusCode == 401 { throw self.classifyUnauthorized(data) }
            guard (200...299).contains(http.statusCode) else {
                let errObj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                throw MirrorAPIError.httpError(status: http.statusCode, detail: errObj?["error"] as? String)
            }
            guard let decoded = try? JSONDecoder().decode(SyncedStudyState.self, from: data) else {
                throw MirrorAPIError.httpError(status: http.statusCode, detail: "Malformed study state response")
            }
            return decoded
        }
        return result.value
    }

    public func buildSignedStreamRequest(
        for mac: PairedMac,
        videoId: String,
        auth: GroupAuthContext
    ) -> (url: URL, headers: [String: String])? {
        guard MirrorValidation.isSafeVideoId(videoId) else { return nil }
        let candidates = router.orderedCandidates(
            forDeviceId: mac.id,
            advertisedEndpoints: mac.resolvedEndpoints
        )
        guard let endpoint = candidates.first else { return nil }
        let path = "/v2/videos/\(encodePathId(videoId))/media"
        guard let url = endpoint.url(path: path) else { return nil }
        let headers = GroupCrypto.signRequest(
            method: "GET",
            path: path,
            body: Data(),
            groupId: auth.groupId,
            deviceId: auth.deviceId,
            groupSecret: auth.groupSecret
        )
        return (url, headers)
    }
}
