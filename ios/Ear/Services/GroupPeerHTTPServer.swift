import Foundation
import Network
import OSLog

// Route handlers live in GroupPeerHTTPServer+Routes.swift.

// MARK: - HTTP Request / Response Value Types

public struct GroupPeerHTTPRequest: Equatable, Sendable {
    public let method: String
    public let path: String
    public let headers: [String: String]
    public let body: Data

    public init(
        method: String,
        path: String,
        headers: [String: String] = [:],
        body: Data = Data()
    ) {
        self.method = method
        self.path = path
        self.headers = headers
        self.body = body
    }

    public var pathWithoutQuery: String {
        let split = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let clean = split.first.map(String.init) ?? "/"
        return clean.isEmpty ? "/" : clean
    }

    public func headerValue(_ name: String) -> String? {
        let target = name.lowercased()
        for (key, value) in headers where key.lowercased() == target {
            return value
        }
        return nil
    }
}

public enum GroupPeerHTTPResponseBody: Equatable, Sendable {
    case data(Data)
    case fileRange(fileURL: URL, offset: Int64, length: Int64)
}

public struct GroupPeerHTTPResponse: Equatable, Sendable {
    public let statusCode: Int
    public let reasonPhrase: String
    public let headers: [String: String]
    public let body: GroupPeerHTTPResponseBody

    public init(
        statusCode: Int,
        reasonPhrase: String,
        headers: [String: String] = [:],
        body: GroupPeerHTTPResponseBody = .data(Data())
    ) {
        self.statusCode = statusCode
        self.reasonPhrase = reasonPhrase
        self.headers = headers
        self.body = body
    }

    public func headerValue(_ name: String) -> String? {
        let target = name.lowercased()
        for (key, value) in headers where key.lowercased() == target {
            return value
        }
        return nil
    }

    public var bodyData: Data? {
        switch body {
        case .data(let data):
            return data
        case .fileRange(let fileURL, let offset, let length):
            guard length >= 0 else { return nil }
            if length == 0 { return Data() }
            guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
            defer { try? handle.close() }
            do {
                try handle.seek(toOffset: UInt64(offset))
                return try handle.read(upToCount: Int(length)) ?? Data()
            } catch {
                return nil
            }
        }
    }

    public static func jsonError(
        status: Int,
        reason: String,
        code: String,
        extra: [String: Any] = [:]
    ) -> GroupPeerHTTPResponse {
        var payload: [String: Any] = ["error": code]
        for (k, v) in extra { payload[k] = v }
        return jsonObject(status: status, reason: reason, object: payload)
    }

    public static func jsonObject(
        status: Int = 200,
        reason: String = "OK",
        headers: [String: String] = [:],
        object: Any
    ) -> GroupPeerHTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
        var merged = headers
        merged["Content-Type"] = "application/json; charset=utf-8"
        return GroupPeerHTTPResponse(statusCode: status, reasonPhrase: reason, headers: merged, body: .data(data))
    }

    public static func jsonEncodable<T: Encodable>(
        status: Int = 200,
        reason: String = "OK",
        headers: [String: String] = [:],
        value: T
    ) -> GroupPeerHTTPResponse {
        let data = (try? JSONEncoder().encode(value)) ?? Data("{}".utf8)
        var merged = headers
        merged["Content-Type"] = "application/json; charset=utf-8"
        return GroupPeerHTTPResponse(statusCode: status, reasonPhrase: reason, headers: merged, body: .data(data))
    }
}

// MARK: - DataSource Protocol

@MainActor
public protocol GroupPeerServerDataSource: AnyObject {
    var currentGroupIdentity: GroupIdentity? { get }
    var currentGroupSecret: String? { get }
    var currentNowPlaying: NowPlayingPresence? { get }
    var currentActiveSessions: [NowPlayingPresence] { get }
    func readyCatalogItems() -> [CatalogItem]
    func mediaFileInfo(videoId: String) -> (fileURL: URL, contentSha256: String?, mimeType: String)?
    func captionsFileURL(videoId: String, secondary: Bool) -> URL?
    func posterFileURL(videoId: String) -> URL?
    func handleIncomingGroupJoin(deviceId: String, deviceName: String, role: DeviceRole, endpoints: [DeviceEndpoint]) -> GroupJoinResponse?
    func handleIncomingGroupSync(callerDeviceId: String, request: GroupSyncRequest) -> GroupSyncResponse?
    func handleIncomingStudySync(request: StudySyncRequest) -> StudySyncResponse
}

// MARK: - Peer HTTP Server

@MainActor
public final class GroupPeerHTTPServer {
    static let logger = Logger(subsystem: "dev.yuler.ear", category: "group.peer.http")
    static let maxHeaderBytes: Int = 32 * 1024
    static let maxBodyBytes: Int = 2 * 1024 * 1024
    static let streamChunkBytes: Int = 262_144

    public private(set) var isRunning: Bool = false
    public private(set) var boundPort: Int?
    public private(set) var lanHost: String?
    public internal(set) var inviteSession: GroupPeerInviteSession?

    public var currentEndpoint: DeviceEndpoint? {
        guard isRunning, let host = lanHost, let port = boundPort, port > 0 else {
            return nil
        }
        return DeviceEndpoint(
            kind: .lan,
            scheme: "http",
            host: host,
            port: port,
            label: advertisedDeviceName ?? "LAN"
        )
    }

    weak var dataSource: GroupPeerServerDataSource?
    let nonceCache = GroupPeerNonceCache()
    let inviteGate = GroupPeerInviteGate()

    private let bridge = PeerNetworkBridge()
    private var advertisedDeviceName: String?
    private var sessionToken = UUID()

    public init(dataSource: GroupPeerServerDataSource) {
        self.dataSource = dataSource
    }

    public func start(groupId: String, deviceId: String, deviceName: String) {
        stop()

        let token = UUID()
        self.sessionToken = token
        self.advertisedDeviceName = deviceName

        bridge.start(
            groupId: groupId,
            deviceId: deviceId,
            deviceName: deviceName,
            onReady: { [weak self] port, host in
                Task { @MainActor [weak self] in
                    guard let self, self.sessionToken == token else { return }
                    self.boundPort = port
                    self.lanHost = host
                    self.isRunning = port > 0
                    Self.logger.info("GroupPeerHTTPServer ready on \(host ?? "unknown", privacy: .public):\(port)")
                }
            },
            onStopped: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.sessionToken == token else { return }
                    self.isRunning = false
                    self.boundPort = nil
                }
            },
            onRequest: { [weak self] request, reply in
                Task { @MainActor [weak self] in
                    guard let self, self.sessionToken == token else {
                        reply(GroupPeerHTTPResponse.jsonError(status: 503, reason: "Service Unavailable", code: "stopped"))
                        return
                    }
                    reply(self.routeRequest(request))
                }
            }
        )
    }

    public func stop() {
        sessionToken = UUID()
        bridge.stop()
        inviteGate.close()
        nonceCache.clear()
        inviteSession = nil
        boundPort = nil
        lanHost = nil
        advertisedDeviceName = nil
        isRunning = false
    }

    public func openInvite() -> GroupPeerInviteSession? {
        guard isRunning,
              let port = boundPort, port > 0,
              let identity = dataSource?.currentGroupIdentity else {
            return nil
        }
        let resolvedHost = lanHost ?? GroupPeerNetworkHelper.detectLocalIPv4()
        guard let host = resolvedHost, !host.isEmpty else {
            return nil
        }
        lanHost = host
        let session = inviteGate.open(
            host: host,
            port: port,
            deviceName: identity.selfDeviceName,
            groupId: identity.groupId
        )
        inviteSession = session
        return session
    }

    public func closeInvite() {
        inviteGate.close()
        inviteSession = nil
    }

    // MARK: - HTTP Wire Parser

    enum HTTPParseStatus {
        case incomplete
        case complete(GroupPeerHTTPRequest)
        case error(GroupPeerHTTPResponse)
    }

    nonisolated static func tryParseHTTPRequest(from buffer: Data) -> HTTPParseStatus {
        guard let boundary = findHeaderBoundary(in: buffer) else {
            if buffer.count > maxHeaderBytes {
                return .error(GroupPeerHTTPResponse.jsonError(
                    status: 431,
                    reason: "Request Header Fields Too Large",
                    code: "header_too_large"
                ))
            }
            return .incomplete
        }

        if boundary.headerEnd > maxHeaderBytes {
            return .error(GroupPeerHTTPResponse.jsonError(
                status: 431,
                reason: "Request Header Fields Too Large",
                code: "header_too_large"
            ))
        }

        let headerData = buffer.subdata(in: 0..<boundary.headerEnd)
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            return .error(GroupPeerHTTPResponse.jsonError(status: 400, reason: "Bad Request", code: "invalid_utf8"))
        }

        let lines = headerText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        guard let requestLine = lines.first, !requestLine.isEmpty else {
            return .error(GroupPeerHTTPResponse.jsonError(status: 400, reason: "Bad Request", code: "empty_request"))
        }

        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else {
            return .error(GroupPeerHTTPResponse.jsonError(status: 400, reason: "Bad Request", code: "malformed_request_line"))
        }
        let method = String(parts[0]).uppercased()
        let path = String(parts[1])

        var headers: [String: String] = [:]
        for line in lines.dropFirst() where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if !key.isEmpty { headers[key] = value }
        }

        var contentLength = 0
        if let rawLength = headers["content-length"] {
            guard let parsedLength = Int(rawLength), parsedLength >= 0 else {
                return .error(GroupPeerHTTPResponse.jsonError(status: 400, reason: "Bad Request", code: "invalid_content_length"))
            }
            if parsedLength > maxBodyBytes {
                return .error(GroupPeerHTTPResponse.jsonError(status: 413, reason: "Payload Too Large", code: "body_too_large"))
            }
            contentLength = parsedLength
        }

        if buffer.count - boundary.bodyStart < contentLength {
            return .incomplete
        }

        let body = contentLength == 0
            ? Data()
            : buffer.subdata(in: boundary.bodyStart..<(boundary.bodyStart + contentLength))
        return .complete(GroupPeerHTTPRequest(method: method, path: path, headers: headers, body: body))
    }

    private nonisolated static func findHeaderBoundary(in data: Data) -> (headerEnd: Int, bodyStart: Int)? {
        if let crlf = data.range(of: Data([0x0D, 0x0A, 0x0D, 0x0A])) {
            return (crlf.lowerBound, crlf.upperBound)
        }
        if let lf = data.range(of: Data([0x0A, 0x0A])) {
            return (lf.lowerBound, lf.upperBound)
        }
        return nil
    }
}

// MARK: - Queue-Confined NWListener / NWConnection Bridge

private final class PeerNetworkBridge: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.yuler.ear.group.peer.http", qos: .userInitiated)
    private var listener: NWListener?
    private var activeConnections: [ObjectIdentifier: NWConnection] = [:]

    func start(
        groupId: String,
        deviceId: String,
        deviceName: String,
        onReady: @escaping @Sendable (Int, String?) -> Void,
        onStopped: @escaping @Sendable () -> Void,
        onRequest: @escaping @Sendable (GroupPeerHTTPRequest, @escaping @Sendable (GroupPeerHTTPResponse) -> Void) -> Void
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopLocked()

            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            params.includePeerToPeer = true
            guard let newListener = try? NWListener(using: params, on: .any) else {
                onStopped()
                return
            }

            let txtRecord = NWTXTRecord([
                "v": "2",
                "gid": groupId,
                "did": deviceId,
                "role": "mobile",
                "name": String(deviceName.prefix(24))
            ])
            newListener.service = NWListener.Service(
                name: deviceName,
                type: "_ear._tcp",
                txtRecord: txtRecord
            )
            self.listener = newListener

            newListener.stateUpdateHandler = { [weak self, weak newListener] state in
                guard let self, self.listener === newListener else { return }
                switch state {
                case .ready:
                    let port = newListener?.port.map { Int($0.rawValue) } ?? 0
                    let host = GroupPeerNetworkHelper.detectLocalIPv4()
                    onReady(port, host)
                case .failed, .cancelled:
                    onStopped()
                default:
                    break
                }
            }

            newListener.newConnectionHandler = { [weak self] conn in
                self?.acceptLocked(conn, onRequest: onRequest)
            }
            newListener.start(queue: self.queue)
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.stopLocked()
        }
    }

    private func stopLocked() {
        listener?.cancel()
        listener = nil
        for conn in activeConnections.values {
            conn.cancel()
        }
        activeConnections.removeAll()
    }

    private func acceptLocked(
        _ conn: NWConnection,
        onRequest: @escaping @Sendable (GroupPeerHTTPRequest, @escaping @Sendable (GroupPeerHTTPResponse) -> Void) -> Void
    ) {
        let key = ObjectIdentifier(conn)
        activeConnections[key] = conn
        conn.stateUpdateHandler = { [weak self] state in
            if case .cancelled = state {
                self?.activeConnections.removeValue(forKey: key)
            } else if case .failed = state {
                self?.activeConnections.removeValue(forKey: key)
            }
        }
        conn.start(queue: queue)
        receiveLocked(on: conn, buffer: Data(), onRequest: onRequest)
    }

    private func receiveLocked(
        on conn: NWConnection,
        buffer: Data,
        onRequest: @escaping @Sendable (GroupPeerHTTPRequest, @escaping @Sendable (GroupPeerHTTPResponse) -> Void) -> Void
    ) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self, error == nil else {
                conn.cancel()
                return
            }
            var accumulated = buffer
            if let data, !data.isEmpty { accumulated.append(data) }

            switch GroupPeerHTTPServer.tryParseHTTPRequest(from: accumulated) {
            case .incomplete:
                if isComplete || accumulated.count > GroupPeerHTTPServer.maxHeaderBytes + GroupPeerHTTPServer.maxBodyBytes {
                    Self.send(
                        GroupPeerHTTPResponse.jsonError(status: 400, reason: "Bad Request", code: "bad_request"),
                        on: conn
                    )
                } else {
                    self.receiveLocked(on: conn, buffer: accumulated, onRequest: onRequest)
                }
            case .error(let response):
                Self.send(response, on: conn)
            case .complete(let request):
                let queue = self.queue
                onRequest(request) { response in
                    queue.async {
                        Self.send(response, on: conn)
                    }
                }
            }
        }
    }

    private static func send(_ response: GroupPeerHTTPResponse, on conn: NWConnection) {
        let bodyLength: Int64
        switch response.body {
        case .data(let data): bodyLength = Int64(data.count)
        case .fileRange(_, _, let length): bodyLength = max(0, length)
        }

        var head = "HTTP/1.1 \(response.statusCode) \(response.reasonPhrase)\r\n"
        var hasContentLength = false
        for (key, value) in response.headers.sorted(by: { $0.key < $1.key }) {
            let lower = key.lowercased()
            if lower == "connection" { continue }
            if lower == "content-length" { hasContentLength = true }
            head += "\(key): \(value)\r\n"
        }
        if !hasContentLength {
            head += "Content-Length: \(bodyLength)\r\n"
        }
        head += "Connection: close\r\n\r\n"
        let headerData = Data(head.utf8)

        switch response.body {
        case .data(let data):
            var payload = headerData
            payload.append(data)
            conn.send(content: payload, completion: .contentProcessed { _ in conn.cancel() })
        case .fileRange(let fileURL, let offset, let length):
            if length <= 0 {
                conn.send(content: headerData, completion: .contentProcessed { _ in conn.cancel() })
                return
            }
            conn.send(content: headerData, completion: .contentProcessed { sendErr in
                guard sendErr == nil, let handle = try? FileHandle(forReadingFrom: fileURL) else {
                    conn.cancel()
                    return
                }
                do {
                    try handle.seek(toOffset: UInt64(offset))
                } catch {
                    try? handle.close()
                    conn.cancel()
                    return
                }
                streamChunk(conn: conn, handle: handle, remaining: length)
            })
        }
    }

    private static func streamChunk(conn: NWConnection, handle: FileHandle, remaining: Int64) {
        if remaining <= 0 {
            try? handle.close()
            conn.cancel()
            return
        }
        let chunkSize = Int(min(Int64(GroupPeerHTTPServer.streamChunkBytes), remaining))
        let data = (try? handle.read(upToCount: chunkSize)) ?? Data()
        if data.isEmpty {
            try? handle.close()
            conn.cancel()
            return
        }
        conn.send(content: data, completion: .contentProcessed { err in
            if err != nil {
                try? handle.close()
                conn.cancel()
                return
            }
            streamChunk(conn: conn, handle: handle, remaining: remaining - Int64(data.count))
        })
    }
}
