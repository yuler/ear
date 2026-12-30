import Foundation

extension HTTPMirrorAPIClient {
    public func makeSignedGroupRequest(
        endpoint: DeviceEndpoint,
        path: String,
        method: String,
        body: Data = Data(),
        timeout: TimeInterval,
        auth: GroupAuthContext
    ) throws -> URLRequest {
        guard let url = endpoint.url(path: path) else {
            throw MirrorAPIError.unreachable("Invalid endpoint: \(endpoint.routeKey)")
        }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method.uppercased()
        if !body.isEmpty {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if method.uppercased() == "POST" {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        GroupCrypto.applySignature(
            to: &req,
            body: body,
            groupId: auth.groupId,
            deviceId: auth.deviceId,
            groupSecret: auth.groupSecret
        )
        return req
    }

    private func classifyUnauthorized(_ data: Data) -> MirrorAPIError {
        if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let err = (obj["error"] as? String)?.lowercased(),
           err == "revoked" {
            return .revoked
        }
        return .unpaired
    }

    public func joinGroup(
        endpoints: [DeviceEndpoint],
        code: String,
        deviceName: String,
        deviceId: String?,
        selfEndpoints: [DeviceEndpoint] = []
    ) async throws -> (response: GroupJoinResponse, endpoint: DeviceEndpoint) {
        let payload = GroupJoinRequest(
            code: code,
            deviceId: deviceId,
            deviceName: deviceName,
            role: .mobile,
            endpoints: selfEndpoints
        )
        let body = try JSONEncoder().encode(payload)

        let result = try await router.executeAcrossEndpoints(endpoints) { endpoint in
            guard let url = endpoint.url(path: "/v2/group/join") else {
                throw MirrorAPIError.unreachable("Invalid join endpoint: \(endpoint.routeKey)")
            }
            var req = URLRequest(url: url, timeoutInterval: 6)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body

            let (data, http) = try await self.execute(req)
            if !(200...299).contains(http.statusCode) {
                let errObj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                let errCode = errObj?["error"] as? String
                let attempts = (errObj?["attemptsRemaining"] as? NSNumber)?.intValue
                if errCode == "pair_locked" || http.statusCode == 429 { throw MirrorAPIError.pairLocked }
                if errCode == "code_expired" { throw MirrorAPIError.codeExpired }
                if errCode == "invalid_code" || http.statusCode == 401 {
                    throw MirrorAPIError.invalidCode(attemptsRemaining: attempts)
                }
                throw MirrorAPIError.httpError(status: http.statusCode, detail: errCode)
            }
            guard let decoded = try? JSONDecoder().decode(GroupJoinResponse.self, from: data),
                  !decoded.groupId.isEmpty,
                  !decoded.groupSecret.isEmpty,
                  !decoded.deviceId.isEmpty else {
                throw MirrorAPIError.httpError(status: http.statusCode, detail: "Malformed group join response")
            }
            return decoded
        }

        router.recordSuccess(result.endpoint, forDeviceId: result.value.hostDevice.id)
        return (result.value, result.endpoint)
    }

    public func syncGroup(
        mac: PairedMac,
        auth: GroupAuthContext,
        request: GroupSyncRequest
    ) async throws -> (response: GroupSyncResponse, endpoint: DeviceEndpoint) {
        let body = try JSONEncoder().encode(request)
        let result = try await router.executeWithFailover(
            forDeviceId: mac.id,
            advertisedEndpoints: mac.resolvedEndpoints
        ) { endpoint in
            let req = try self.makeSignedGroupRequest(
                endpoint: endpoint,
                path: "/v2/group/sync",
                method: "POST",
                body: body,
                timeout: 6,
                auth: auth
            )
            let (data, http) = try await self.execute(req)
            if http.statusCode == 401 { throw self.classifyUnauthorized(data) }
            guard (200...299).contains(http.statusCode) else {
                let errObj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                throw MirrorAPIError.httpError(status: http.statusCode, detail: errObj?["error"] as? String)
            }
            guard let decoded = try? JSONDecoder().decode(GroupSyncResponse.self, from: data) else {
                throw MirrorAPIError.httpError(status: http.statusCode, detail: "Malformed group sync response")
            }
            return decoded
        }
        return (result.value, result.endpoint)
    }

    public func revokeGroupDevice(
        mac: PairedMac,
        auth: GroupAuthContext,
        targetDeviceId: String
    ) async throws -> GroupRevokeResponse {
        let body = try JSONEncoder().encode(GroupRevokeRequest(targetDeviceId: targetDeviceId))
        let result = try await router.executeWithFailover(
            forDeviceId: mac.id,
            advertisedEndpoints: mac.resolvedEndpoints
        ) { endpoint in
            let req = try self.makeSignedGroupRequest(
                endpoint: endpoint,
                path: "/v2/group/revoke",
                method: "POST",
                body: body,
                timeout: 6,
                auth: auth
            )
            let (data, http) = try await self.execute(req)
            if http.statusCode == 401 { throw self.classifyUnauthorized(data) }
            guard (200...299).contains(http.statusCode) else {
                let errObj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                throw MirrorAPIError.httpError(status: http.statusCode, detail: errObj?["error"] as? String)
            }
            guard let decoded = try? JSONDecoder().decode(GroupRevokeResponse.self, from: data) else {
                throw MirrorAPIError.httpError(status: http.statusCode, detail: "Malformed group revoke response")
            }
            return decoded
        }
        return result.value
    }

    public func fetchGroupLibrary(
        mac: PairedMac,
        auth: GroupAuthContext
    ) async throws -> (response: GroupLibraryResponse, endpoint: DeviceEndpoint) {
        let result = try await router.executeWithFailover(
            forDeviceId: mac.id,
            advertisedEndpoints: mac.resolvedEndpoints
        ) { endpoint in
            let req = try self.makeSignedGroupRequest(
                endpoint: endpoint,
                path: "/v2/library",
                method: "GET",
                body: Data(),
                timeout: 6,
                auth: auth
            )
            let (data, http) = try await self.execute(req)
            if http.statusCode == 401 { throw self.classifyUnauthorized(data) }
            guard (200...299).contains(http.statusCode) else {
                throw MirrorAPIError.httpError(status: http.statusCode, detail: nil)
            }
            guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let parsed = Self.validateGroupLibraryJSON(obj) else {
                throw MirrorAPIError.httpError(status: http.statusCode, detail: "Malformed group library response")
            }
            return parsed
        }
        return (result.value, result.endpoint)
    }

    public func deleteGroupVideo(
        mac: PairedMac,
        auth: GroupAuthContext,
        videoId: String
    ) async throws -> GroupDeleteVideoResponse {
        guard MirrorValidation.isSafeVideoId(videoId) else {
            throw MirrorAPIError.httpError(status: 400, detail: "Invalid videoId")
        }
        let encodedId = videoId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? videoId
        let result = try await router.executeWithFailover(
            forDeviceId: mac.id,
            advertisedEndpoints: mac.resolvedEndpoints
        ) { endpoint in
            let req = try self.makeSignedGroupRequest(
                endpoint: endpoint,
                path: "/v2/videos/\(encodedId)",
                method: "DELETE",
                body: Data(),
                timeout: 8,
                auth: auth
            )
            let (data, http) = try await self.execute(req)
            if http.statusCode == 401 { throw self.classifyUnauthorized(data) }
            guard (200...299).contains(http.statusCode) else {
                let errObj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                throw MirrorAPIError.httpError(status: http.statusCode, detail: errObj?["error"] as? String)
            }
            if let decoded = try? JSONDecoder().decode(GroupDeleteVideoResponse.self, from: data) {
                return decoded
            }
            return GroupDeleteVideoResponse(ok: true, videoId: videoId, deleted: true)
        }
        return result.value
    }

    public func fetchGroupMediaRange(
        mac: PairedMac,
        auth: GroupAuthContext,
        videoId: String,
        start: Int64,
        end: Int64,
        options: MediaRangeOptions
    ) async throws -> Data {
        let expectedLen = Int(end - start + 1)
        let encodedId = videoId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? videoId
        let result = try await router.executeWithFailover(
            forDeviceId: mac.id,
            advertisedEndpoints: mac.resolvedEndpoints
        ) { endpoint in
            var req = try self.makeSignedGroupRequest(
                endpoint: endpoint,
                path: "/v2/videos/\(encodedId)/media",
                method: "GET",
                body: Data(),
                timeout: 30,
                auth: auth
            )
            req.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
            if let sha = options.expectedContentSha256 {
                req.setValue("\"sha256:\(sha)\"", forHTTPHeaderField: "If-Match")
            }

            let (data, http) = try await self.execute(req)
            if http.statusCode == 401 { throw self.classifyUnauthorized(data) }
            if http.statusCode == 412 || http.statusCode == 416 { throw MirrorAPIError.representationChanged }
            guard (200...299).contains(http.statusCode) else {
                throw MirrorAPIError.httpError(status: http.statusCode, detail: nil)
            }
            guard http.statusCode == 206 else {
                throw MirrorAPIError.invalidRangeResponse("Expected 206, received \(http.statusCode)")
            }
            guard let contentRange = MirrorValidation.parseContentRangeHeader(http.value(forHTTPHeaderField: "Content-Range")) else {
                throw MirrorAPIError.invalidRangeResponse("Missing or malformed Content-Range")
            }
            if let expectedTotal = options.expectedTotalBytes, contentRange.total != expectedTotal {
                throw MirrorAPIError.representationChanged
            }
            guard contentRange.start == start && contentRange.end == end else {
                throw MirrorAPIError.invalidRangeResponse("Range mismatch \(contentRange.start)-\(contentRange.end)")
            }
            if let expectedSha = options.expectedContentSha256 {
                let expectedEtag = "\"sha256:\(expectedSha)\""
                let respEtag = http.value(forHTTPHeaderField: "ETag")?.trimmingCharacters(in: .whitespaces)
                let respSha = http.value(forHTTPHeaderField: "X-Ear-Content-Sha256")?.trimmingCharacters(in: .whitespaces)
                if respEtag != expectedEtag && respSha != expectedSha {
                    throw MirrorAPIError.representationChanged
                }
            }
            guard data.count == expectedLen else {
                throw MirrorAPIError.invalidRangeResponse("Payload length \(data.count) != \(expectedLen)")
            }
            return data
        }
        return result.value
    }

    public func fetchGroupCaptions(
        mac: PairedMac,
        auth: GroupAuthContext,
        videoId: String
    ) async throws -> Data? {
        try await fetchGroupResource(
            mac: mac,
            auth: auth,
            path: "/v2/videos/\(encodePathId(videoId))/captions",
            maxBytes: MirrorConstants.maxCaptionsBytes,
            allowEmpty: true
        )
    }

    public func fetchGroupSecondaryCaptions(
        mac: PairedMac,
        auth: GroupAuthContext,
        videoId: String
    ) async throws -> Data? {
        try await fetchGroupResource(
            mac: mac,
            auth: auth,
            path: "/v2/videos/\(encodePathId(videoId))/secondary-captions",
            maxBytes: MirrorConstants.maxCaptionsBytes,
            allowEmpty: true
        )
    }

    public func fetchGroupPoster(
        mac: PairedMac,
        auth: GroupAuthContext,
        videoId: String
    ) async throws -> Data? {
        try await fetchGroupResource(
            mac: mac,
            auth: auth,
            path: "/v2/videos/\(encodePathId(videoId))/poster",
            maxBytes: MirrorConstants.maxThumbnailBytes,
            allowEmpty: false
        )
    }

    private func encodePathId(_ videoId: String) -> String {
        videoId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? videoId
    }

    private func fetchGroupResource(
        mac: PairedMac,
        auth: GroupAuthContext,
        path: String,
        maxBytes: Int,
        allowEmpty: Bool
    ) async throws -> Data? {
        let result = try await router.executeWithFailover(
            forDeviceId: mac.id,
            advertisedEndpoints: mac.resolvedEndpoints
        ) { endpoint in
            let req = try self.makeSignedGroupRequest(
                endpoint: endpoint,
                path: path,
                method: "GET",
                body: Data(),
                timeout: 8,
                auth: auth
            )
            let (data, http) = try await self.execute(req)
            if http.statusCode == 404 { return nil as Data? }
            if http.statusCode == 401 { throw self.classifyUnauthorized(data) }
            guard (200...299).contains(http.statusCode),
                  (allowEmpty || !data.isEmpty),
                  data.count <= maxBytes else {
                return nil as Data?
            }
            return data
        }
        return result.value
    }
}
