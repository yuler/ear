import Foundation

// Group v2 wire DTOs and monotonic merge helpers live in GroupWireModels.swift.

public enum DeviceRole: String, Codable, Equatable, Hashable, Sendable {
    case hub
    case mobile
}

public enum EndpointKind: String, Codable, Equatable, Hashable, Sendable {
    case bonjour
    case lan
    case tailscale
    case manual

    public var priorityRank: Int {
        switch self {
        case .bonjour: return 0
        case .lan: return 1
        case .tailscale: return 2
        case .manual: return 3
        }
    }
}

public struct DeviceEndpoint: Codable, Equatable, Hashable, Sendable {
    public let kind: EndpointKind
    public let scheme: String
    public let host: String
    public let port: Int
    public let label: String?

    public init(
        kind: EndpointKind,
        scheme: String = "http",
        host: String,
        port: Int,
        label: String? = nil
    ) {
        self.kind = kind
        self.scheme = scheme.lowercased() == "https" ? "https" : "http"
        self.host = host
        self.port = port
        self.label = label
    }

    private enum CodingKeys: String, CodingKey {
        case kind, scheme, host, port, label
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.kind = try c.decodeIfPresent(EndpointKind.self, forKey: .kind) ?? .lan
        let rawScheme = (try c.decodeIfPresent(String.self, forKey: .scheme) ?? "http").lowercased()
        self.scheme = rawScheme == "https" ? "https" : "http"
        self.host = try c.decode(String.self, forKey: .host)
        self.port = try c.decode(Int.self, forKey: .port)
        self.label = try c.decodeIfPresent(String.self, forKey: .label)
    }

    public var priorityRank: Int { kind.priorityRank }

    public var routeKey: String {
        "\(scheme.lowercased())://\(host.lowercased()):\(port)"
    }

    public var baseURL: URL? {
        guard (scheme == "http" || scheme == "https"),
              MirrorValidation.isValidLanHost(host),
              port > 0, port <= 65535 else {
            return nil
        }
        return URL(string: "\(scheme)://\(host):\(port)")
    }

    public func url(path: String) -> URL? {
        guard baseURL != nil else { return nil }
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        return URL(string: "\(scheme)://\(host):\(port)\(normalizedPath)")
    }
}

public struct GroupMember: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var role: DeviceRole
    public var endpoints: [DeviceEndpoint]
    public var joinedAt: Int64
    public var lastSeenAt: Int64
    public var syncedCount: Int
    public var totalCount: Int
    public var background: Bool
    public var online: Bool
    public var inventory: [DeviceInventoryItem]?
    public var inventoryUpdatedAt: Int64?

    public init(
        id: String,
        name: String,
        role: DeviceRole,
        endpoints: [DeviceEndpoint] = [],
        joinedAt: Int64 = 0,
        lastSeenAt: Int64 = 0,
        syncedCount: Int = 0,
        totalCount: Int = 0,
        background: Bool = false,
        online: Bool = false,
        inventory: [DeviceInventoryItem]? = nil,
        inventoryUpdatedAt: Int64? = nil
    ) {
        self.id = id
        self.name = name
        self.role = role
        self.endpoints = endpoints
        self.joinedAt = joinedAt
        self.lastSeenAt = lastSeenAt
        self.syncedCount = syncedCount
        self.totalCount = totalCount
        self.background = background
        self.online = online
        self.inventory = inventory
        self.inventoryUpdatedAt = inventoryUpdatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, role, endpoints, joinedAt, lastSeenAt
        case syncedCount, totalCount, background, online
        case inventory, inventoryUpdatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? id
        self.role = try c.decodeIfPresent(DeviceRole.self, forKey: .role) ?? .hub
        self.endpoints = try c.decodeIfPresent([DeviceEndpoint].self, forKey: .endpoints) ?? []
        self.joinedAt = try c.decodeIfPresent(Int64.self, forKey: .joinedAt) ?? 0
        self.lastSeenAt = try c.decodeIfPresent(Int64.self, forKey: .lastSeenAt) ?? 0
        self.syncedCount = try c.decodeIfPresent(Int.self, forKey: .syncedCount) ?? 0
        self.totalCount = try c.decodeIfPresent(Int.self, forKey: .totalCount) ?? 0
        self.background = try c.decodeIfPresent(Bool.self, forKey: .background) ?? false
        self.online = try c.decodeIfPresent(Bool.self, forKey: .online) ?? false
        self.inventory = try c.decodeIfPresent([DeviceInventoryItem].self, forKey: .inventory)
        self.inventoryUpdatedAt = try c.decodeIfPresent(Int64.self, forKey: .inventoryUpdatedAt)
    }
}

public struct RevokedDevice: Codable, Equatable, Identifiable, Sendable {
    public let deviceId: String
    public let revokedAt: Int64
    public let revokedBy: String
    public let version: Int

    public var id: String { deviceId }

    public init(deviceId: String, revokedAt: Int64, revokedBy: String, version: Int) {
        self.deviceId = deviceId
        self.revokedAt = revokedAt
        self.revokedBy = revokedBy
        self.version = version
    }
}

public struct GroupIdentity: Codable, Equatable, Sendable {
    public let groupId: String
    public var groupName: String
    public var keyVersion: Int
    public let selfDeviceId: String
    public var selfDeviceName: String
    public let selfRole: DeviceRole
    public var members: [GroupMember]
    public var revocations: [RevokedDevice]
    public var manualEndpoints: [DeviceEndpoint]

    public init(
        groupId: String,
        groupName: String,
        keyVersion: Int = 1,
        selfDeviceId: String,
        selfDeviceName: String,
        selfRole: DeviceRole = .mobile,
        members: [GroupMember] = [],
        revocations: [RevokedDevice] = [],
        manualEndpoints: [DeviceEndpoint] = []
    ) {
        self.groupId = groupId
        self.groupName = groupName
        self.keyVersion = keyVersion
        self.selfDeviceId = selfDeviceId
        self.selfDeviceName = selfDeviceName
        self.selfRole = selfRole
        self.members = members
        self.revocations = revocations
        self.manualEndpoints = manualEndpoints
    }

    private enum CodingKeys: String, CodingKey {
        case groupId, groupName, keyVersion, selfDeviceId, selfDeviceName
        case selfRole, members, revocations, manualEndpoints
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.groupId = try c.decode(String.self, forKey: .groupId)
        self.groupName = try c.decodeIfPresent(String.self, forKey: .groupName) ?? groupId
        self.keyVersion = try c.decodeIfPresent(Int.self, forKey: .keyVersion) ?? 1
        self.selfDeviceId = try c.decode(String.self, forKey: .selfDeviceId)
        self.selfDeviceName = try c.decodeIfPresent(String.self, forKey: .selfDeviceName) ?? "iPhone"
        self.selfRole = try c.decodeIfPresent(DeviceRole.self, forKey: .selfRole) ?? .mobile
        self.members = try c.decodeIfPresent([GroupMember].self, forKey: .members) ?? []
        self.revocations = try c.decodeIfPresent([RevokedDevice].self, forKey: .revocations) ?? []
        self.manualEndpoints = try c.decodeIfPresent([DeviceEndpoint].self, forKey: .manualEndpoints) ?? []
    }
}

public struct GroupAuthContext: Equatable, Sendable {
    public let groupId: String
    public let deviceId: String
    public let groupSecret: String

    public init(groupId: String, deviceId: String, groupSecret: String) {
        self.groupId = groupId
        self.deviceId = deviceId
        self.groupSecret = groupSecret
    }
}
