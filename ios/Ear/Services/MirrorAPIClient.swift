import Foundation

// Group v2 signed API methods live in MirrorAPIClient+Group.swift; JSON validators live in MirrorAPIClient+Validation.swift.

public enum MirrorAPIError: Error, Equatable, Sendable {
    case invalidCode(attemptsRemaining: Int?)
    case codeExpired
    case pairLocked
    case unpaired
    case revoked
    case timeout
    case unreachable(String)
    case representationChanged
    case invalidRangeResponse(String)
    case httpError(status: Int, detail: String?)
}

public struct PairResponse: Equatable, Sendable {
    public let serverId: String
    public let serverName: String
    public let shortName: String
    public let deviceId: String
    public let token: String
    public let transport: TransportKind
}

public struct CatalogResponse: Equatable, Sendable {
    public let serverId: String
    public let serverName: String
    public let shortName: String
    public let items: [RemoteCatalogItem]
    public let captionUpdates: [RemoteCaptionUpdate]

    public init(
        serverId: String,
        serverName: String,
        shortName: String,
        items: [RemoteCatalogItem],
        captionUpdates: [RemoteCaptionUpdate] = []
    ) {
        self.serverId = serverId
        self.serverName = serverName
        self.shortName = shortName
        self.items = items
        self.captionUpdates = captionUpdates
    }
}

public struct MediaRangeOptions: Sendable {
    public let expectedTotalBytes: Int64?
    public let expectedContentSha256: String?

    public init(expectedTotalBytes: Int64? = nil, expectedContentSha256: String? = nil) {
        self.expectedTotalBytes = expectedTotalBytes
        self.expectedContentSha256 = expectedContentSha256
    }
}

public protocol MirrorAPIClientProtocol: Sendable {
    func pair(host: String, port: Int, code: String, deviceName: String, deviceId: String?) async throws -> PairResponse
    func fetchLibrary(mac: PairedMac, token: String) async throws -> CatalogResponse
    func fetchMediaRange(
        mac: PairedMac,
        token: String,
        videoId: String,
        start: Int64,
        end: Int64,
        options: MediaRangeOptions
    ) async throws -> Data
    func fetchCaptions(mac: PairedMac, token: String, videoId: String) async throws -> Data?
    func fetchSecondaryCaptions(mac: PairedMac, token: String, videoId: String) async throws -> Data?
    func fetchPoster(mac: PairedMac, token: String, videoId: String) async throws -> Data?
    func fetchThumbnail(urlString: String) async -> Data?
    func reportStatus(
        mac: PairedMac,
        token: String,
        syncedCount: Int,
        totalCount: Int,
        background: Bool,
        items: [DeviceInventoryItem]?
    ) async
    func unpair(mac: PairedMac, token: String) async

    // Group v2 API
    func joinGroup(
        endpoints: [DeviceEndpoint],
        code: String,
        deviceName: String,
        deviceId: String?,
        selfEndpoints: [DeviceEndpoint]
    ) async throws -> (response: GroupJoinResponse, endpoint: DeviceEndpoint)
    func syncGroup(
        mac: PairedMac,
        auth: GroupAuthContext,
        request: GroupSyncRequest
    ) async throws -> (response: GroupSyncResponse, endpoint: DeviceEndpoint)
    func revokeGroupDevice(
        mac: PairedMac,
        auth: GroupAuthContext,
        targetDeviceId: String
    ) async throws -> GroupRevokeResponse
    func fetchGroupLibrary(
        mac: PairedMac,
        auth: GroupAuthContext
    ) async throws -> (response: GroupLibraryResponse, endpoint: DeviceEndpoint)
    func deleteGroupVideo(
        mac: PairedMac,
        auth: GroupAuthContext,
        videoId: String
    ) async throws -> GroupDeleteVideoResponse
    func fetchGroupMediaRange(
        mac: PairedMac,
        auth: GroupAuthContext,
        videoId: String,
        start: Int64,
        end: Int64,
        options: MediaRangeOptions
    ) async throws -> Data
    func fetchGroupCaptions(mac: PairedMac, auth: GroupAuthContext, videoId: String) async throws -> Data?
    func fetchGroupSecondaryCaptions(mac: PairedMac, auth: GroupAuthContext, videoId: String) async throws -> Data?
    func fetchGroupPoster(mac: PairedMac, auth: GroupAuthContext, videoId: String) async throws -> Data?
}

public extension MirrorAPIClientProtocol {
    func fetchSecondaryCaptions(mac: PairedMac, token: String, videoId: String) async throws -> Data? {
        nil
    }

    func reportStatus(mac: PairedMac, token: String, syncedCount: Int, totalCount: Int, background: Bool) async {
        await reportStatus(mac: mac, token: token, syncedCount: syncedCount, totalCount: totalCount, background: background, items: nil)
    }

    func reportStatus(
        mac: PairedMac,
        token: String,
        syncedCount: Int,
        totalCount: Int,
        background: Bool,
        items: [DeviceInventoryItem]?
    ) async {
        await reportStatus(mac: mac, token: token, syncedCount: syncedCount, totalCount: totalCount, background: background)
    }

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
}

public final class HTTPMirrorAPIClient: MirrorAPIClientProtocol {
    let session: URLSession
    public let router: EndpointRouter

    public init(session: URLSession = .shared, router: EndpointRouter = EndpointRouter()) {
        self.session = session
        self.router = router
    }

    private func baseURL(host: String, port: Int) throws -> URL {
        guard MirrorValidation.isValidLanHost(host), port > 0, port <= 65535,
              let url = URL(string: "http://\(host):\(port)") else {
            throw MirrorAPIError.unreachable("Invalid LAN host: \(host)")
        }
        return url
    }

    func execute(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw MirrorAPIError.unreachable("Non-HTTP response")
            }
            return (data, http)
        } catch let error as MirrorAPIError {
            throw error
        } catch let urlError as URLError where urlError.code == .timedOut {
            throw MirrorAPIError.timeout
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw MirrorAPIError.unreachable(error.localizedDescription)
        }
    }

    public func pair(host: String, port: Int, code: String, deviceName: String, deviceId: String?) async throws -> PairResponse {
        let url = try baseURL(host: host, port: port).appendingPathComponent("v1/pair")
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var body: [String: String] = ["code": code, "deviceName": deviceName]
        if let deviceId { body["deviceId"] = deviceId }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, http) = try await execute(req)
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

        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let parsed = Self.validatePairJSON(obj) else {
            throw MirrorAPIError.httpError(status: http.statusCode, detail: "Malformed pair response")
        }
        return parsed
    }

    public func fetchLibrary(mac: PairedMac, token: String) async throws -> CatalogResponse {
        let url = try baseURL(host: mac.host, port: mac.port).appendingPathComponent("v1/library")
        var req = URLRequest(url: url, timeoutInterval: 5)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, http) = try await execute(req)
        if http.statusCode == 401 { throw MirrorAPIError.unpaired }
        guard (200...299).contains(http.statusCode) else {
            throw MirrorAPIError.httpError(status: http.statusCode, detail: nil)
        }
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let parsed = Self.validateCatalogJSON(obj) else {
            throw MirrorAPIError.httpError(status: http.statusCode, detail: "Malformed catalog response")
        }
        return parsed
    }

    public func fetchMediaRange(
        mac: PairedMac,
        token: String,
        videoId: String,
        start: Int64,
        end: Int64,
        options: MediaRangeOptions
    ) async throws -> Data {
        let expectedLen = Int(end - start + 1)
        let encodedId = videoId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? videoId
        let url = try baseURL(host: mac.host, port: mac.port).appendingPathComponent("v1/videos/\(encodedId)/media")
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
        if let sha = options.expectedContentSha256 {
            req.setValue("\"sha256:\(sha)\"", forHTTPHeaderField: "If-Match")
        }

        let (data, http) = try await execute(req)
        if http.statusCode == 401 { throw MirrorAPIError.unpaired }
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

    public func fetchCaptions(mac: PairedMac, token: String, videoId: String) async throws -> Data? {
        let encodedId = videoId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? videoId
        let url = try baseURL(host: mac.host, port: mac.port).appendingPathComponent("v1/videos/\(encodedId)/captions")
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, http) = try await execute(req)
        if http.statusCode == 404 { return nil }
        if http.statusCode == 401 { throw MirrorAPIError.unpaired }
        guard (200...299).contains(http.statusCode), data.count <= MirrorConstants.maxCaptionsBytes else {
            return nil
        }
        return data
    }

    public func fetchSecondaryCaptions(mac: PairedMac, token: String, videoId: String) async throws -> Data? {
        let encodedId = videoId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? videoId
        let url = try baseURL(host: mac.host, port: mac.port).appendingPathComponent("v1/videos/\(encodedId)/secondary-captions")
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, http) = try await execute(req)
        if http.statusCode == 404 { return nil }
        if http.statusCode == 401 { throw MirrorAPIError.unpaired }
        guard (200...299).contains(http.statusCode), data.count <= MirrorConstants.maxCaptionsBytes else {
            return nil
        }
        return data
    }

    public func fetchPoster(mac: PairedMac, token: String, videoId: String) async throws -> Data? {
        let encodedId = videoId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? videoId
        let url = try baseURL(host: mac.host, port: mac.port).appendingPathComponent("v1/videos/\(encodedId)/poster")
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, http) = try await execute(req)
        if http.statusCode == 404 { return nil }
        if http.statusCode == 401 { throw MirrorAPIError.unpaired }
        guard (200...299).contains(http.statusCode),
              !data.isEmpty,
              data.count <= MirrorConstants.maxThumbnailBytes else {
            return nil
        }
        return data
    }

    public func fetchThumbnail(urlString: String) async -> Data? {
        let sanitized = MirrorValidation.sanitizeThumbnailUrl(urlString)
        guard !sanitized.isEmpty, let url = URL(string: sanitized) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = "GET"
        guard let (data, http) = try? await execute(req),
              (200...299).contains(http.statusCode),
              !data.isEmpty,
              data.count <= MirrorConstants.maxThumbnailBytes else {
            return nil
        }
        return data
    }

    public func reportStatus(
        mac: PairedMac,
        token: String,
        syncedCount: Int,
        totalCount: Int,
        background: Bool,
        items: [DeviceInventoryItem]? = nil
    ) async {
        guard let base = try? baseURL(host: mac.host, port: mac.port) else { return }
        var req = URLRequest(url: base.appendingPathComponent("v1/device/status"), timeoutInterval: 5)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["syncedCount": syncedCount, "totalCount": totalCount, "background": background]
        if let items {
            body["items"] = items.map { item -> [String: Any] in
                var dict: [String: Any] = [
                    "videoId": item.videoId,
                    "title": item.title,
                    "thumbnailUrl": item.thumbnailUrl,
                    "hasCaptions": item.hasCaptions,
                    "hasSecondaryCaptions": item.hasSecondaryCaptions,
                    "updatedAt": item.updatedAt
                ]
                if let url = item.url { dict["url"] = url }
                if let durationMs = item.durationMs { dict["durationMs"] = durationMs }
                if let label = item.subtitleLabel { dict["subtitleLabel"] = label }
                if let isAuto = item.subtitleIsAuto { dict["subtitleIsAuto"] = isAuto }
                if let secLabel = item.secondarySubtitleLabel { dict["secondarySubtitleLabel"] = secLabel }
                if let secAuto = item.secondarySubtitleIsAuto { dict["secondarySubtitleIsAuto"] = secAuto }
                if let sha = item.captionsSha256 { dict["captionsSha256"] = sha }
                if let secSha = item.secondaryCaptionsSha256 { dict["secondaryCaptionsSha256"] = secSha }
                return dict
            }
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = try? await session.data(for: req)
    }

    public func unpair(mac: PairedMac, token: String) async {
        guard let base = try? baseURL(host: mac.host, port: mac.port) else { return }
        var req = URLRequest(url: base.appendingPathComponent("v1/unpair"), timeoutInterval: 3)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        _ = try? await session.data(for: req)
    }
}
