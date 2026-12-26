import Foundation

// MARK: - Field-Level CRDT Merge & Lossless Local Bridge

public enum StudyStateMerge {
    public static func secondsFromTimestamp(_ raw: Int64) -> Int64 {
        raw > 10_000_000_000 ? raw / 1000 : raw
    }

    public static func millisFromSeconds(_ sec: Int64) -> Int64 {
        sec > 10_000_000_000 ? sec : sec * 1000
    }

    public static func merge(_ local: SyncedStudyState, _ incoming: SyncedStudyState) -> SyncedStudyState {
        let mergedProgress = mergeProgress(local.progress, incoming.progress)
        let mergedCompleted = mergeCompleted(local.completed, incoming.completed)
        let mergedBookmarks = mergePresenceMap(local.bookmarks, incoming.bookmarks)
        let mergedStarred = mergePresenceMap(local.starredWords, incoming.starredWords)
        let mergedNotes = mergeNotesMap(local.notes, incoming.notes)

        var result = SyncedStudyState(
            videoId: local.videoId.isEmpty ? incoming.videoId : local.videoId,
            progress: mergedProgress,
            completed: mergedCompleted,
            bookmarks: mergedBookmarks,
            starredWords: mergedStarred,
            notes: mergedNotes,
            updatedAt: max(local.updatedAt, incoming.updatedAt)
        )
        result.updatedAt = result.computedMaxUpdatedAt
        return result
    }

    public static func recordLocalChanges(
        videoId: String,
        local: VideoStudyState,
        previousCRDT: SyncedStudyState?,
        durationSec: Double? = nil,
        deviceId: String,
        deviceName: String,
        nowSec: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> SyncedStudyState {
        var crdt = previousCRDT ?? SyncedStudyState(videoId: videoId)
        if crdt.videoId.isEmpty { crdt.videoId = videoId }

        // Bookmarks (additions & tombstones)
        let localBookmarkKeys = Set(local.bookmarkedIndices.map(String.init))
        for key in localBookmarkKeys {
            if crdt.bookmarks[key]?.present != true {
                crdt.bookmarks[key] = BoolPresenceRecord(present: true, updatedAt: nowSec)
            }
        }
        for (key, rec) in crdt.bookmarks where rec.present && !localBookmarkKeys.contains(key) {
            crdt.bookmarks[key] = BoolPresenceRecord(present: false, updatedAt: nowSec)
        }

        // Starred words (additions & tombstones)
        let localWords = Set(
            local.starredWords
                .map { SubtitleStudioHelpers.normalizeWordToken($0) }
                .filter { !$0.isEmpty }
        )
        for word in localWords {
            if crdt.starredWords[word]?.present != true {
                crdt.starredWords[word] = BoolPresenceRecord(present: true, updatedAt: nowSec)
            }
        }
        for (word, rec) in crdt.starredWords where rec.present && !localWords.contains(word) {
            crdt.starredWords[word] = BoolPresenceRecord(present: false, updatedAt: nowSec)
        }

        // Notes (edits & deletion tombstones)
        var localNotesByKey: [String: String] = [:]
        for (idx, text) in local.notes {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                localNotesByKey[String(idx)] = text
            }
        }
        for (key, text) in localNotesByKey {
            if let existing = crdt.notes[key], !existing.deleted, existing.text == text {
                continue
            }
            crdt.notes[key] = NoteRecord(text: text, deleted: false, updatedAt: nowSec)
        }
        for (key, rec) in crdt.notes where !rec.deleted && localNotesByKey[key] == nil {
            crdt.notes[key] = NoteRecord(text: "", deleted: true, updatedAt: nowSec)
        }

        // Progress (update only when progress fields actually changed, preserving remote attribution on bookmark-only edits)
        let effectiveDuration: Double? = {
            if let durationSec, durationSec > 0 { return durationSec }
            return crdt.progress?.durationSec
        }()
        let hasLocalProgress = (local.lastPositionSec ?? 0) > 0
            || local.lastSentenceIndex != nil
            || local.lastOpenedAt != nil
        if hasLocalProgress {
            let pos = max(0, local.lastPositionSec ?? 0)
            let prev = crdt.progress
            let posChanged = prev == nil || abs((prev?.positionSec ?? 0) - pos) > 0.25
            let sentChanged = prev?.sentenceIndex != local.lastSentenceIndex
            let totalChanged = prev?.totalSentences != local.totalSentences
            let durChanged: Bool = {
                guard let effectiveDuration, effectiveDuration > 0 else { return false }
                guard let prevDur = prev?.durationSec else { return true }
                return abs(prevDur - effectiveDuration) > 0.5
            }()
            if posChanged || sentChanged || totalChanged || durChanged {
                crdt.progress = StudyProgressRecord(
                    positionSec: pos,
                    durationSec: effectiveDuration,
                    sentenceIndex: local.lastSentenceIndex,
                    totalSentences: local.totalSentences,
                    updatedAt: nowSec,
                    deviceId: deviceId,
                    deviceName: deviceName
                )
            }
        }

        // Completed
        let summary = StudyProgressSummary(
            lastOpenedAt: local.lastOpenedAt,
            lastPositionSec: local.lastPositionSec,
            durationSec: effectiveDuration,
            lastSentenceIndex: local.lastSentenceIndex,
            totalSentences: local.totalSentences
        )
        if summary.isCompleted && crdt.completed?.value != true {
            crdt.completed = CompletedRecord(value: true, updatedAt: nowSec)
        }

        crdt.updatedAt = crdt.computedMaxUpdatedAt
        return crdt
    }

    public static func applyMerged(
        _ synced: SyncedStudyState,
        onto local: VideoStudyState,
        selfDeviceId: String? = nil,
        fallbackDurationSec: Double? = nil
    ) -> (state: VideoStudyState, summary: StudyProgressSummary?, syncedFromDeviceName: String?) {
        var next = local
        // Device-local visual preferences (`blockerEnabled`, `blockerRect`) are intentionally preserved.
        next.bookmarkedIndices = Set(
            synced.bookmarks.compactMap { key, rec in
                rec.present ? Int(key) : nil
            }
        )
        next.starredWords = Set(
            synced.starredWords.compactMap { key, rec in
                rec.present ? key : nil
            }
        )
        var rebuiltNotes: [Int: String] = [:]
        for (key, rec) in synced.notes where !rec.deleted {
            let trimmed = rec.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let idx = Int(key), !trimmed.isEmpty {
                rebuiltNotes[idx] = rec.text
            }
        }
        next.notes = rebuiltNotes

        var syncedFromDeviceName: String?
        if let prog = synced.progress {
            next.lastPositionSec = prog.positionSec
            if prog.updatedAt > 0 {
                next.lastOpenedAt = millisFromSeconds(prog.updatedAt)
            }
            if let idx = prog.sentenceIndex {
                next.lastSentenceIndex = idx
            }
            if let total = prog.totalSentences {
                next.totalSentences = total
            }
            if prog.positionSec > 0,
               !prog.deviceId.isEmpty,
               prog.deviceId != selfDeviceId,
               !prog.deviceName.isEmpty {
                syncedFromDeviceName = prog.deviceName
            }
        }

        let effectiveDuration: Double? = {
            if let d = synced.progress?.durationSec, d > 0 { return d }
            if let f = fallbackDurationSec, f > 0 { return f }
            return nil
        }()

        let summary: StudyProgressSummary?
        if synced.progress != nil || next.lastOpenedAt != nil || (next.lastPositionSec ?? 0) > 0 {
            summary = StudyProgressSummary(
                lastOpenedAt: next.lastOpenedAt,
                lastPositionSec: next.lastPositionSec,
                durationSec: effectiveDuration,
                lastSentenceIndex: next.lastSentenceIndex,
                totalSentences: next.totalSentences
            )
        } else {
            summary = nil
        }

        return (next, summary, syncedFromDeviceName)
    }

    public static func formatPlaybackPosition(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    // MARK: - Private CRDT Field Mergers

    private static func mergeProgress(
        _ a: StudyProgressRecord?,
        _ b: StudyProgressRecord?
    ) -> StudyProgressRecord? {
        guard let a else { return b }
        guard let b else { return a }
        if b.updatedAt != a.updatedAt {
            return b.updatedAt > a.updatedAt ? b : a
        }
        return b.deviceId > a.deviceId ? b : a
    }

    private static func mergeCompleted(
        _ a: CompletedRecord?,
        _ b: CompletedRecord?
    ) -> CompletedRecord? {
        guard let a else { return b }
        guard let b else { return a }
        if b.updatedAt != a.updatedAt {
            return b.updatedAt > a.updatedAt ? b : a
        }
        return CompletedRecord(value: a.value || b.value, updatedAt: a.updatedAt)
    }

    private static func mergePresenceMap(
        _ a: [String: BoolPresenceRecord],
        _ b: [String: BoolPresenceRecord]
    ) -> [String: BoolPresenceRecord] {
        var result = a
        for (key, incoming) in b {
            guard let existing = result[key] else {
                result[key] = incoming
                continue
            }
            if incoming.updatedAt > existing.updatedAt {
                result[key] = incoming
            } else if incoming.updatedAt == existing.updatedAt {
                result[key] = BoolPresenceRecord(
                    present: existing.present || incoming.present,
                    updatedAt: existing.updatedAt
                )
            }
        }
        return result
    }

    private static func mergeNotesMap(
        _ a: [String: NoteRecord],
        _ b: [String: NoteRecord]
    ) -> [String: NoteRecord] {
        var result = a
        for (key, incoming) in b {
            guard let existing = result[key] else {
                result[key] = incoming
                continue
            }
            if incoming.updatedAt > existing.updatedAt {
                result[key] = incoming
            } else if incoming.updatedAt == existing.updatedAt {
                if existing.deleted != incoming.deleted {
                    result[key] = incoming.deleted ? existing : incoming
                } else if incoming.text > existing.text {
                    result[key] = incoming
                }
            }
        }
        return result
    }
}
