import CryptoKit
import XCTest
@testable import Ear

final class MirrorFileStoreTests: XCTestCase {
    private var tempRoot: URL!

    override func setUp() {
        super.setUp()
        tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("EarTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        super.tearDown()
    }

    func testStreamingAppendAndFinalizeWritesReadableFileInDocumentsAndVerifiesSHA256() async throws {
        let store = DiskMirrorFileStore(rootURL: tempRoot)
        let part1 = Data("hello ".utf8)
        let part2 = Data("native ear!".utf8)
        let combined = part1 + part2
        let digest = SHA256.hash(data: combined).map { String(format: "%02x", $0) }.joined()

        let off1 = try await store.appendMediaChunk(videoId: "vid_ok_1", ext: "mp4", data: part1, expectedOffset: 0)
        XCTAssertEqual(off1, Int64(part1.count))

        let partialSize = await store.partialByteCount(videoId: "vid_ok_1", ext: "mp4")
        XCTAssertEqual(partialSize, Int64(part1.count))

        let off2 = try await store.appendMediaChunk(videoId: "vid_ok_1", ext: "mp4", data: part2, expectedOffset: off1)
        XCTAssertEqual(off2, Int64(combined.count))

        let fileName = try await store.finalizeMedia(
            videoId: "vid_ok_1",
            title: "How to Speak: TED / Talk?",
            ext: "mp4",
            expectedSha256: digest
        )
        XCTAssertEqual(fileName, "How to Speak TED Talk [vid_ok_1].mp4")

        let url = await store.mediaURL(videoId: "vid_ok_1", fileName: fileName)
        XCTAssertNotNil(url)
        XCTAssertEqual(url?.deletingLastPathComponent().standardizedFileURL, store.documentsDirectoryURL.standardizedFileURL)
        let diskBytes = try Data(contentsOf: url!)
        XCTAssertEqual(diskBytes, combined)
    }

    func testChecksumMismatchRejectsAndDeletesPartial() async throws {
        let store = DiskMirrorFileStore(rootURL: tempRoot)
        _ = try await store.appendMediaChunk(videoId: "vid_bad", ext: "mp4", data: Data("corrupt".utf8), expectedOffset: 0)
        let wrongSha = String(repeating: "a", count: 64)

        do {
            _ = try await store.finalizeMedia(videoId: "vid_bad", title: "Bad", ext: "mp4", expectedSha256: wrongSha)
            XCTFail("Expected checksumMismatch")
        } catch MirrorFileStoreError.checksumMismatch {
            let remaining = await store.partialByteCount(videoId: "vid_bad", ext: "mp4")
            XCTAssertEqual(remaining, 0)
        }
    }

    func testUnsafeVideoIdIsRejected() async {
        let store = DiskMirrorFileStore(rootURL: tempRoot)
        do {
            _ = try await store.appendMediaChunk(videoId: "../escape", ext: "mp4", data: Data([1]), expectedOffset: 0)
            XCTFail("Expected unsafeIdentifier")
        } catch MirrorFileStoreError.unsafeIdentifier {
            // expected
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testSplitStoragePreservesStudyStateOnMediaRemoval() async throws {
        let store = DiskMirrorFileStore(rootURL: tempRoot)
        let mediaBytes = Data("video-data".utf8)
        _ = try await store.appendMediaChunk(videoId: "vid_meta_1", ext: "mp4", data: mediaBytes, expectedOffset: 0)
        let mediaName = try await store.finalizeMedia(videoId: "vid_meta_1", title: "Desktop Aligned Video", ext: "mp4", expectedSha256: nil)
        let capsPath = try await store.writeCaptions(videoId: "vid_meta_1", title: "Desktop Aligned Video", data: Data("{}".utf8))
        XCTAssertEqual(capsPath, "subtitles/Desktop Aligned Video [vid_meta_1].json")

        let thumbName = try await store.writeThumbnail(videoId: "vid_meta_1", title: "Desktop Aligned Video", data: Data([0xFF, 0xD8, 0xFF]))
        XCTAssertEqual(thumbName, "posters/Desktop Aligned Video [vid_meta_1].jpg")
        let thumbURL = await store.thumbnailURL(videoId: "vid_meta_1", fileName: thumbName)
        XCTAssertNotNil(thumbURL)
        XCTAssertEqual(thumbURL?.pathComponents.suffix(2), ["posters", "Desktop Aligned Video [vid_meta_1].jpg"])

        let study = VideoStudyState(
            bookmarkedIndices: [0, 3],
            starredWords: ["resilient", "cadence"],
            notes: [3: "Check pronunciation"],
            blockerEnabled: true,
            blockerRect: SubtitleBlockerRect(x: -5, y: 80, width: 120, height: 15),
            lastPositionSec: 42.5,
            lastOpenedAt: 1_700_000_010_000,
            lastSentenceIndex: 12,
            totalSentences: 40
        )
        await store.saveStudyState(videoId: "vid_meta_1", state: study)

        let record = LocalItemRecord(
            videoId: "vid_meta_1",
            state: .ready,
            title: "Desktop Aligned Video",
            thumbnailUrl: "https://i.ytimg.com/vi/vid_meta_1/hqdefault.jpg",
            sizeBytes: Int64(mediaBytes.count),
            downloadedBytes: Int64(mediaBytes.count),
            mediaExt: "mp4",
            mimeType: "video/mp4",
            hasCaptions: true,
            localFileName: mediaName,
            captionsFileName: capsPath,
            thumbnailFileName: thumbName,
            updatedAt: 1_700_000_005_000
        )
        let removedRecord = LocalItemRecord(
            videoId: "vid_removed",
            state: .removed,
            title: "Removed Video",
            sizeBytes: 512,
            updatedAt: 1_700_000_001_000
        )

        await store.saveState(PersistedMobileData(
            settings: MirrorSettings(appearance: .dark, language: .en, backgroundSync: false, libraryViewMode: .list),
            macs: [],
            localItems: ["vid_meta_1": record, "vid_removed": removedRecord],
            catalogs: [:],
            studyProgress: [
                "vid_meta_1": StudyProgressSummary(
                    lastOpenedAt: 1_700_000_010_000,
                    lastPositionSec: 42.5,
                    durationSec: 100,
                    lastSentenceIndex: 12,
                    totalSentences: 40
                )
            ]
        ))

        let reloaded = await store.loadState()
        XCTAssertEqual(reloaded.settings.appearance, .dark)
        XCTAssertEqual(reloaded.settings.libraryViewMode, .list)
        XCTAssertEqual(reloaded.localItems["vid_meta_1"], record)
        XCTAssertEqual(reloaded.localItems["vid_removed"]?.state, .removed)
        XCTAssertEqual(reloaded.studyProgress["vid_meta_1"]?.lastSentenceIndex, 12)

        // Removing video files with preserveStudyState keeps study.json intact.
        await store.removeVideoFiles(
            videoId: "vid_meta_1",
            localFileName: mediaName,
            captionsFileName: capsPath,
            thumbnailFileName: thumbName,
            preserveStudyState: true
        )
        let missingMedia = await store.mediaURL(videoId: "vid_meta_1", fileName: mediaName)
        XCTAssertNil(missingMedia)
        let missingCaps = await store.readCaptions(videoId: "vid_meta_1", fileName: capsPath)
        XCTAssertNil(missingCaps)
        let missingThumb = await store.thumbnailURL(videoId: "vid_meta_1", fileName: thumbName)
        XCTAssertNil(missingThumb)

        let preservedStudy = await store.loadStudyState(videoId: "vid_meta_1")
        XCTAssertEqual(preservedStudy.bookmarkedIndices, [0, 3])
        XCTAssertEqual(preservedStudy.lastSentenceIndex, 12)
        XCTAssertEqual(preservedStudy.totalSentences, 40)
    }

    func testLegacyMigrationAndExternalDeletionReconciliation() async throws {
        let store = DiskMirrorFileStore(rootURL: tempRoot)
        let legacyDir = tempRoot.appendingPathComponent("library/vid_legacy", isDirectory: true)
        try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)
        let legacyMedia = legacyDir.appendingPathComponent("media.mp4")
        let legacyCaps = legacyDir.appendingPathComponent("captions.json")
        try Data("legacy-video".utf8).write(to: legacyMedia)
        try Data("{\"cues\":[]}".utf8).write(to: legacyCaps)

        let rec = LocalItemRecord(
            videoId: "vid_legacy",
            state: .ready,
            title: "Legacy Video",
            sizeBytes: 12,
            downloadedBytes: 12,
            mediaExt: "mp4",
            hasCaptions: true,
            localFileName: "media.mp4",
            captionsFileName: "captions.json",
            updatedAt: 100
        )

        let migrated = await store.migrateLegacyFilesIfNeeded(localItems: ["vid_legacy": rec])
        let updated = try XCTUnwrap(migrated["vid_legacy"])
        XCTAssertEqual(updated.localFileName, "Legacy Video [vid_legacy].mp4")
        XCTAssertEqual(updated.captionsFileName, "subtitles/Legacy Video [vid_legacy].json")
        let migratedURL = await store.mediaURL(videoId: "vid_legacy", fileName: updated.localFileName!)
        XCTAssertNotNil(migratedURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyMedia.path))

        // Simulate user deleting the file in iOS Files app.
        try FileManager.default.removeItem(at: XCTUnwrap(migratedURL))
        let missingIds = await store.reconcileExternalDeletions(localItems: migrated)
        XCTAssertEqual(missingIds, ["vid_legacy"])
    }

    func testLegacyMirrorSettingsWithAccentDecodesCleanly() throws {
        let legacyJSON = Data("""
        {"appearance":"dark","accent":"green","language":"en","backgroundSync":false}
        """.utf8)
        let decoded = try JSONDecoder().decode(MirrorSettings.self, from: legacyJSON)
        XCTAssertEqual(decoded.appearance, .dark)
        XCTAssertEqual(decoded.language, .en)
        XCTAssertEqual(decoded.backgroundSync, false)
        XCTAssertEqual(decoded.libraryViewMode, .grid)
    }

    func testEllipsisTitleRemainsReachableAndTraversalNamesAreRejected() async throws {
        let store = DiskMirrorFileStore(rootURL: tempRoot)
        let payload = Data("ellipsis-video".utf8)
        _ = try await store.appendMediaChunk(videoId: "vid_ellipsis", ext: "mp4", data: payload, expectedOffset: 0)

        let fileName = try await store.finalizeMedia(
            videoId: "vid_ellipsis",
            title: "Hello... World",
            ext: "mp4",
            expectedSha256: nil
        )
        XCTAssertEqual(fileName, "Hello... World [vid_ellipsis].mp4")
        let isSafeEllipsisName = await store.isSafeSingleFileName(fileName)
        XCTAssertTrue(isSafeEllipsisName)

        let url = await store.mediaURL(videoId: "vid_ellipsis", fileName: fileName)
        XCTAssertNotNil(url)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(url)), payload)

        let capsPath = try await store.writeCaptions(
            videoId: "vid_ellipsis",
            title: "Hello... World",
            data: Data("{\"cues\":[]}".utf8)
        )
        XCTAssertEqual(capsPath, "subtitles/Hello... World [vid_ellipsis].json")
        let caps = await store.readCaptions(videoId: "vid_ellipsis", fileName: capsPath)
        XCTAssertEqual(caps, Data("{\"cues\":[]}".utf8))

        let isDotDotSafe = await store.isSafeSingleFileName("..")
        XCTAssertFalse(isDotDotSafe)
        let isParentFileSafe = await store.isSafeSingleFileName("../secret.mp4")
        XCTAssertFalse(isParentFileSafe)
        let isRelativeTraversalSafe = await store.isSafeSingleFileName("foo/../secret.mp4")
        XCTAssertFalse(isRelativeTraversalSafe)
        let traversalMediaURL = await store.mediaURL(videoId: "vid_ellipsis", fileName: "../secret.mp4")
        XCTAssertNil(traversalMediaURL)
        let traversalCaptions = await store.readCaptions(videoId: "vid_ellipsis", fileName: "../secret.json")
        XCTAssertNil(traversalCaptions)
        let nestedTraversalCaptions = await store.readCaptions(videoId: "vid_ellipsis", fileName: "subtitles/../../secret.json")
        XCTAssertNil(nestedTraversalCaptions)
        let traversalPublicCaptionsURL = await store.publicCaptionsURL(relativePath: "../secret.json")
        XCTAssertNil(traversalPublicCaptionsURL)
        let nestedTraversalPublicCaptionsURL = await store.publicCaptionsURL(relativePath: "subtitles/../../secret.json")
        XCTAssertNil(nestedTraversalPublicCaptionsURL)

        // A file planted outside Documents must stay unreachable via traversal names.
        let outside = store.documentsDirectoryURL.deletingLastPathComponent().appendingPathComponent("secret.mp4")
        try payload.write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }
        let plantedTraversalMediaURL = await store.mediaURL(videoId: "vid_ellipsis", fileName: "../secret.mp4")
        XCTAssertNil(plantedTraversalMediaURL)
    }

    func testMigrateAdoptsAlreadyMovedPublicFilesAfterCrash() async throws {
        let store = DiskMirrorFileStore(rootURL: tempRoot)
        let publicMediaName = DiskMirrorFileStore.publicMediaFileName(title: "Legacy Video", videoId: "vid_legacy", ext: "mp4")
        let publicCapsPath = DiskMirrorFileStore.publicCaptionsRelativePath(title: "Legacy Video", videoId: "vid_legacy")
        try FileManager.default.createDirectory(at: store.documentsDirectoryURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: store.documentsDirectoryURL.appendingPathComponent("subtitles", isDirectory: true),
            withIntermediateDirectories: true
        )
        let publicMediaURL = store.documentsDirectoryURL.appendingPathComponent(publicMediaName)
        let maybePublicCapsURL = await store.publicCaptionsURL(relativePath: publicCapsPath)
        let publicCapsURL = try XCTUnwrap(maybePublicCapsURL)
        try Data("already-moved-video".utf8).write(to: publicMediaURL)
        try Data("{\"cues\":[]}".utf8).write(to: publicCapsURL)

        let rec = LocalItemRecord(
            videoId: "vid_legacy",
            state: .ready,
            title: "Legacy Video",
            sizeBytes: 19,
            downloadedBytes: 19,
            mediaExt: "mp4",
            hasCaptions: true,
            localFileName: "media.mp4",
            captionsFileName: "captions.json",
            updatedAt: 100
        )

        let migrated = await store.migrateLegacyFilesIfNeeded(localItems: ["vid_legacy": rec])
        let updated = try XCTUnwrap(migrated["vid_legacy"])
        XCTAssertEqual(updated.localFileName, publicMediaName)
        XCTAssertEqual(updated.captionsFileName, publicCapsPath)

        let migratedURL = await store.mediaURL(videoId: "vid_legacy", fileName: updated.localFileName!)
        XCTAssertNotNil(migratedURL)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(migratedURL)), Data("already-moved-video".utf8))
        let migratedCaptions = await store.readCaptions(videoId: "vid_legacy", fileName: updated.captionsFileName)
        XCTAssertEqual(migratedCaptions, Data("{\"cues\":[]}".utf8))

        let missingIds = await store.reconcileExternalDeletions(localItems: migrated)
        XCTAssertTrue(missingIds.isEmpty)
    }

    func testCleanupRemovesPublicFilesForRemovedRecordsByTitleAndId() async throws {
        let store = DiskMirrorFileStore(rootURL: tempRoot)
        let title = "Orphan Video"
        let videoId = "vid_orphan"
        let mediaName = DiskMirrorFileStore.publicMediaFileName(title: title, videoId: videoId, ext: "mp4")
        let capsPath = DiskMirrorFileStore.publicCaptionsRelativePath(title: title, videoId: videoId)
        try FileManager.default.createDirectory(at: store.documentsDirectoryURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: store.documentsDirectoryURL.appendingPathComponent("subtitles", isDirectory: true),
            withIntermediateDirectories: true
        )
        let mediaURL = store.documentsDirectoryURL.appendingPathComponent(mediaName)
        let maybeCapsURL = await store.publicCaptionsURL(relativePath: capsPath)
        let capsURL = try XCTUnwrap(maybeCapsURL)
        try Data("orphan-bytes".utf8).write(to: mediaURL)
        try Data("{}".utf8).write(to: capsURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: mediaURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: capsURL.path))

        let removed = LocalItemRecord(
            videoId: videoId,
            state: .removed,
            title: title,
            sizeBytes: 12,
            mediaExt: "mp4",
            hasCaptions: true,
            updatedAt: 50
        )
        await store.cleanupOrphanedPublicFiles(forRemovedItems: [videoId: removed])
        XCTAssertFalse(FileManager.default.fileExists(atPath: mediaURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: capsURL.path))
    }

    func testLoadStatePreservesAppStateWhenCatalogOmitsHasPoster() async throws {
        let store = DiskMirrorFileStore(rootURL: tempRoot)
        // Old state.json shape: catalogs present, RemoteCatalogItem lacks `hasPoster`.
        // Missing that field must not wipe paired Macs, settings, or study progress.
        let oldStateJSON = """
        {
          "settings": {
            "appearance": "dark",
            "language": "en",
            "backgroundSync": false,
            "libraryViewMode": "list"
          },
          "macs": [
            {
              "id": "mac-1",
              "name": "Studio Mac",
              "shortName": "SM",
              "transport": "lan",
              "host": "192.168.1.10",
              "port": 8787,
              "deviceId": "device-1",
              "pairedAt": 1700000000000
            }
          ],
          "catalogs": {
            "mac-1": [
              {
                "videoId": "vid_old",
                "title": "Legacy Lesson",
                "thumbnailUrl": "",
                "sizeBytes": 2048,
                "mediaExt": "mp4",
                "mimeType": "video/mp4",
                "hasCaptions": false,
                "updatedAt": 1700000001000
              }
            ]
          },
          "removedItems": {},
          "studyProgress": {
            "vid_old": {
              "lastOpenedAt": 1700000010000,
              "lastPositionSec": 12.5,
              "durationSec": 90,
              "lastSentenceIndex": 3,
              "totalSentences": 20
            }
          }
        }
        """
        let stateURL = tempRoot.appendingPathComponent("state.json")
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        try Data(oldStateJSON.utf8).write(to: stateURL)

        let loaded = await store.loadState()
        XCTAssertEqual(loaded.settings.appearance, .dark)
        XCTAssertEqual(loaded.settings.language, .en)
        XCTAssertEqual(loaded.settings.backgroundSync, false)
        XCTAssertEqual(loaded.settings.libraryViewMode, .list)
        XCTAssertEqual(loaded.macs.count, 1)
        XCTAssertEqual(loaded.macs.first?.id, "mac-1")
        XCTAssertEqual(loaded.macs.first?.name, "Studio Mac")
        XCTAssertEqual(loaded.studyProgress["vid_old"]?.lastSentenceIndex, 3)
        XCTAssertEqual(loaded.studyProgress["vid_old"]?.lastPositionSec, 12.5)
        let catalogItem = try XCTUnwrap(loaded.catalogs["mac-1"]?.first)
        XCTAssertEqual(catalogItem.videoId, "vid_old")
        XCTAssertEqual(catalogItem.hasPoster, false)
    }

    @MainActor
    func testMirrorEnginePreloadsPersistedStateSynchronouslyOnInit() async throws {
        let store = DiskMirrorFileStore(rootURL: tempRoot)
        let mac = PairedMac(
            id: "mac-sync-1",
            name: "Yule Mac",
            shortName: "Mac",
            host: "192.168.1.10",
            port: 39812,
            deviceId: "dev-1",
            pairedAt: 100
        )
        let rec = LocalItemRecord(
            videoId: "vid_sync",
            state: .ready,
            title: "Preloaded Video",
            sizeBytes: 1024,
            downloadedBytes: 1024,
            mediaExt: "mp4",
            hasCaptions: false,
            localFileName: "Preloaded Video [vid_sync].mp4",
            updatedAt: 200
        )
        var settings = MirrorSettings()
        settings.appearance = .dark
        await store.saveState(PersistedMobileData(
            settings: settings,
            macs: [mac],
            localItems: ["vid_sync": rec],
            catalogs: [:],
            studyProgress: [:]
        ))

        let engine = MirrorEngine(files: store)
        XCTAssertEqual(engine.settings.appearance, .dark)
        XCTAssertEqual(engine.macs.count, 1)
        XCTAssertEqual(engine.macs.first?.id, "mac-sync-1")
        XCTAssertEqual(engine.localItems["vid_sync"]?.title, "Preloaded Video")
    }

    func testSecondaryCaptionsWriteReadAlignAndCleanup() async throws {
        let store = DiskMirrorFileStore(rootURL: tempRoot)
        let primaryData = Data("""
        {"videoId":"vid_bi","cues":[{"startMs":0,"endMs":3000,"text":"Hello world."}]}
        """.utf8)
        let secondaryData = Data("""
        {"videoId":"vid_bi","cues":[{"startMs":0,"endMs":3000,"text":"你好世界。"}]}
        """.utf8)

        let capPath = try await store.writeCaptions(videoId: "vid_bi", title: "Bilingual Talk", data: primaryData)
        let secPath = try await store.writeSecondaryCaptions(videoId: "vid_bi", title: "Bilingual Talk", data: secondaryData)
        XCTAssertEqual(secPath, "subtitles/Bilingual Talk [vid_bi].secondary.json")

        let readSec = await store.readSecondaryCaptions(videoId: "vid_bi", fileName: secPath)
        XCTAssertEqual(readSec, secondaryData)

        let rec = LocalItemRecord(
            videoId: "vid_bi",
            state: .ready,
            title: "Bilingual Talk",
            sizeBytes: 100,
            downloadedBytes: 100,
            hasCaptions: true,
            hasSecondaryCaptions: true,
            captionsFileName: capPath,
            secondaryCaptionsFileName: secPath,
            updatedAt: 300
        )
        await store.saveLocalItem(rec)

        let engine = await MainActor.run { MirrorEngine(files: store) }
        let loaded = await engine.loadCaptions(for: "vid_bi")
        XCTAssertEqual(loaded.sentences.count, 1)
        XCTAssertEqual(loaded.sentences[0].text, "Hello world.")
        XCTAssertEqual(loaded.sentences[0].secondaryText, "你好世界。")

        await store.removeVideoFiles(
            videoId: "vid_bi",
            localFileName: nil,
            captionsFileName: capPath,
            secondaryCaptionsFileName: secPath,
            thumbnailFileName: nil,
            preserveStudyState: true
        )
        let afterDelete = await store.readSecondaryCaptions(videoId: "vid_bi", fileName: secPath)
        XCTAssertNil(afterDelete)
    }

}
