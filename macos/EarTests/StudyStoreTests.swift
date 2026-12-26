import Foundation
import XCTest
@testable import Ear

final class StudyStoreTests: XCTestCase {
    private var tempDir: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ear-study-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        suiteName = "dev.yuler.ear.study.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDownWithError() throws {
        if let suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func makeStore() -> StudyStore {
        let paths = DataPaths(dataDir: tempDir, defaultDownloadFolder: tempDir)
        return StudyStore(paths: paths, fileManager: .default, defaults: defaults)
    }

    func testCRDTMergeProgressLWWAndDeviceIdTieBreak() {
        let local = SyncedStudyState(
            videoId: "abc12345678",
            progress: StudyProgressRecord(
                positionSec: 120.5,
                durationSec: 600,
                sentenceIndex: 12,
                totalSentences: 100,
                updatedAt: 1000,
                deviceId: "dev-a",
                deviceName: "Mac"
            )
        )
        let incomingNewer = SyncedStudyState(
            videoId: "abc12345678",
            progress: StudyProgressRecord(
                positionSec: 222.5,
                durationSec: 600,
                sentenceIndex: 42,
                totalSentences: 100,
                updatedAt: 1010,
                deviceId: "dev-0",
                deviceName: "iPhone"
            )
        )
        let mergedNewer = SyncedStudyState.merge(local: local, incoming: incomingNewer)
        XCTAssertEqual(mergedNewer.progress?.positionSec, 222.5)
        XCTAssertEqual(mergedNewer.progress?.deviceId, "dev-0")
        XCTAssertEqual(mergedNewer.updatedAt, 1010)

        // Exact timestamp tie: lexicographically larger deviceId wins regardless of arg order.
        let incomingTie = SyncedStudyState(
            videoId: "abc12345678",
            progress: StudyProgressRecord(
                positionSec: 75,
                durationSec: 600,
                sentenceIndex: 5,
                totalSentences: 100,
                updatedAt: 1000,
                deviceId: "dev-z",
                deviceName: "iPad"
            )
        )
        XCTAssertEqual(SyncedStudyState.merge(local: local, incoming: incomingTie).progress?.deviceId, "dev-z")
        XCTAssertEqual(SyncedStudyState.merge(local: incomingTie, incoming: local).progress?.deviceId, "dev-z")
    }

    func testCRDTMergeBookmarksStarredWordsNotesCompletedAndTombstones() {
        let local = SyncedStudyState(
            videoId: "abc12345678",
            progress: nil,
            completed: CompletedRecord(value: false, updatedAt: 500),
            bookmarks: [
                "1": BoolPresenceRecord(present: true, updatedAt: 100),
                "2": BoolPresenceRecord(present: true, updatedAt: 200),
                "3": BoolPresenceRecord(present: false, updatedAt: 300),
            ],
            starredWords: [
                "resilient": BoolPresenceRecord(present: true, updatedAt: 150),
                "ephemeral": BoolPresenceRecord(present: false, updatedAt: 250),
            ],
            notes: [
                "1": NoteRecord(text: "old note", deleted: false, updatedAt: 100),
                "2": NoteRecord(text: "", deleted: true, updatedAt: 400),
                "3": NoteRecord(text: "tie note", deleted: false, updatedAt: 500),
            ],
            updatedAt: 500
        )

        let incoming = SyncedStudyState(
            videoId: "abc12345678",
            progress: nil,
            completed: CompletedRecord(value: true, updatedAt: 500),
            bookmarks: [
                "1": BoolPresenceRecord(present: false, updatedAt: 150), // newer tombstone wins
                "3": BoolPresenceRecord(present: true, updatedAt: 300),  // tie -> present == true wins
                "4": BoolPresenceRecord(present: true, updatedAt: 120),  // union adds new key
            ],
            starredWords: [
                "resilient": BoolPresenceRecord(present: false, updatedAt: 150), // tie -> present == true wins
                "ephemeral": BoolPresenceRecord(present: true, updatedAt: 200),  // older -> tombstone stays
                "nuance": BoolPresenceRecord(present: true, updatedAt: 600),     // union adds new key
            ],
            notes: [
                "1": NoteRecord(text: "updated note", deleted: false, updatedAt: 180),
                "2": NoteRecord(text: "stale", deleted: false, updatedAt: 350),
                "3": NoteRecord(text: "", deleted: true, updatedAt: 500), // tie -> !deleted wins
            ],
            updatedAt: 600
        )

        let merged = SyncedStudyState.merge(local: local, incoming: incoming)
        XCTAssertEqual(merged.completed, CompletedRecord(value: true, updatedAt: 500))
        XCTAssertEqual(merged.activeBookmarkIndices, Set([2, 3, 4]))
        XCTAssertEqual(merged.bookmarks["1"], BoolPresenceRecord(present: false, updatedAt: 150))
        XCTAssertEqual(merged.activeStarredWords, Set(["resilient", "nuance"]))
        XCTAssertEqual(merged.starredWords["ephemeral"], BoolPresenceRecord(present: false, updatedAt: 250))
        XCTAssertEqual(merged.activeNotes, [1: "updated note", 3: "tie note"])
        XCTAssertEqual(merged.notes["2"], NoteRecord(text: "", deleted: true, updatedAt: 400))
        XCTAssertEqual(merged.updatedAt, 600)
    }

    func testDiskRoundTripAndConcurrentMergeBeforeWrite() throws {
        let store = makeStore()
        let videoId = "vidRoundTrip1"

        // Simulate `ear serve` writing remote state directly to disk.
        let remote = SyncedStudyState(
            videoId: videoId,
            progress: StudyProgressRecord(
                positionSec: 180,
                durationSec: 600,
                sentenceIndex: 24,
                totalSentences: 80,
                updatedAt: 2000,
                deviceId: "ios-1",
                deviceName: "Yule's iPhone"
            ),
            bookmarks: ["7": BoolPresenceRecord(present: true, updatedAt: 2000)],
            updatedAt: 2000
        )
        _ = store.save(remote)

        // Local save only touches notes; remote progress & bookmark must survive merge.
        let localDelta = SyncedStudyState.empty(videoId: videoId)
            .settingNote(index: 12, text: "great phrasing", now: 2005)
        let saved = store.save(localDelta)

        XCTAssertEqual(saved.progress?.deviceId, "ios-1")
        XCTAssertEqual(saved.activeBookmarkIndices, Set([7]))
        XCTAssertEqual(saved.activeNotes, [12: "great phrasing"])
        XCTAssertEqual(saved.updatedAt, 2005)

        let reloaded = store.load(videoId: videoId)
        XCTAssertEqual(reloaded, saved)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: videoId).path))
    }

    func testOneTimeLegacyUserDefaultsMigrationFlattensStarredWords() throws {
        let videoId = "legacyVid001"
        defaults.set([2, 9], forKey: "ear.bookmarks.\(videoId)")

        let notesData = try JSONEncoder().encode([4: "check pronunciation", 5: "   "])
        defaults.set(notesData, forKey: "ear.notes.\(videoId)")

        let legacyWords: [String: [String]] = [
            "0": ["0:Hello,", "2:Resilient."],
            "3": ["nuance", "1:RESILIENT"],
        ]
        defaults.set(try JSONEncoder().encode(legacyWords), forKey: "ear.starredWords.\(videoId)")

        let store = makeStore()
        let loaded = store.load(videoId: videoId)

        XCTAssertEqual(loaded.activeBookmarkIndices, Set([2, 9]))
        XCTAssertEqual(loaded.activeNotes, [4: "check pronunciation"])
        XCTAssertEqual(loaded.activeStarredWords, Set(["hello", "resilient", "nuance"]))
        XCTAssertTrue(defaults.bool(forKey: "ear.study.migrated.\(videoId)"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(for: videoId).path))

        // Deleting a migrated bookmark must NOT resurrect it on a subsequent load.
        _ = store.updateBookmarks(videoId: videoId, previous: Set([2, 9]), current: Set([9]), now: 3000)
        let afterDelete = store.load(videoId: videoId)
        XCTAssertEqual(afterDelete.activeBookmarkIndices, Set([9]))
        XCTAssertEqual(afterDelete.bookmarks["2"], BoolPresenceRecord(present: false, updatedAt: 3000))
    }

    func testDecodeRustWirePayloadWithNullableOptionalFields() throws {
        let rustJSON = """
        {"videoId":"rustVid0001","progress":{"positionSec":95.5,"durationSec":null,"sentenceIndex":null,"totalSentences":null,"updatedAt":1735240000,"deviceId":"ios-1","deviceName":"iPhone"},"completed":null,"bookmarks":{"3":{"present":true,"updatedAt":1735240000}},"starredWords":{},"notes":{},"updatedAt":1735240000}
        """
        let decoded = try JSONDecoder().decode(SyncedStudyState.self, from: Data(rustJSON.utf8))
        XCTAssertEqual(decoded.videoId, "rustVid0001")
        XCTAssertEqual(decoded.progress?.positionSec, 95.5)
        XCTAssertEqual(decoded.progress?.durationSec, 0)
        XCTAssertEqual(decoded.completed, CompletedRecord(value: false, updatedAt: 0))
        XCTAssertEqual(decoded.activeBookmarkIndices, Set([3]))
    }
}
