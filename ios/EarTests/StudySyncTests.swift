import Foundation
import XCTest
@testable import Ear

final class StudySyncTests: XCTestCase {
    func testStudyStateMergeCRDTRulesAndTieBreakers() throws {
        let local = SyncedStudyState(
            videoId: "vid_merge",
            progress: StudyProgressRecord(
                positionSec: 120.0,
                durationSec: 600.0,
                sentenceIndex: 20,
                totalSentences: 100,
                updatedAt: 1000,
                deviceId: "dev-a",
                deviceName: "iPhone"
            ),
            completed: CompletedRecord(value: false, updatedAt: 1000),
            bookmarks: [
                "5": BoolPresenceRecord(present: true, updatedAt: 900),
                "12": BoolPresenceRecord(present: false, updatedAt: 1000),
                "20": BoolPresenceRecord(present: true, updatedAt: 1100)
            ],
            starredWords: [
                "resilient": BoolPresenceRecord(present: true, updatedAt: 950),
                "nuance": BoolPresenceRecord(present: false, updatedAt: 1000)
            ],
            notes: [
                "5": NoteRecord(text: "old note", deleted: false, updatedAt: 900),
                "12": NoteRecord(text: "", deleted: true, updatedAt: 1000),
                "15": NoteRecord(text: "deleted later", deleted: false, updatedAt: 900)
            ],
            updatedAt: 1100
        )

        let incoming = SyncedStudyState(
            videoId: "vid_merge",
            progress: StudyProgressRecord(
                positionSec: 222.5,
                durationSec: 600.0,
                sentenceIndex: 42,
                totalSentences: 100,
                updatedAt: 1000, // tie on updatedAt -> lexicographically larger deviceId "dev-b" wins
                deviceId: "dev-b",
                deviceName: "MacBook Pro"
            ),
            completed: CompletedRecord(value: true, updatedAt: 1000), // tie -> value == true wins
            bookmarks: [
                "12": BoolPresenceRecord(present: true, updatedAt: 1000), // tie -> present == true wins
                "20": BoolPresenceRecord(present: false, updatedAt: 1200), // newer tombstone wins
                "30": BoolPresenceRecord(present: true, updatedAt: 1050)
            ],
            starredWords: [
                "nuance": BoolPresenceRecord(present: true, updatedAt: 1000), // tie -> present == true wins
                "cadence": BoolPresenceRecord(present: true, updatedAt: 1300)
            ],
            notes: [
                "5": NoteRecord(text: "updated note", deleted: false, updatedAt: 1050),
                "12": NoteRecord(text: "live tie-break", deleted: false, updatedAt: 1000), // tie -> !deleted wins
                "15": NoteRecord(text: "", deleted: true, updatedAt: 1250) // newer deletion tombstone wins
            ],
            updatedAt: 1250
        )

        let merged = StudyStateMerge.merge(local, incoming)
        XCTAssertEqual(merged.progress?.deviceId, "dev-b")
        XCTAssertEqual(merged.progress?.positionSec, 222.5)
        XCTAssertEqual(merged.completed?.value, true)
        XCTAssertEqual(merged.bookmarks["5"]?.present, true)
        XCTAssertEqual(merged.bookmarks["12"]?.present, true)
        XCTAssertEqual(merged.bookmarks["20"]?.present, false)
        XCTAssertEqual(merged.bookmarks["30"]?.present, true)
        XCTAssertEqual(merged.starredWords["resilient"]?.present, true)
        XCTAssertEqual(merged.starredWords["nuance"]?.present, true)
        XCTAssertEqual(merged.starredWords["cadence"]?.present, true)
        XCTAssertEqual(merged.notes["5"]?.text, "updated note")
        XCTAssertEqual(merged.notes["12"]?.deleted, false)
        XCTAssertEqual(merged.notes["12"]?.text, "live tie-break")
        XCTAssertEqual(merged.notes["15"]?.deleted, true)
        XCTAssertEqual(merged.updatedAt, 1300) // max across all sub-timestamps

        // Verify JSON wire format matches camelCase contract with object-keyed maps
        let encoded = try JSONEncoder().encode(merged)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(json["videoId"] as? String, "vid_merge")
        XCTAssertNotNil(json["bookmarks"] as? [String: Any])
        XCTAssertNotNil(json["starredWords"] as? [String: Any])
        XCTAssertNotNil(json["notes"] as? [String: Any])
    }

    func testApplyMergedPreservesDeviceLocalBlockerAndTombstonesRoundTrip() {
        let customRect = SubtitleBlockerRect(x: 10, y: 72, width: 80, height: 18)
        let localStudy = VideoStudyState(
            bookmarkedIndices: [1, 2],
            starredWords: ["alpha"],
            notes: [1: "local note"],
            blockerEnabled: true,
            blockerRect: customRect,
            lastPositionSec: 30,
            lastOpenedAt: 1_735_200_000_000
        )

        let crdt1 = StudyStateMerge.recordLocalChanges(
            videoId: "vid_local",
            local: localStudy,
            previousCRDT: nil,
            durationSec: 300,
            deviceId: "ios-1",
            deviceName: "iPhone",
            nowSec: 1_735_240_000
        )
        XCTAssertEqual(crdt1.bookmarks["1"]?.present, true)
        XCTAssertEqual(crdt1.bookmarks["2"]?.present, true)

        // Delete bookmark 2 and note 1 -> tombstones generated
        var editedLocal = localStudy
        editedLocal.bookmarkedIndices.remove(2)
        editedLocal.notes.removeValue(forKey: 1)
        let crdt2 = StudyStateMerge.recordLocalChanges(
            videoId: "vid_local",
            local: editedLocal,
            previousCRDT: crdt1,
            durationSec: 300,
            deviceId: "ios-1",
            deviceName: "iPhone",
            nowSec: 1_735_240_050
        )
        XCTAssertEqual(crdt2.bookmarks["2"]?.present, false)
        XCTAssertEqual(crdt2.notes["1"]?.deleted, true)

        // Merge incoming remote progress from Mac and apply back onto localStudy
        let remote = SyncedStudyState(
            videoId: "vid_local",
            progress: StudyProgressRecord(
                positionSec: 185.0,
                durationSec: 300.0,
                sentenceIndex: 18,
                totalSentences: 50,
                updatedAt: 1_735_240_100,
                deviceId: "mac-1",
                deviceName: "Yule's Mac"
            ),
            bookmarks: ["9": BoolPresenceRecord(present: true, updatedAt: 1_735_240_100)],
            notes: ["9": NoteRecord(text: "mac note", deleted: false, updatedAt: 1_735_240_100)],
            updatedAt: 1_735_240_100
        )
        let merged = StudyStateMerge.merge(crdt2, remote)
        let applied = StudyStateMerge.applyMerged(merged, onto: localStudy, selfDeviceId: "ios-1")

        // Blocker settings remain untouched!
        XCTAssertTrue(applied.state.blockerEnabled)
        XCTAssertEqual(applied.state.blockerRect, customRect)
        // Remote & local tombstones applied accurately
        XCTAssertEqual(applied.state.bookmarkedIndices, [1, 9])
        XCTAssertEqual(applied.state.notes, [9: "mac note"])
        XCTAssertEqual(applied.state.lastPositionSec, 185.0)
        XCTAssertEqual(applied.syncedFromDeviceName, "Yule's Mac")
        XCTAssertEqual(applied.summary?.lastPositionSec, 185.0)
    }

    func testNowPlayingPresenceFiltersSelfAndStaleSessions() throws {
        let now: Int64 = 1_735_240_200
        let sessions = [
            NowPlayingPresence(
                deviceId: "ios-self",
                deviceName: "My iPhone",
                role: .mobile,
                videoId: "v1",
                title: "Self Video",
                positionSec: 40,
                durationSec: 300,
                isPlaying: true,
                updatedAt: now - 5
            ),
            NowPlayingPresence(
                deviceId: "mac-stale",
                deviceName: "Old Mac",
                role: .hub,
                videoId: "v2",
                title: "Stale Video",
                positionSec: 90,
                durationSec: 300,
                isPlaying: true,
                updatedAt: now - 91
            ),
            NowPlayingPresence(
                deviceId: "ipad-paused",
                deviceName: "iPad Pro",
                role: .mobile,
                videoId: "v3",
                title: "Paused Lesson",
                positionSec: 120,
                durationSec: 500,
                isPlaying: false,
                updatedAt: now - 10
            ),
            NowPlayingPresence(
                deviceId: "mac-active",
                deviceName: "Studio Mac",
                role: .hub,
                videoId: "v4",
                title: "Active Lesson",
                positionSec: 222.5,
                durationSec: 600,
                isPlaying: true,
                updatedAt: now - 20
            )
        ]

        let filtered = NowPlayingPresence.filterRemoteActive(sessions, selfDeviceId: "ios-self", nowSec: now)
        XCTAssertEqual(filtered.map(\.deviceId), ["mac-active", "ipad-paused"])
        XCTAssertEqual(StudyStateMerge.formatPlaybackPosition(222.5), "03:42")

        // Verify GroupSyncRequest & GroupSyncResponse wire round-trip with nowPlaying/activeSessions
        let syncReq = GroupSyncRequest(
            deviceName: "iPhone",
            syncedCount: 1,
            totalCount: 2,
            background: false,
            nowPlaying: sessions[0],
            clearNowPlaying: false
        )
        let reqData = try JSONEncoder().encode(syncReq)
        let decodedReq = try JSONDecoder().decode(GroupSyncRequest.self, from: reqData)
        XCTAssertEqual(decodedReq.nowPlaying?.videoId, "v1")
        XCTAssertEqual(decodedReq.clearNowPlaying, false)

        let syncResp = GroupSyncResponse(groupId: "grp_1", groupName: "Home", activeSessions: filtered)
        let respData = try JSONEncoder().encode(syncResp)
        let decodedResp = try JSONDecoder().decode(GroupSyncResponse.self, from: respData)
        XCTAssertEqual(decodedResp.activeSessions?.count, 2)
    }
}
