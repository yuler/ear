import Foundation

/// Reads and writes unified `<dataDir>/study/<videoId>.json` files with field-level CRDT merge
/// before atomic writes, plus one-time migration from legacy `UserDefaults` study keys.
public final class StudyStore: @unchecked Sendable {
    public let paths: DataPaths
    private let fileManager: FileManager
    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(
        paths: DataPaths = .current(),
        fileManager: FileManager = .default,
        defaults: UserDefaults = .standard
    ) {
        self.paths = paths
        self.fileManager = fileManager
        self.defaults = defaults
    }

    public func fileURL(for videoId: String) -> URL {
        paths.studyFile(videoId: videoId)
    }

    /// Loads `<dataDir>/study/<videoId>.json`, running a one-time legacy `UserDefaults` migration if needed.
    public func load(videoId: String) -> SyncedStudyState {
        guard !videoId.isEmpty else { return .empty(videoId: "") }
        lock.lock()
        defer { lock.unlock() }

        let diskState = readFromDiskUnlocked(videoId: videoId)
        if let migrated = migrateLegacyUserDefaultsUnlocked(videoId: videoId, existing: diskState) {
            writeToDiskUnlocked(migrated)
            return migrated
        }
        return diskState ?? .empty(videoId: videoId)
    }

    /// Merges `incoming` with any existing on-disk state and writes atomically so concurrent
    /// updates from `ear serve` are never clobbered.
    @discardableResult
    public func save(_ incoming: SyncedStudyState) -> SyncedStudyState {
        guard !incoming.videoId.isEmpty else { return incoming }
        lock.lock()
        defer { lock.unlock() }

        let existing = readFromDiskUnlocked(videoId: incoming.videoId)
        let merged = existing.map { SyncedStudyState.merge(local: $0, incoming: incoming) } ?? incoming
        writeToDiskUnlocked(merged)
        return merged
    }

    @discardableResult
    public func updateProgress(videoId: String, progress: StudyProgressRecord) -> SyncedStudyState {
        guard !videoId.isEmpty else { return .empty(videoId: "") }
        let delta = SyncedStudyState.empty(videoId: videoId).updatingProgress(progress)
        return save(delta)
    }

    @discardableResult
    public func updateBookmarks(
        videoId: String,
        previous: Set<Int>,
        current: Set<Int>,
        now: Int64? = nil
    ) -> SyncedStudyState {
        guard !videoId.isEmpty else { return .empty(videoId: "") }
        let base = load(videoId: videoId)
        var next = base
        let added = current.subtracting(previous)
        let removed = previous.subtracting(current)
        for idx in added {
            next = next.settingBookmark(index: idx, present: true, now: now)
        }
        for idx in removed {
            next = next.settingBookmark(index: idx, present: false, now: now)
        }
        return save(next)
    }

    @discardableResult
    public func updateStarredWords(
        videoId: String,
        previous: Set<String>,
        current: Set<String>,
        now: Int64? = nil
    ) -> SyncedStudyState {
        guard !videoId.isEmpty else { return .empty(videoId: "") }
        let base = load(videoId: videoId)
        var next = base
        let added = current.subtracting(previous)
        let removed = previous.subtracting(current)
        for word in added {
            next = next.settingStarredWord(word, present: true, now: now)
        }
        for word in removed {
            next = next.settingStarredWord(word, present: false, now: now)
        }
        return save(next)
    }

    @discardableResult
    public func updateNotes(
        videoId: String,
        previous: [Int: String],
        current: [Int: String],
        now: Int64? = nil
    ) -> SyncedStudyState {
        guard !videoId.isEmpty else { return .empty(videoId: "") }
        let base = load(videoId: videoId)
        var next = base
        let allKeys = Set(previous.keys).union(current.keys)
        for idx in allKeys {
            let oldText = previous[idx] ?? ""
            let newText = current[idx] ?? ""
            if oldText != newText {
                next = next.settingNote(index: idx, text: newText, now: now)
            }
        }
        return save(next)
    }

    // MARK: - Private Unlocked Helpers

    private func readFromDiskUnlocked(videoId: String) -> SyncedStudyState? {
        let url = paths.studyFile(videoId: videoId)
        guard fileManager.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              var decoded = try? JSONDecoder().decode(SyncedStudyState.self, from: data) else {
            return nil
        }
        if decoded.videoId.isEmpty {
            decoded.videoId = videoId
        }
        return decoded
    }

    private func writeToDiskUnlocked(_ state: SyncedStudyState) {
        let url = paths.studyFile(videoId: state.videoId)
        do {
            try fileManager.createDirectory(at: paths.studyRoot, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(state)
            try data.write(to: url, options: .atomic)
        } catch {
            // Non-fatal: study persistence failures should not crash playback.
        }
    }

    /// One-time migration from legacy macOS `UserDefaults` keys:
    /// - `ear.bookmarks.<videoId>` (`[Int]`)
    /// - `ear.notes.<videoId>` (`Data` encoding `[Int: String]`)
    /// - `ear.starredWords.<videoId>` (`Data` encoding `[String: [String]]`, flattened & normalized)
    private func migrateLegacyUserDefaultsUnlocked(
        videoId: String,
        existing: SyncedStudyState?
    ) -> SyncedStudyState? {
        let migratedKey = "ear.study.migrated.\(videoId)"
        guard !defaults.bool(forKey: migratedKey) else { return nil }

        // Use low baseline timestamp (1) so migrated legacy items never overwrite newer remote CRDT entries.
        let legacyTs: Int64 = 1
        var legacy = SyncedStudyState.empty(videoId: videoId)
        var foundLegacyData = false

        if let savedBookmarks = defaults.array(forKey: "ear.bookmarks.\(videoId)") as? [Int],
           !savedBookmarks.isEmpty {
            for idx in savedBookmarks where idx >= 0 {
                legacy.bookmarks[String(idx)] = BoolPresenceRecord(present: true, updatedAt: legacyTs)
                foundLegacyData = true
            }
        }

        if let notesData = defaults.data(forKey: "ear.notes.\(videoId)"),
           let decodedNotes = try? JSONDecoder().decode([Int: String].self, from: notesData) {
            for (idx, text) in decodedNotes where idx >= 0 {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    legacy.notes[String(idx)] = NoteRecord(text: text, deleted: false, updatedAt: legacyTs)
                    foundLegacyData = true
                }
            }
        }

        if let wordsData = defaults.data(forKey: "ear.starredWords.\(videoId)"),
           let decodedWords = try? JSONDecoder().decode([String: [String]].self, from: wordsData) {
            for (_, tokens) in decodedWords {
                for raw in tokens {
                    let normalized = SyncedStudyState.normalizeWord(raw)
                    if !normalized.isEmpty {
                        legacy.starredWords[normalized] = BoolPresenceRecord(present: true, updatedAt: legacyTs)
                        foundLegacyData = true
                    }
                }
            }
        }

        defaults.set(true, forKey: migratedKey)
        guard foundLegacyData else { return nil }
        legacy.updatedAt = legacyTs
        return existing.map { SyncedStudyState.merge(local: $0, incoming: legacy) } ?? legacy
    }
}
