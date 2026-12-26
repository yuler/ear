// Field-level CRDT merge & lossless local bridge live in StudyStateMerge.swift.
import Foundation

// MARK: - M2 Wire Models (camelCase, matching Rust ear serve)

public struct StudyProgressRecord: Codable, Equatable, Sendable {
    public var positionSec: Double
    public var durationSec: Double?
    public var sentenceIndex: Int?
    public var totalSentences: Int?
    public var updatedAt: Int64
    public var deviceId: String
    public var deviceName: String

    public init(
        positionSec: Double,
        durationSec: Double? = nil,
        sentenceIndex: Int? = nil,
        totalSentences: Int? = nil,
        updatedAt: Int64,
        deviceId: String,
        deviceName: String = ""
    ) {
        self.positionSec = positionSec
        self.durationSec = durationSec
        self.sentenceIndex = sentenceIndex
        self.totalSentences = totalSentences
        self.updatedAt = updatedAt
        self.deviceId = deviceId
        self.deviceName = deviceName
    }

    private enum CodingKeys: String, CodingKey {
        case positionSec, durationSec, sentenceIndex, totalSentences
        case updatedAt, deviceId, deviceName
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.positionSec = try c.decodeIfPresent(Double.self, forKey: .positionSec) ?? 0
        self.durationSec = try c.decodeIfPresent(Double.self, forKey: .durationSec)
        self.sentenceIndex = try c.decodeIfPresent(Int.self, forKey: .sentenceIndex)
        self.totalSentences = try c.decodeIfPresent(Int.self, forKey: .totalSentences)
        self.updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
        self.deviceId = try c.decodeIfPresent(String.self, forKey: .deviceId) ?? ""
        self.deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName) ?? ""
    }
}

public struct CompletedRecord: Codable, Equatable, Sendable {
    public var value: Bool
    public var updatedAt: Int64

    public init(value: Bool, updatedAt: Int64) {
        self.value = value
        self.updatedAt = updatedAt
    }
}

public struct BoolPresenceRecord: Codable, Equatable, Sendable {
    public var present: Bool
    public var updatedAt: Int64

    public init(present: Bool, updatedAt: Int64) {
        self.present = present
        self.updatedAt = updatedAt
    }
}

public struct NoteRecord: Codable, Equatable, Sendable {
    public var text: String
    public var deleted: Bool
    public var updatedAt: Int64

    public init(text: String, deleted: Bool = false, updatedAt: Int64) {
        self.text = text
        self.deleted = deleted
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case text, deleted, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        self.deleted = try c.decodeIfPresent(Bool.self, forKey: .deleted) ?? false
        self.updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

public struct SyncedStudyState: Codable, Equatable, Sendable {
    public var videoId: String
    public var progress: StudyProgressRecord?
    public var completed: CompletedRecord?
    public var bookmarks: [String: BoolPresenceRecord]
    public var starredWords: [String: BoolPresenceRecord]
    public var notes: [String: NoteRecord]
    public var updatedAt: Int64

    public init(
        videoId: String,
        progress: StudyProgressRecord? = nil,
        completed: CompletedRecord? = nil,
        bookmarks: [String: BoolPresenceRecord] = [:],
        starredWords: [String: BoolPresenceRecord] = [:],
        notes: [String: NoteRecord] = [:],
        updatedAt: Int64 = 0
    ) {
        self.videoId = videoId
        self.progress = progress
        self.completed = completed
        self.bookmarks = bookmarks
        self.starredWords = starredWords
        self.notes = notes
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case videoId, progress, completed, bookmarks, starredWords, notes, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.videoId = try c.decode(String.self, forKey: .videoId)
        self.progress = try c.decodeIfPresent(StudyProgressRecord.self, forKey: .progress)
        self.completed = try c.decodeIfPresent(CompletedRecord.self, forKey: .completed)
        self.bookmarks = try c.decodeIfPresent([String: BoolPresenceRecord].self, forKey: .bookmarks) ?? [:]
        self.starredWords = try c.decodeIfPresent([String: BoolPresenceRecord].self, forKey: .starredWords) ?? [:]
        self.notes = try c.decodeIfPresent([String: NoteRecord].self, forKey: .notes) ?? [:]
        self.updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }

    public var computedMaxUpdatedAt: Int64 {
        var best = updatedAt
        if let p = progress?.updatedAt { best = max(best, p) }
        if let c = completed?.updatedAt { best = max(best, c) }
        for rec in bookmarks.values { best = max(best, rec.updatedAt) }
        for rec in starredWords.values { best = max(best, rec.updatedAt) }
        for rec in notes.values { best = max(best, rec.updatedAt) }
        return best
    }
}

public struct NowPlayingPresence: Codable, Equatable, Identifiable, Sendable {
    public let deviceId: String
    public let deviceName: String
    public let role: DeviceRole
    public let videoId: String
    public let title: String
    public let positionSec: Double
    public let durationSec: Double?
    public let isPlaying: Bool
    public let updatedAt: Int64

    public var id: String { deviceId }

    public init(
        deviceId: String,
        deviceName: String,
        role: DeviceRole,
        videoId: String,
        title: String,
        positionSec: Double,
        durationSec: Double? = nil,
        isPlaying: Bool,
        updatedAt: Int64
    ) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.role = role
        self.videoId = videoId
        self.title = title
        self.positionSec = positionSec
        self.durationSec = durationSec
        self.isPlaying = isPlaying
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case deviceId, deviceName, role, videoId, title
        case positionSec, durationSec, isPlaying, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.deviceId = try c.decode(String.self, forKey: .deviceId)
        self.deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName) ?? deviceId
        self.role = try c.decodeIfPresent(DeviceRole.self, forKey: .role) ?? .hub
        self.videoId = try c.decode(String.self, forKey: .videoId)
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.positionSec = try c.decodeIfPresent(Double.self, forKey: .positionSec) ?? 0
        self.durationSec = try c.decodeIfPresent(Double.self, forKey: .durationSec)
        self.isPlaying = try c.decodeIfPresent(Bool.self, forKey: .isPlaying) ?? false
        self.updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }

    public static func filterRemoteActive(
        _ sessions: [NowPlayingPresence],
        selfDeviceId: String?,
        nowSec: Int64 = Int64(Date().timeIntervalSince1970),
        maxAgeSec: Int64 = 90
    ) -> [NowPlayingPresence] {
        var latestByDevice: [String: NowPlayingPresence] = [:]
        for session in sessions {
            guard !session.deviceId.isEmpty,
                  !session.videoId.isEmpty,
                  session.deviceId != selfDeviceId else {
                continue
            }
            if nowSec - session.updatedAt > maxAgeSec {
                continue
            }
            if let existing = latestByDevice[session.deviceId] {
                if session.updatedAt >= existing.updatedAt {
                    latestByDevice[session.deviceId] = session
                }
            } else {
                latestByDevice[session.deviceId] = session
            }
        }
        return latestByDevice.values.sorted { lhs, rhs in
            if lhs.isPlaying != rhs.isPlaying { return lhs.isPlaying }
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            return lhs.deviceId < rhs.deviceId
        }
    }
}

public struct StudySyncRequest: Codable, Equatable, Sendable {
    public let since: Int64?
    public let states: [SyncedStudyState]

    public init(since: Int64? = nil, states: [SyncedStudyState] = []) {
        self.since = since
        self.states = states
    }
}

public struct StudySyncResponse: Codable, Equatable, Sendable {
    public let ok: Bool
    public let serverTime: Int64
    public let states: [SyncedStudyState]

    public init(ok: Bool = true, serverTime: Int64 = 0, states: [SyncedStudyState] = []) {
        self.ok = ok
        self.serverTime = serverTime
        self.states = states
    }

    private enum CodingKeys: String, CodingKey {
        case ok, serverTime, states
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.ok = try c.decodeIfPresent(Bool.self, forKey: .ok) ?? true
        self.serverTime = try c.decodeIfPresent(Int64.self, forKey: .serverTime) ?? 0
        self.states = try c.decodeIfPresent([SyncedStudyState].self, forKey: .states) ?? []
    }
}

public struct StudySyncMetadata: Codable, Equatable, Sendable {
    public var lastStudySyncAt: Int64
    public var dirtyVideoIds: Set<String>

    public init(lastStudySyncAt: Int64 = 0, dirtyVideoIds: Set<String> = []) {
        self.lastStudySyncAt = lastStudySyncAt
        self.dirtyVideoIds = dirtyVideoIds
    }
}
