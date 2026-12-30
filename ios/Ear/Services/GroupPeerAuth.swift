import Darwin
import Foundation
import Security

/// Alias matching the GroupPeerServerDataSource contract and existing RemoteCatalogItem wire model.
public typealias CatalogItem = RemoteCatalogItem

// MARK: - Server-Side HMAC Authentication

public enum GroupPeerAuthError: Error, Equatable, Sendable {
    case missingHeaders
    case invalidTimestamp
    case replayDetected
    case groupMismatch
    case deviceRevoked
    case invalidSignature

    public var errorCode: String {
        switch self {
        case .missingHeaders: return "missing_headers"
        case .invalidTimestamp: return "invalid_timestamp"
        case .replayDetected: return "replay_detected"
        case .groupMismatch: return "group_mismatch"
        case .deviceRevoked: return "revoked"
        case .invalidSignature: return "invalid_signature"
        }
    }
}

public struct GroupPeerSignedHeaders: Equatable, Sendable {
    public let groupId: String
    public let deviceId: String
    public let timestamp: Int64
    public let nonce: String
    public let signature: String

    public init(
        groupId: String,
        deviceId: String,
        timestamp: Int64,
        nonce: String,
        signature: String
    ) {
        self.groupId = groupId
        self.deviceId = deviceId
        self.timestamp = timestamp
        self.nonce = nonce
        self.signature = signature
    }

    public static func parse(from headers: [String: String]) -> Result<GroupPeerSignedHeaders, GroupPeerAuthError> {
        var lowered: [String: String] = [:]
        lowered.reserveCapacity(headers.count)
        for (key, value) in headers {
            lowered[key.lowercased()] = value
        }

        func extract(_ name: String, maxLength: Int) -> String? {
            guard let raw = lowered[name]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty,
                  raw.count <= maxLength else {
                return nil
            }
            return raw
        }

        guard let groupId = extract("x-ear-group-id", maxLength: 128),
              let deviceId = extract("x-ear-device-id", maxLength: 64),
              let tsRaw = extract("x-ear-timestamp", maxLength: 32),
              let nonce = extract("x-ear-nonce", maxLength: 128),
              let signature = extract("x-ear-signature", maxLength: 128) else {
            return .failure(.missingHeaders)
        }

        guard let timestamp = Int64(tsRaw), timestamp >= 0 else {
            return .failure(.invalidTimestamp)
        }

        return .success(
            GroupPeerSignedHeaders(
                groupId: groupId,
                deviceId: deviceId,
                timestamp: timestamp,
                nonce: nonce,
                signature: signature
            )
        )
    }
}

public final class GroupPeerNonceCache: @unchecked Sendable {
    public static let defaultTTLSeconds: Int64 = 300
    public static let defaultMaxEntries: Int = 4096

    private struct Key: Hashable {
        let deviceId: String
        let nonce: String
    }

    private let lock = NSLock()
    private let ttlSeconds: Int64
    private let maxEntries: Int
    private var entries: [Key: Int64] = [:]

    public init(ttlSeconds: Int64 = defaultTTLSeconds, maxEntries: Int = defaultMaxEntries) {
        self.ttlSeconds = max(1, ttlSeconds)
        self.maxEntries = max(1, maxEntries)
    }

    public func clear() {
        lock.lock()
        entries.removeAll()
        lock.unlock()
    }

    public var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return entries.count
    }

    /// Rejects if `(deviceId, nonce)` was already seen within the replay window;
    /// otherwise records it, pruning expired entries and capping total size.
    public func checkAndRecord(
        deviceId: String,
        nonce: String,
        timestamp: Int64,
        now: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> Result<Void, GroupPeerAuthError> {
        lock.lock()
        defer { lock.unlock() }

        entries = entries.filter { _, seenTs in
            let age = now > seenTs ? (now - seenTs) : 0
            return age <= ttlSeconds
        }

        let key = Key(deviceId: deviceId, nonce: nonce)
        if entries[key] != nil {
            return .failure(.replayDetected)
        }

        if entries.count >= maxEntries {
            let evictCount = max(1, maxEntries / 10)
            let oldest = entries.sorted { $0.value < $1.value }.prefix(evictCount)
            for (oldKey, _) in oldest {
                entries.removeValue(forKey: oldKey)
            }
        }

        entries[key] = timestamp
        return .success(())
    }
}

public enum GroupPeerAuth {
    public static let maxTimestampSkewSeconds: Int64 = 300

    public static func constantTimeEqual(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for index in 0..<a.count {
            diff |= a[index] ^ b[index]
        }
        return diff == 0
    }

    public static func verify(
        headers: [String: String],
        method: String,
        path: String,
        body: Data,
        expectedGroupId: String,
        groupSecret: String,
        revocations: [RevokedDevice],
        nonceCache: GroupPeerNonceCache,
        now: Int64 = Int64(Date().timeIntervalSince1970),
        checkReplay: Bool = true
    ) -> Result<GroupPeerSignedHeaders, GroupPeerAuthError> {
        let parsed: GroupPeerSignedHeaders
        switch GroupPeerSignedHeaders.parse(from: headers) {
        case .success(let value):
            parsed = value
        case .failure(let error):
            return .failure(error)
        }

        if !constantTimeEqual(parsed.groupId, expectedGroupId) {
            return .failure(.groupMismatch)
        }

        let skew = now >= parsed.timestamp ? (now - parsed.timestamp) : (parsed.timestamp - now)
        if skew > maxTimestampSkewSeconds {
            return .failure(.invalidTimestamp)
        }

        if revocations.contains(where: { $0.deviceId == parsed.deviceId }) {
            return .failure(.deviceRevoked)
        }

        let canonical = GroupCrypto.canonicalString(
            method: method,
            path: path,
            timestamp: parsed.timestamp,
            nonce: parsed.nonce,
            deviceId: parsed.deviceId,
            body: body
        )
        let expectedSignature = GroupCrypto.hmacSHA256Hex(key: groupSecret, message: canonical)
        if !constantTimeEqual(parsed.signature.lowercased(), expectedSignature) {
            return .failure(.invalidSignature)
        }

        if checkReplay,
           case .failure(let replayError) = nonceCache.checkAndRecord(
            deviceId: parsed.deviceId,
            nonce: parsed.nonce,
            timestamp: parsed.timestamp,
            now: now
        ) {
            return .failure(replayError)
        }

        return .success(parsed)
    }
}

// MARK: - One-Time Invite Code Gate

public struct GroupPeerInviteSession: Equatable, Sendable {
    public let code: String
    public let expiresAt: Int64
    public let joinURL: String
    public let isLocked: Bool
    public let attemptsRemaining: Int

    public init(
        code: String,
        expiresAt: Int64,
        joinURL: String,
        isLocked: Bool,
        attemptsRemaining: Int
    ) {
        self.code = code
        self.expiresAt = expiresAt
        self.joinURL = joinURL
        self.isLocked = isLocked
        self.attemptsRemaining = attemptsRemaining
    }
}

public enum GroupPeerInviteValidationResult: Equatable, Sendable {
    case accepted
    case locked
    case expired
    case invalidCode(attemptsRemaining: Int)
}

public final class GroupPeerInviteGate: @unchecked Sendable {
    public static let defaultTTLSeconds: Int64 = 120
    public static let maxFailedAttempts: Int = 5

    private let lock = NSLock()
    private let ttlSeconds: Int64
    private var activeCode: String?
    private var expiresAt: Int64 = 0
    private var joinURL: String = ""
    private var failedAttempts: Int = 0
    private var isLocked: Bool = false

    public init(ttlSeconds: Int64 = defaultTTLSeconds) {
        self.ttlSeconds = max(1, ttlSeconds)
    }

    public static func generateFourDigitCode() -> String {
        let rangeSize: UInt32 = 9000 // 1000...9999 inclusive
        let limit: UInt32 = (UInt32.max / rangeSize) * rangeSize
        while true {
            let candidate = randomUInt32()
            if candidate < limit {
                let value = 1000 + (candidate % rangeSize)
                return String(value)
            }
        }
    }

    public static func buildJoinURL(
        host: String,
        port: Int,
        code: String,
        deviceName: String,
        groupId: String
    ) -> String {
        var components = URLComponents()
        components.scheme = "ear"
        components.host = "group"
        components.path = "/join"
        components.queryItems = [
            URLQueryItem(name: "v", value: "2"),
            URLQueryItem(name: "host", value: host),
            URLQueryItem(name: "port", value: String(port)),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "name", value: deviceName),
            URLQueryItem(name: "gid", value: groupId)
        ]
        return components.string ?? "ear://group/join?v=2&host=\(host)&port=\(port)&code=\(code)&gid=\(groupId)"
    }

    @discardableResult
    public func open(
        host: String,
        port: Int,
        deviceName: String,
        groupId: String,
        now: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> GroupPeerInviteSession {
        lock.lock()
        defer { lock.unlock() }

        let code = Self.generateFourDigitCode()
        let exp = now + ttlSeconds
        let url = Self.buildJoinURL(
            host: host,
            port: port,
            code: code,
            deviceName: deviceName,
            groupId: groupId
        )
        self.activeCode = code
        self.expiresAt = exp
        self.joinURL = url
        self.failedAttempts = 0
        self.isLocked = false

        return GroupPeerInviteSession(
            code: code,
            expiresAt: exp,
            joinURL: url,
            isLocked: false,
            attemptsRemaining: Self.maxFailedAttempts
        )
    }

    public func close() {
        lock.lock()
        activeCode = nil
        expiresAt = 0
        joinURL = ""
        failedAttempts = 0
        isLocked = false
        lock.unlock()
    }

    public func currentSession(now: Int64 = Int64(Date().timeIntervalSince1970)) -> GroupPeerInviteSession? {
        lock.lock()
        defer { lock.unlock() }

        if isLocked {
            return GroupPeerInviteSession(
                code: activeCode ?? "",
                expiresAt: expiresAt,
                joinURL: joinURL,
                isLocked: true,
                attemptsRemaining: 0
            )
        }
        guard let code = activeCode, now <= expiresAt else {
            return nil
        }
        return GroupPeerInviteSession(
            code: code,
            expiresAt: expiresAt,
            joinURL: joinURL,
            isLocked: false,
            attemptsRemaining: max(0, Self.maxFailedAttempts - failedAttempts)
        )
    }

    public func verifyAndConsume(
        code candidate: String,
        now: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> GroupPeerInviteValidationResult {
        lock.lock()
        defer { lock.unlock() }

        if isLocked {
            return .locked
        }
        guard let expected = activeCode else {
            return .expired
        }
        if now > expiresAt {
            activeCode = nil
            expiresAt = 0
            joinURL = ""
            return .expired
        }

        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        if GroupPeerAuth.constantTimeEqual(trimmed, expected) {
            activeCode = nil
            expiresAt = 0
            joinURL = ""
            failedAttempts = 0
            isLocked = false
            return .accepted
        }

        failedAttempts += 1
        if failedAttempts >= Self.maxFailedAttempts {
            isLocked = true
            activeCode = nil
            return .locked
        }
        return .invalidCode(attemptsRemaining: Self.maxFailedAttempts - failedAttempts)
    }

    private static func randomUInt32() -> UInt32 {
        var value: UInt32 = 0
        let status = withUnsafeMutableBytes(of: &value) { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        if status == errSecSuccess {
            return value
        }
        var rng = SystemRandomNumberGenerator()
        return UInt32.random(in: 0...UInt32.max, using: &rng)
    }
}

// MARK: - Local IPv4 Discovery

public enum GroupPeerNetworkHelper {
    public static func detectLocalIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var candidates: [(rank: Int, ip: String)] = []
        var pointer: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = pointer {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0 && (flags & IFF_RUNNING) != 0 && (flags & IFF_LOOPBACK) == 0
            if isUp, let sa = current.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: current.pointee.ifa_name)
                var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                if inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil {
                    let ip = String(cString: buffer)
                    if let rank = interfaceRank(name: name, ip: ip) {
                        candidates.append((rank: rank, ip: ip))
                    }
                }
            }
            pointer = current.pointee.ifa_next
        }

        return candidates.min(by: { $0.rank < $1.rank })?.ip
    }

    static func isRFC1918PrivateIPv4(_ ip: String) -> Bool {
        let parts = ip.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        if parts[0] == 10 { return true }
        if parts[0] == 172 && (16...31).contains(parts[1]) { return true }
        if parts[0] == 192 && parts[1] == 168 { return true }
        return false
    }

    static func interfaceRank(name: String, ip: String) -> Int? {
        if ip.hasPrefix("127.") || ip.hasPrefix("169.254.") || ip == "0.0.0.0" {
            return nil
        }
        let isPrivate = isRFC1918PrivateIPv4(ip)
        if name == "en0" {
            return isPrivate ? 0 : 1
        }
        if name.hasPrefix("bridge") {
            return isPrivate ? 2 : 4
        }
        if name.hasPrefix("en") {
            return isPrivate ? 3 : 5
        }
        if name.hasPrefix("pdp_ip") {
            return nil
        }
        return isPrivate ? 6 : 7
    }
}
