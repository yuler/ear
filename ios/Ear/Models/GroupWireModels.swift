import Foundation

// MARK: - Group v2 Wire DTOs

public struct GroupJoinRequest: Codable, Equatable, Sendable {
    public let code: String
    public let deviceId: String?
    public let deviceName: String
    public let role: DeviceRole
    public let endpoints: [DeviceEndpoint]

    public init(
        code: String,
        deviceId: String? = nil,
        deviceName: String,
        role: DeviceRole = .mobile,
        endpoints: [DeviceEndpoint] = []
    ) {
        self.code = code
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.role = role
        self.endpoints = endpoints
    }
}

public struct GroupJoinResponse: Codable, Equatable, Sendable {
    public let groupId: String
    public let groupName: String
    public let groupSecret: String
    public let keyVersion: Int
    public let deviceId: String
    public let hostDevice: GroupMember
    public let members: [GroupMember]
    public let revocations: [RevokedDevice]

    public init(
        groupId: String,
        groupName: String,
        groupSecret: String,
        keyVersion: Int = 1,
        deviceId: String,
        hostDevice: GroupMember,
        members: [GroupMember] = [],
        revocations: [RevokedDevice] = []
    ) {
        self.groupId = groupId
        self.groupName = groupName
        self.groupSecret = groupSecret
        self.keyVersion = keyVersion
        self.deviceId = deviceId
        self.hostDevice = hostDevice
        self.members = members
        self.revocations = revocations
    }

    private enum CodingKeys: String, CodingKey {
        case groupId, groupName, groupSecret, keyVersion, deviceId
        case hostDevice, members, revocations
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.groupId = try c.decode(String.self, forKey: .groupId)
        self.groupName = try c.decodeIfPresent(String.self, forKey: .groupName) ?? groupId
        self.groupSecret = try c.decode(String.self, forKey: .groupSecret)
        self.keyVersion = try c.decodeIfPresent(Int.self, forKey: .keyVersion) ?? 1
        self.deviceId = try c.decode(String.self, forKey: .deviceId)
        self.hostDevice = try c.decode(GroupMember.self, forKey: .hostDevice)
        self.members = try c.decodeIfPresent([GroupMember].self, forKey: .members) ?? []
        self.revocations = try c.decodeIfPresent([RevokedDevice].self, forKey: .revocations) ?? []
    }
}

public struct GroupSyncRequest: Codable, Equatable, Sendable {
    public let deviceName: String
    public let role: DeviceRole
    public let endpoints: [DeviceEndpoint]
    public let syncedCount: Int
    public let totalCount: Int
    public let background: Bool
    public let inventory: [DeviceInventoryItem]?
    public let members: [GroupMember]?
    public let revocations: [RevokedDevice]?
    public let nowPlaying: NowPlayingPresence?
    public let clearNowPlaying: Bool?

    public init(
        deviceName: String,
        role: DeviceRole = .mobile,
        endpoints: [DeviceEndpoint] = [],
        syncedCount: Int,
        totalCount: Int,
        background: Bool,
        inventory: [DeviceInventoryItem]? = nil,
        members: [GroupMember]? = nil,
        revocations: [RevokedDevice]? = nil,
        nowPlaying: NowPlayingPresence? = nil,
        clearNowPlaying: Bool? = nil
    ) {
        self.deviceName = deviceName
        self.role = role
        self.endpoints = endpoints
        self.syncedCount = syncedCount
        self.totalCount = totalCount
        self.background = background
        self.inventory = inventory
        self.members = members
        self.revocations = revocations
        self.nowPlaying = nowPlaying
        self.clearNowPlaying = clearNowPlaying
    }
}

public struct GroupSyncResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let groupId: String
    public let groupName: String
    public let keyVersion: Int
    public let hostDevice: GroupMember?
    public let members: [GroupMember]
    public let revocations: [RevokedDevice]
    public let libraryCount: Int
    public let activeSessions: [NowPlayingPresence]?

    public init(
        ok: Bool = true,
        groupId: String,
        groupName: String,
        keyVersion: Int = 1,
        hostDevice: GroupMember? = nil,
        members: [GroupMember] = [],
        revocations: [RevokedDevice] = [],
        libraryCount: Int = 0,
        activeSessions: [NowPlayingPresence]? = nil
    ) {
        self.ok = ok
        self.groupId = groupId
        self.groupName = groupName
        self.keyVersion = keyVersion
        self.hostDevice = hostDevice
        self.members = members
        self.revocations = revocations
        self.libraryCount = libraryCount
        self.activeSessions = activeSessions
    }

    private enum CodingKeys: String, CodingKey {
        case ok, groupId, groupName, keyVersion, hostDevice, members, revocations, libraryCount, activeSessions
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.ok = try c.decodeIfPresent(Bool.self, forKey: .ok) ?? true
        self.groupId = try c.decode(String.self, forKey: .groupId)
        self.groupName = try c.decodeIfPresent(String.self, forKey: .groupName) ?? ""
        self.keyVersion = try c.decodeIfPresent(Int.self, forKey: .keyVersion) ?? 1
        self.hostDevice = try c.decodeIfPresent(GroupMember.self, forKey: .hostDevice)
        self.members = try c.decodeIfPresent([GroupMember].self, forKey: .members) ?? []
        self.revocations = try c.decodeIfPresent([RevokedDevice].self, forKey: .revocations) ?? []
        self.libraryCount = try c.decodeIfPresent(Int.self, forKey: .libraryCount) ?? 0
        self.activeSessions = try c.decodeIfPresent([NowPlayingPresence].self, forKey: .activeSessions)
    }
}

public struct GroupRevokeRequest: Codable, Equatable, Sendable {
    public let targetDeviceId: String

    public init(targetDeviceId: String) {
        self.targetDeviceId = targetDeviceId
    }
}

public struct GroupRevokeResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let revocations: [RevokedDevice]

    public init(ok: Bool = true, revocations: [RevokedDevice] = []) {
        self.ok = ok
        self.revocations = revocations
    }
}

public struct GroupDeleteVideoResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let videoId: String
    public let deleted: Bool

    public init(ok: Bool = true, videoId: String, deleted: Bool) {
        self.ok = ok
        self.videoId = videoId
        self.deleted = deleted
    }
}

public struct GroupLibraryResponse: Equatable, Sendable {
    public let groupId: String
    public let deviceId: String
    public let deviceName: String
    public let items: [RemoteCatalogItem]
    public let captionUpdates: [RemoteCaptionUpdate]

    public init(
        groupId: String,
        deviceId: String,
        deviceName: String,
        items: [RemoteCatalogItem],
        captionUpdates: [RemoteCaptionUpdate] = []
    ) {
        self.groupId = groupId
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.items = items
        self.captionUpdates = captionUpdates
    }
}

public struct GroupJoinPayload: Equatable, Sendable {
    public let endpoints: [DeviceEndpoint]
    public let code: String
    public let serverName: String?
    public let groupId: String?

    public init(
        endpoints: [DeviceEndpoint],
        code: String,
        serverName: String? = nil,
        groupId: String? = nil
    ) {
        self.endpoints = endpoints
        self.code = code
        self.serverName = serverName
        self.groupId = groupId
    }

    public var primaryEndpoint: DeviceEndpoint? { endpoints.first }
}

public enum IncomingDeepLink: Equatable, Sendable {
    case pair(PairPayload)
    case groupJoin(GroupJoinPayload)
}

// MARK: - Monotonic Roster & Revocation Merge

public enum GroupStateMerge {
    public static func mergeRevocations(
        _ local: [RevokedDevice],
        _ remote: [RevokedDevice]
    ) -> [RevokedDevice] {
        var byId: [String: RevokedDevice] = [:]
        for entry in local + remote {
            if let existing = byId[entry.deviceId] {
                if entry.version > existing.version ||
                    (entry.version == existing.version && entry.revokedAt > existing.revokedAt) {
                    byId[entry.deviceId] = entry
                }
            } else {
                byId[entry.deviceId] = entry
            }
        }
        return byId.values.sorted {
            if $0.revokedAt != $1.revokedAt { return $0.revokedAt < $1.revokedAt }
            return $0.deviceId < $1.deviceId
        }
    }

    public static func mergeMembers(
        _ local: [GroupMember],
        _ remote: [GroupMember],
        revocations: [RevokedDevice]
    ) -> [GroupMember] {
        let revokedIds = Set(revocations.map(\.deviceId))
        var byId: [String: GroupMember] = [:]

        for member in local where !revokedIds.contains(member.id) {
            byId[member.id] = member
        }
        for incoming in remote where !revokedIds.contains(incoming.id) {
            if let existing = byId[incoming.id] {
                byId[incoming.id] = mergeSingleMember(existing: existing, incoming: incoming)
            } else {
                byId[incoming.id] = incoming
            }
        }

        return byId.values.sorted { lhs, rhs in
            if lhs.role != rhs.role {
                return lhs.role == .hub
            }
            if lhs.joinedAt != rhs.joinedAt {
                return lhs.joinedAt < rhs.joinedAt
            }
            return lhs.id < rhs.id
        }
    }

    private static func mergeSingleMember(existing: GroupMember, incoming: GroupMember) -> GroupMember {
        let preferIncoming = incoming.lastSeenAt >= existing.lastSeenAt
        let primary = preferIncoming ? incoming : existing
        let secondary = preferIncoming ? existing : incoming

        let mergedEndpoints = mergeEndpoints(primary.endpoints, secondary.endpoints)
        let inventory: [DeviceInventoryItem]?
        let inventoryUpdatedAt: Int64?
        let incInvAt = incoming.inventoryUpdatedAt ?? -1
        let extInvAt = existing.inventoryUpdatedAt ?? -1
        if incInvAt >= extInvAt && incoming.inventory != nil {
            inventory = incoming.inventory
            inventoryUpdatedAt = incoming.inventoryUpdatedAt
        } else if existing.inventory != nil {
            inventory = existing.inventory
            inventoryUpdatedAt = existing.inventoryUpdatedAt
        } else {
            inventory = primary.inventory ?? secondary.inventory
            inventoryUpdatedAt = primary.inventoryUpdatedAt ?? secondary.inventoryUpdatedAt
        }

        return GroupMember(
            id: primary.id,
            name: primary.name.isEmpty ? secondary.name : primary.name,
            role: primary.role,
            endpoints: mergedEndpoints,
            joinedAt: minPositive(existing.joinedAt, incoming.joinedAt),
            lastSeenAt: max(existing.lastSeenAt, incoming.lastSeenAt),
            syncedCount: primary.syncedCount,
            totalCount: primary.totalCount,
            background: primary.background,
            online: primary.online,
            inventory: inventory,
            inventoryUpdatedAt: inventoryUpdatedAt
        )
    }

    public static func mergeEndpoints(
        _ primary: [DeviceEndpoint],
        _ secondary: [DeviceEndpoint]
    ) -> [DeviceEndpoint] {
        var bestByKey: [String: DeviceEndpoint] = [:]
        var order: [String] = []
        for ep in primary + secondary {
            let key = ep.routeKey
            if let existing = bestByKey[key] {
                if ep.priorityRank < existing.priorityRank {
                    bestByKey[key] = ep
                }
            } else {
                bestByKey[key] = ep
                order.append(key)
            }
        }
        return order.compactMap { bestByKey[$0] }
            .sorted { $0.priorityRank < $1.priorityRank }
    }

    private static func minPositive(_ a: Int64, _ b: Int64) -> Int64 {
        if a > 0 && b > 0 { return min(a, b) }
        return max(a, b)
    }
}
