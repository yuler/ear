import Foundation

public struct StudyProgressRecord: Codable, Equatable, Sendable {
    public var positionSec: Double
    public var durationSec: Double
    public var sentenceIndex: Int
    public var totalSentences: Int
    public var updatedAt: Int64
    public var deviceId: String
    public var deviceName: String

    enum CodingKeys: String, CodingKey {
        case positionSec
        case durationSec
        case sentenceIndex
        case totalSentences
        case updatedAt
        case deviceId
        case deviceName
    }

    public init(
        positionSec: Double,
        durationSec: Double,
        sentenceIndex: Int,
        totalSentences: Int,
        updatedAt: Int64,
        deviceId: String,
        deviceName: String
    ) {
        self.positionSec = max(0, positionSec)
        self.durationSec = max(0, durationSec)
        self.sentenceIndex = max(0, sentenceIndex)
        self.totalSentences = max(0, totalSentences)
        self.updatedAt = updatedAt
        self.deviceId = deviceId
        self.deviceName = deviceName
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            positionSec: try c.decodeIfPresent(Double.self, forKey: .positionSec) ?? 0,
            durationSec: try c.decodeIfPresent(Double.self, forKey: .durationSec) ?? 0,
            sentenceIndex: try c.decodeIfPresent(Int.self, forKey: .sentenceIndex) ?? 0,
            totalSentences: try c.decodeIfPresent(Int.self, forKey: .totalSentences) ?? 0,
            updatedAt: try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0,
            deviceId: try c.decodeIfPresent(String.self, forKey: .deviceId) ?? "",
            deviceName: try c.decodeIfPresent(String.self, forKey: .deviceName) ?? ""
        )
    }
}

public struct CompletedRecord: Codable, Equatable, Sendable {
    public var value: Bool
    public var updatedAt: Int64

    public init(value: Bool = false, updatedAt: Int64 = 0) {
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

    public init(text: String, deleted: Bool, updatedAt: Int64) {
        self.text = text
        self.deleted = deleted
        self.updatedAt = updatedAt
    }
}

public struct NowPlayingPresence: Identifiable, Codable, Equatable, Sendable {
    public var id: String { "\(deviceId):\(videoId)" }
    public let deviceId: String
    public let deviceName: String
    public let role: DeviceRole
    public let videoId: String
    public let title: String
    public let positionSec: Double
    public let durationSec: Double
    public let isPlaying: Bool
    public let updatedAt: Int64

    enum CodingKeys: String, CodingKey {
        case deviceId
        case deviceName
        case role
        case videoId
        case title
        case positionSec
        case durationSec
        case isPlaying
        case updatedAt
    }

    public init(
        deviceId: String,
        deviceName: String,
        role: DeviceRole,
        videoId: String,
        title: String,
        positionSec: Double,
        durationSec: Double,
        isPlaying: Bool,
        updatedAt: Int64
    ) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.role = role
        self.videoId = videoId
        self.title = title
        self.positionSec = max(0, positionSec)
        self.durationSec = max(0, durationSec)
        self.isPlaying = isPlaying
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            deviceId: try c.decodeIfPresent(String.self, forKey: .deviceId) ?? "",
            deviceName: try c.decodeIfPresent(String.self, forKey: .deviceName) ?? "",
            role: try c.decodeIfPresent(DeviceRole.self, forKey: .role) ?? .mobile,
            videoId: try c.decodeIfPresent(String.self, forKey: .videoId) ?? "",
            title: try c.decodeIfPresent(String.self, forKey: .title) ?? "",
            positionSec: try c.decodeIfPresent(Double.self, forKey: .positionSec) ?? 0,
            durationSec: try c.decodeIfPresent(Double.self, forKey: .durationSec) ?? 0,
            isPlaying: try c.decodeIfPresent(Bool.self, forKey: .isPlaying) ?? false,
            updatedAt: try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
        )
    }

    public var formattedPosition: String {
        Self.formatTimestamp(positionSec)
    }

    public static func formatTimestamp(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.isFinite ? seconds : 0))
        let hours = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%d:%02d", mins, secs)
    }
}

/// Unified per-video study state stored at `<dataDir>/study/<videoId>.json`.
/// Wire & CRDT merge semantics match `ear serve`, Desktop, and iOS byte-for-byte.
public struct SyncedStudyState: Codable, Equatable, Sendable {
    public var videoId: String
    public var progress: StudyProgressRecord?
    public var completed: CompletedRecord
    public var bookmarks: [String: BoolPresenceRecord]
    public var starredWords: [String: BoolPresenceRecord]
    public var notes: [String: NoteRecord]
    public var updatedAt: Int64

    enum CodingKeys: String, CodingKey {
        case videoId
        case progress
        case completed
        case bookmarks
        case starredWords
        case notes
        case updatedAt
    }

    public init(
        videoId: String,
        progress: StudyProgressRecord? = nil,
        completed: CompletedRecord = CompletedRecord(value: false, updatedAt: 0),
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
        self.updatedAt = Self.maxTimestamp(
            base: updatedAt,
            progress: progress,
            completed: completed,
            bookmarks: bookmarks,
            starredWords: starredWords,
            notes: notes
        )
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let videoId = try container.decodeIfPresent(String.self, forKey: .videoId) ?? ""
        let progress = try container.decodeIfPresent(StudyProgressRecord.self, forKey: .progress)
        let completed = try container.decodeIfPresent(CompletedRecord.self, forKey: .completed)
            ?? CompletedRecord(value: false, updatedAt: 0)
        let bookmarks = try container.decodeIfPresent([String: BoolPresenceRecord].self, forKey: .bookmarks) ?? [:]
        let starredWords = try container.decodeIfPresent([String: BoolPresenceRecord].self, forKey: .starredWords) ?? [:]
        let notes = try container.decodeIfPresent([String: NoteRecord].self, forKey: .notes) ?? [:]
        let updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
        self.init(
            videoId: videoId,
            progress: progress,
            completed: completed,
            bookmarks: bookmarks,
            starredWords: starredWords,
            notes: notes,
            updatedAt: updatedAt
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(videoId, forKey: .videoId)
        if let progress {
            try container.encode(progress, forKey: .progress)
        } else {
            try container.encodeNil(forKey: .progress)
        }
        try container.encode(completed, forKey: .completed)
        try container.encode(bookmarks, forKey: .bookmarks)
        try container.encode(starredWords, forKey: .starredWords)
        try container.encode(notes, forKey: .notes)
        try container.encode(updatedAt, forKey: .updatedAt)
    }

    public static func empty(videoId: String) -> SyncedStudyState {
        SyncedStudyState(videoId: videoId)
    }

    public static func nowEpochSec() -> Int64 {
        Int64(Date().timeIntervalSince1970)
    }

    /// Strips optional legacy `<offset>:` prefix and trims surrounding punctuation, lowercased.
    public static func normalizeWord(_ raw: String) -> String {
        var token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let colon = token.firstIndex(of: ":") {
            let prefix = token[..<colon]
            if !prefix.isEmpty && prefix.allSatisfy(\.isNumber) {
                token = String(token[token.index(after: colon)...])
            }
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'’-"))
        let trimmed = token.trimmingCharacters(in: allowed.inverted)
        let normalized = trimmed.isEmpty ? token : trimmed
        return normalized.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    // MARK: - Active Projections

    public var activeBookmarkIndices: Set<Int> {
        var result: Set<Int> = []
        for (key, rec) in bookmarks where rec.present {
            if let idx = Int(key), idx >= 0 {
                result.insert(idx)
            }
        }
        return result
    }

    public var activeStarredWords: Set<String> {
        var result: Set<String> = []
        for (word, rec) in starredWords where rec.present && !word.isEmpty {
            result.insert(word)
        }
        return result
    }

    public var activeNotes: [Int: String] {
        var result: [Int: String] = [:]
        for (key, rec) in notes where !rec.deleted && !rec.text.isEmpty {
            if let idx = Int(key), idx >= 0 {
                result[idx] = rec.text
            }
        }
        return result
    }

    // MARK: - Immutable Mutators

    public func updatingProgress(_ record: StudyProgressRecord) -> SyncedStudyState {
        var copy = self
        copy.progress = record
        copy.updatedAt = max(copy.updatedAt, record.updatedAt)
        return copy
    }

    public func settingBookmark(index: Int, present: Bool, now: Int64? = nil) -> SyncedStudyState {
        var copy = self
        let key = String(index)
        let ts = Self.nextTimestamp(previous: copy.bookmarks[key]?.updatedAt, explicit: now)
        copy.bookmarks[key] = BoolPresenceRecord(present: present, updatedAt: ts)
        copy.updatedAt = max(copy.updatedAt, ts)
        return copy
    }

    public func settingStarredWord(_ rawWord: String, present: Bool, now: Int64? = nil) -> SyncedStudyState {
        let key = Self.normalizeWord(rawWord)
        guard !key.isEmpty else { return self }
        var copy = self
        let ts = Self.nextTimestamp(previous: copy.starredWords[key]?.updatedAt, explicit: now)
        copy.starredWords[key] = BoolPresenceRecord(present: present, updatedAt: ts)
        copy.updatedAt = max(copy.updatedAt, ts)
        return copy
    }

    public func settingNote(index: Int, text: String, now: Int64? = nil) -> SyncedStudyState {
        var copy = self
        let key = String(index)
        let ts = Self.nextTimestamp(previous: copy.notes[key]?.updatedAt, explicit: now)
        let isDeleted = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        copy.notes[key] = NoteRecord(text: isDeleted ? "" : text, deleted: isDeleted, updatedAt: ts)
        copy.updatedAt = max(copy.updatedAt, ts)
        return copy
    }

    // MARK: - Field-Level CRDT Merge

    public static func merge(local: SyncedStudyState, incoming: SyncedStudyState) -> SyncedStudyState {
        let videoId = local.videoId.isEmpty ? incoming.videoId : local.videoId
        let mergedProgress = mergeProgress(local.progress, incoming.progress)
        let mergedCompleted = mergeCompleted(local.completed, incoming.completed)
        let mergedBookmarks = mergeBoolMap(local.bookmarks, incoming.bookmarks)
        let mergedWords = mergeBoolMap(local.starredWords, incoming.starredWords)
        let mergedNotes = mergeNoteMap(local.notes, incoming.notes)
        let topTs = max(local.updatedAt, incoming.updatedAt)

        return SyncedStudyState(
            videoId: videoId,
            progress: mergedProgress,
            completed: mergedCompleted,
            bookmarks: mergedBookmarks,
            starredWords: mergedWords,
            notes: mergedNotes,
            updatedAt: topTs
        )
    }

    private static func mergeProgress(
        _ a: StudyProgressRecord?,
        _ b: StudyProgressRecord?
    ) -> StudyProgressRecord? {
        guard let a else { return b }
        guard let b else { return a }
        if b.updatedAt > a.updatedAt { return b }
        if a.updatedAt > b.updatedAt { return a }
        return b.deviceId > a.deviceId ? b : a
    }

    private static func mergeCompleted(
        _ a: CompletedRecord,
        _ b: CompletedRecord
    ) -> CompletedRecord {
        if b.updatedAt > a.updatedAt { return b }
        if a.updatedAt > b.updatedAt { return a }
        return a.value ? a : b
    }

    private static func mergeBoolMap(
        _ a: [String: BoolPresenceRecord],
        _ b: [String: BoolPresenceRecord]
    ) -> [String: BoolPresenceRecord] {
        var result = a
        for (key, bVal) in b {
            guard let aVal = result[key] else {
                result[key] = bVal
                continue
            }
            if bVal.updatedAt > aVal.updatedAt {
                result[key] = bVal
            } else if bVal.updatedAt == aVal.updatedAt && !aVal.present && bVal.present {
                result[key] = bVal
            }
        }
        return result
    }

    private static func mergeNoteMap(
        _ a: [String: NoteRecord],
        _ b: [String: NoteRecord]
    ) -> [String: NoteRecord] {
        var result = a
        for (key, bVal) in b {
            guard let aVal = result[key] else {
                result[key] = bVal
                continue
            }
            if bVal.updatedAt > aVal.updatedAt {
                result[key] = bVal
            } else if bVal.updatedAt == aVal.updatedAt {
                if aVal.deleted && !bVal.deleted {
                    result[key] = bVal
                } else if aVal.deleted == bVal.deleted && bVal.text > aVal.text {
                    result[key] = bVal
                }
            }
        }
        return result
    }

    private static func nextTimestamp(previous: Int64?, explicit: Int64?) -> Int64 {
        if let explicit { return explicit }
        let now = nowEpochSec()
        if let previous, now <= previous {
            return previous + 1
        }
        return now
    }

    private static func maxTimestamp(
        base: Int64,
        progress: StudyProgressRecord?,
        completed: CompletedRecord,
        bookmarks: [String: BoolPresenceRecord],
        starredWords: [String: BoolPresenceRecord],
        notes: [String: NoteRecord]
    ) -> Int64 {
        var best = max(base, completed.updatedAt)
        if let progress { best = max(best, progress.updatedAt) }
        for rec in bookmarks.values { best = max(best, rec.updatedAt) }
        for rec in starredWords.values { best = max(best, rec.updatedAt) }
        for rec in notes.values { best = max(best, rec.updatedAt) }
        return best
    }
}
