import Foundation

extension GroupPeerHTTPServer {
    /// Pure request router for all Group v2 peer endpoints.
    public func routeRequest(_ rawRequest: GroupPeerHTTPRequest) -> GroupPeerHTTPResponse {
        routeRequest(rawRequest, now: Int64(Date().timeIntervalSince1970))
    }

    func routeRequest(_ rawRequest: GroupPeerHTTPRequest, now: Int64) -> GroupPeerHTTPResponse {
        // Reject browser cross-origin requests.
        if rawRequest.headerValue("origin") != nil {
            return GroupPeerHTTPResponse.jsonError(
                status: 403,
                reason: "Forbidden",
                code: "forbidden_origin"
            )
        }

        let method = rawRequest.method.uppercased()
        let path = rawRequest.pathWithoutQuery

        if path == "/v2/health" {
            guard method == "GET" else { return methodNotAllowed() }
            return handleHealth()
        }

        if path == "/v2/group/join" {
            guard method == "POST" else { return methodNotAllowed() }
            return handleGroupJoin(rawRequest, now: now)
        }

        if path == "/v2/group/sync" {
            guard method == "POST" else { return methodNotAllowed() }
            return handleGroupSync(rawRequest, now: now)
        }

        if path == "/v2/study/sync" {
            guard method == "POST" else { return methodNotAllowed() }
            return handleStudySync(rawRequest, now: now)
        }

        if path == "/v2/library" {
            guard method == "GET" else { return methodNotAllowed() }
            return handleLibrary(rawRequest, now: now)
        }

        if path.hasPrefix("/v2/videos/") {
            return handleVideoRoute(rawRequest, method: method, path: path, now: now)
        }

        return GroupPeerHTTPResponse.jsonError(
            status: 404,
            reason: "Not Found",
            code: "not_found"
        )
    }

    // MARK: - Unauthenticated & Invite Routes

    private func handleHealth() -> GroupPeerHTTPResponse {
        let identity = dataSource?.currentGroupIdentity
        let endpoints: [[String: Any]] = currentEndpoint.map { ep in
            var dict: [String: Any] = [
                "kind": ep.kind.rawValue,
                "scheme": ep.scheme,
                "host": ep.host,
                "port": ep.port
            ]
            if let label = ep.label {
                dict["label"] = label
            }
            return [dict]
        } ?? []

        let serverName = identity?.selfDeviceName ?? "Ear"
        let payload: [String: Any] = [
            "ok": true,
            "protocolVersion": 2,
            "serverId": identity?.selfDeviceId ?? "",
            "serverName": serverName,
            "shortName": String(serverName.prefix(24)),
            "groupId": identity?.groupId ?? "",
            "groupName": identity?.groupName ?? "",
            "keyVersion": identity?.keyVersion ?? 1,
            "role": (identity?.selfRole ?? .mobile).rawValue,
            "endpoints": endpoints
        ]
        return GroupPeerHTTPResponse.jsonObject(status: 200, reason: "OK", object: payload)
    }

    private func handleGroupJoin(_ request: GroupPeerHTTPRequest, now: Int64) -> GroupPeerHTTPResponse {
        guard let payload = try? JSONDecoder().decode(GroupJoinRequest.self, from: request.body) else {
            return GroupPeerHTTPResponse.jsonError(
                status: 400,
                reason: "Bad Request",
                code: "invalid_json"
            )
        }

        let validation = inviteGate.verifyAndConsume(code: payload.code, now: now)
        inviteSession = inviteGate.currentSession(now: now)

        switch validation {
        case .locked:
            return GroupPeerHTTPResponse.jsonError(
                status: 423,
                reason: "Locked",
                code: "pair_locked"
            )
        case .expired:
            return GroupPeerHTTPResponse.jsonError(
                status: 410,
                reason: "Gone",
                code: "code_expired"
            )
        case .invalidCode(let attemptsRemaining):
            return GroupPeerHTTPResponse.jsonError(
                status: 401,
                reason: "Unauthorized",
                code: "invalid_code",
                extra: ["attemptsRemaining": attemptsRemaining]
            )
        case .accepted:
            break
        }

        let trimmedId = payload.deviceId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let deviceId = trimmedId.isEmpty
            ? "dev_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).lowercased()
            : String(trimmedId.prefix(64))
        let trimmedName = payload.deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let deviceName = trimmedName.isEmpty ? "Ear Device" : String(trimmedName.prefix(128))

        guard let joinResponse = dataSource?.handleIncomingGroupJoin(
            deviceId: deviceId,
            deviceName: deviceName,
            role: payload.role,
            endpoints: payload.endpoints
        ) else {
            return GroupPeerHTTPResponse.jsonError(
                status: 503,
                reason: "Service Unavailable",
                code: "group_unavailable"
            )
        }

        return GroupPeerHTTPResponse.jsonEncodable(status: 200, reason: "OK", value: joinResponse)
    }

    // MARK: - Signed Group & Study Routes

    private func handleGroupSync(_ request: GroupPeerHTTPRequest, now: Int64) -> GroupPeerHTTPResponse {
        let signed: GroupPeerSignedHeaders
        switch verifySignedRequest(request, now: now) {
        case .success(let headers):
            signed = headers
        case .failure(let errorResponse):
            return errorResponse
        }

        guard let payload = try? JSONDecoder().decode(GroupSyncRequest.self, from: request.body) else {
            return GroupPeerHTTPResponse.jsonError(
                status: 400,
                reason: "Bad Request",
                code: "invalid_json"
            )
        }

        guard let syncResponse = dataSource?.handleIncomingGroupSync(
            callerDeviceId: signed.deviceId,
            request: payload
        ) else {
            return GroupPeerHTTPResponse.jsonError(
                status: 503,
                reason: "Service Unavailable",
                code: "group_unavailable"
            )
        }

        return GroupPeerHTTPResponse.jsonEncodable(status: 200, reason: "OK", value: syncResponse)
    }

    private func handleStudySync(_ request: GroupPeerHTTPRequest, now: Int64) -> GroupPeerHTTPResponse {
        if case .failure(let errorResponse) = verifySignedRequest(request, now: now) {
            return errorResponse
        }

        let payload: StudySyncRequest
        if request.body.isEmpty {
            payload = StudySyncRequest()
        } else if let decoded = try? JSONDecoder().decode(StudySyncRequest.self, from: request.body) {
            payload = decoded
        } else {
            return GroupPeerHTTPResponse.jsonError(
                status: 400,
                reason: "Bad Request",
                code: "invalid_json"
            )
        }

        guard let response = dataSource?.handleIncomingStudySync(request: payload) else {
            return GroupPeerHTTPResponse.jsonError(
                status: 503,
                reason: "Service Unavailable",
                code: "study_unavailable"
            )
        }
        return GroupPeerHTTPResponse.jsonEncodable(status: 200, reason: "OK", value: response)
    }

    private func handleLibrary(_ request: GroupPeerHTTPRequest, now: Int64) -> GroupPeerHTTPResponse {
        if case .failure(let errorResponse) = verifySignedRequest(request, now: now) {
            return errorResponse
        }
        guard let dataSource, let identity = dataSource.currentGroupIdentity else {
            return GroupPeerHTTPResponse.jsonError(
                status: 503,
                reason: "Service Unavailable",
                code: "group_unavailable"
            )
        }

        struct LibraryWirePayload: Encodable {
            let groupId: String
            let deviceId: String
            let deviceName: String
            let items: [CatalogItem]
            let captionUpdates: [RemoteCaptionUpdate]
        }

        let wire = LibraryWirePayload(
            groupId: identity.groupId,
            deviceId: identity.selfDeviceId,
            deviceName: identity.selfDeviceName,
            items: dataSource.readyCatalogItems(),
            captionUpdates: []
        )
        return GroupPeerHTTPResponse.jsonEncodable(status: 200, reason: "OK", value: wire)
    }

    // MARK: - Signed Video Asset Routes

    private func handleVideoRoute(
        _ request: GroupPeerHTTPRequest,
        method: String,
        path: String,
        now: Int64
    ) -> GroupPeerHTTPResponse {
        let suffix = String(path.dropFirst("/v2/videos/".count))
        let components = suffix.split(separator: "/", omittingEmptySubsequences: false)
        // AVURLAsset HTTP Range streaming reuses static signed headers across multiple
        // byte-range requests; allow reusable nonces only for read-only GET .../media while
        // still enforcing HMAC signature, groupId, revocation, and timestamp skew checks.
        let isMediaStream = method == "GET" && components.count == 2 && components[1] == "media"
        if case .failure(let errorResponse) = verifySignedRequest(request, now: now, checkReplay: !isMediaStream) {
            return errorResponse
        }

        guard components.count == 2 else {
            return GroupPeerHTTPResponse.jsonError(status: 404, reason: "Not Found", code: "not_found")
        }

        let rawVideoId = String(components[0])
        let videoId = rawVideoId.removingPercentEncoding ?? rawVideoId
        let assetKind = String(components[1])

        guard MirrorValidation.isSafeVideoId(videoId) else {
            return GroupPeerHTTPResponse.jsonError(status: 400, reason: "Bad Request", code: "invalid_video_id")
        }

        switch assetKind {
        case "media":
            guard method == "GET" || method == "HEAD" else { return methodNotAllowed() }
            return handleMedia(request, method: method, videoId: videoId)
        case "captions":
            guard method == "GET" else { return methodNotAllowed() }
            return handleFileAsset(
                url: dataSource?.captionsFileURL(videoId: videoId, secondary: false),
                mimeType: "application/json; charset=utf-8",
                missingCode: "no_captions"
            )
        case "secondary-captions":
            guard method == "GET" else { return methodNotAllowed() }
            return handleFileAsset(
                url: dataSource?.captionsFileURL(videoId: videoId, secondary: true),
                mimeType: "application/json; charset=utf-8",
                missingCode: "no_secondary_captions"
            )
        case "poster":
            guard method == "GET" else { return methodNotAllowed() }
            let url = dataSource?.posterFileURL(videoId: videoId)
            return handleFileAsset(
                url: url,
                mimeType: Self.posterMimeType(for: url),
                missingCode: "no_poster"
            )
        default:
            return GroupPeerHTTPResponse.jsonError(status: 404, reason: "Not Found", code: "not_found")
        }
    }

    private func handleMedia(
        _ request: GroupPeerHTTPRequest,
        method: String,
        videoId: String
    ) -> GroupPeerHTTPResponse {
        guard let info = dataSource?.mediaFileInfo(videoId: videoId),
              let attrs = try? FileManager.default.attributesOfItem(atPath: info.fileURL.path),
              let fileSize = (attrs[.size] as? NSNumber)?.int64Value,
              fileSize >= 0 else {
            return GroupPeerHTTPResponse.jsonError(status: 404, reason: "Not Found", code: "no_media")
        }

        let cleanSha = info.contentSha256?.trimmingCharacters(in: .whitespacesAndNewlines)
        let etag = cleanSha.flatMap { $0.isEmpty ? nil : "\"sha256:\($0)\"" }

        if let ifMatch = request.headerValue("if-match") {
            let matched = ifMatch
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .contains { tag in
                    tag == "*" || (etag != nil && tag == etag)
                }
            if !matched {
                return GroupPeerHTTPResponse.jsonError(
                    status: 412,
                    reason: "Precondition Failed",
                    code: "representation_changed"
                )
            }
        }

        var headers: [String: String] = [
            "Content-Type": info.mimeType,
            "Accept-Ranges": "bytes"
        ]
        if let etag {
            headers["ETag"] = etag
        }
        if let cleanSha, !cleanSha.isEmpty {
            headers["X-Ear-Content-Sha256"] = cleanSha
        }

        let rangeHeader = request.headerValue("range")
        let statusCode: Int
        let reasonPhrase: String
        let startOffset: Int64
        let byteLength: Int64

        if let rangeHeader {
            guard let parsedRange = LocalHTTPByteRange.parse(rangeHeader: rangeHeader, fileSize: fileSize),
                  parsedRange.isPartial else {
                var unsatisfiableHeaders: [String: String] = [
                    "Content-Range": "bytes */\(fileSize)"
                ]
                if let etag { unsatisfiableHeaders["ETag"] = etag }
                if let cleanSha, !cleanSha.isEmpty {
                    unsatisfiableHeaders["X-Ear-Content-Sha256"] = cleanSha
                }
                return GroupPeerHTTPResponse(
                    statusCode: 416,
                    reasonPhrase: "Range Not Satisfiable",
                    headers: unsatisfiableHeaders,
                    body: .data(Data())
                )
            }
            statusCode = 206
            reasonPhrase = "Partial Content"
            startOffset = parsedRange.start
            byteLength = parsedRange.length
            headers["Content-Range"] = "bytes \(parsedRange.start)-\(parsedRange.end)/\(fileSize)"
        } else {
            statusCode = 200
            reasonPhrase = "OK"
            startOffset = 0
            byteLength = fileSize
        }

        headers["Content-Length"] = String(byteLength)
        if method == "HEAD" || byteLength == 0 {
            return GroupPeerHTTPResponse(
                statusCode: statusCode,
                reasonPhrase: reasonPhrase,
                headers: headers,
                body: .data(Data())
            )
        }

        return GroupPeerHTTPResponse(
            statusCode: statusCode,
            reasonPhrase: reasonPhrase,
            headers: headers,
            body: .fileRange(fileURL: info.fileURL, offset: startOffset, length: byteLength)
        )
    }

    private func handleFileAsset(
        url: URL?,
        mimeType: String,
        missingCode: String
    ) -> GroupPeerHTTPResponse {
        guard let url, let data = try? Data(contentsOf: url) else {
            return GroupPeerHTTPResponse.jsonError(status: 404, reason: "Not Found", code: missingCode)
        }
        return GroupPeerHTTPResponse(
            statusCode: 200,
            reasonPhrase: "OK",
            headers: ["Content-Type": mimeType],
            body: .data(data)
        )
    }

    // MARK: - Helpers

    private enum SignedRequestVerification {
        case success(GroupPeerSignedHeaders)
        case failure(GroupPeerHTTPResponse)
    }

    private func verifySignedRequest(
        _ request: GroupPeerHTTPRequest,
        now: Int64,
        checkReplay: Bool = true
    ) -> SignedRequestVerification {
        guard let identity = dataSource?.currentGroupIdentity,
              let secret = dataSource?.currentGroupSecret,
              !secret.isEmpty else {
            return .failure(
                GroupPeerHTTPResponse.jsonError(
                    status: 503,
                    reason: "Service Unavailable",
                    code: "group_unavailable"
                )
            )
        }

        switch GroupPeerAuth.verify(
            headers: request.headers,
            method: request.method,
            path: request.path,
            body: request.body,
            expectedGroupId: identity.groupId,
            groupSecret: secret,
            revocations: identity.revocations,
            nonceCache: nonceCache,
            now: now,
            checkReplay: checkReplay
        ) {
        case .success(let parsed):
            return .success(parsed)
        case .failure(let error):
            return .failure(
                GroupPeerHTTPResponse.jsonError(
                    status: 401,
                    reason: "Unauthorized",
                    code: error.errorCode
                )
            )
        }
    }

    private func methodNotAllowed() -> GroupPeerHTTPResponse {
        GroupPeerHTTPResponse.jsonError(
            status: 405,
            reason: "Method Not Allowed",
            code: "method_not_allowed"
        )
    }

    private static func posterMimeType(for url: URL?) -> String {
        switch url?.pathExtension.lowercased() {
        case "png": return "image/png"
        case "webp": return "image/webp"
        default: return "image/jpeg"
        }
    }
}
