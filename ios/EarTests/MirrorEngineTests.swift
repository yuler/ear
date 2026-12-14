import CryptoKit
import XCTest
@testable import Ear

final class TransferTrace: @unchecked Sendable {
    private let lock = NSLock()
    private var posterCounts: [String: Int] = [:]
    private var mediaCounts: [String: Int] = [:]

    func addPoster(_ videoId: String) {
        lock.lock()
        posterCounts[videoId, default: 0] += 1
        lock.unlock()
    }

    func addMedia(_ videoId: String) {
        lock.lock()
        mediaCounts[videoId, default: 0] += 1
        lock.unlock()
    }

    func posterCount(_ videoId: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return posterCounts[videoId, default: 0]
    }

    func mediaCount(_ videoId: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return mediaCounts[videoId, default: 0]
    }
}

private actor MockMirrorAPI: MirrorAPIClientProtocol {
    var shouldReturnUnpaired = false
    var catalogItems: [RemoteCatalogItem] = []
    var captionUpdates: [RemoteCaptionUpdate] = []
    var mediaByVideoId: [String: Data] = [:]
    var captionsByVideoId: [String: Data] = [:]
    var secondaryCaptionsByVideoId: [String: Data] = [:]
    var lastReportedItems: [DeviceInventoryItem]? = nil
    var postersByVideoId: [String: Data] = [:]
    var thumbnailsByUrl: [String: Data] = [:]
    let trace: TransferTrace
    private var heldPosterIds: Set<String> = []
    private var posterWaiters: [String: [CheckedContinuation<Void, Never>]] = [:]
    private var posterFailures: Set<String> = []
    private var mediaHeld = false
    private var mediaWaiters: [CheckedContinuation<Void, Never>] = []

    init(trace: TransferTrace = TransferTrace()) {
        self.trace = trace
    }

    func holdPoster(for videoId: String) { heldPosterIds.insert(videoId) }
    func releasePoster(for videoId: String) {
        heldPosterIds.remove(videoId)
        let waiters = posterWaiters.removeValue(forKey: videoId) ?? []
        waiters.forEach { $0.resume() }
    }
    func holdMedia() { mediaHeld = true }
    func releaseMedia() {
        mediaHeld = false
        let waiters = mediaWaiters
        mediaWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }
    func failPoster(for videoId: String) { posterFailures.insert(videoId) }

    func setCatalog(_ items: [RemoteCatalogItem]) { catalogItems = items }
    func setCaptionUpdates(_ updates: [RemoteCaptionUpdate]) { captionUpdates = updates }
    func setMedia(_ data: Data, for videoId: String) { mediaByVideoId[videoId] = data }
    func setCaptions(_ data: Data, for videoId: String) { captionsByVideoId[videoId] = data }
    func setSecondaryCaptions(_ data: Data, for videoId: String) { secondaryCaptionsByVideoId[videoId] = data }
    func getLastReportedItems() -> [DeviceInventoryItem]? { lastReportedItems }
    func setPoster(_ data: Data, for videoId: String) { postersByVideoId[videoId] = data }
    func setThumbnail(_ data: Data, for url: String) { thumbnailsByUrl[url] = data }
    func setUnpaired(_ value: Bool) { shouldReturnUnpaired = value }

    func pair(host: String, port: Int, code: String, deviceName: String, deviceId: String?) async throws -> PairResponse {
        guard code == "1234" else { throw MirrorAPIError.invalidCode(attemptsRemaining: 2) }
        return PairResponse(
            serverId: "mac-1",
            serverName: "Yule's MacBook",
            shortName: "Home",
            deviceId: deviceId ?? "ios-dev-1",
            token: "tok_0123456789abcdef0123456789",
            transport: .lan
        )
    }

    func fetchLibrary(mac: PairedMac, token: String) async throws -> CatalogResponse {
        if shouldReturnUnpaired { throw MirrorAPIError.unpaired }
        return CatalogResponse(
            serverId: mac.id,
            serverName: mac.name,
            shortName: mac.shortName,
            items: catalogItems,
            captionUpdates: captionUpdates
        )
    }

    func fetchMediaRange(
        mac: PairedMac,
        token: String,
        videoId: String,
        start: Int64,
        end: Int64,
        options: MediaRangeOptions
    ) async throws -> Data {
        if shouldReturnUnpaired { throw MirrorAPIError.unpaired }
        trace.addMedia(videoId)
        if mediaHeld {
            await withCheckedContinuation { mediaWaiters.append($0) }
        }
        guard let full = mediaByVideoId[videoId] else { throw MirrorAPIError.httpError(status: 404, detail: nil) }
        return full.subdata(in: Int(start)..<Int(end + 1))
    }

    func fetchCaptions(mac: PairedMac, token: String, videoId: String) async throws -> Data? {
        captionsByVideoId[videoId]
    }

    func fetchSecondaryCaptions(mac: PairedMac, token: String, videoId: String) async throws -> Data? {
        secondaryCaptionsByVideoId[videoId]
    }

    func fetchPoster(mac: PairedMac, token: String, videoId: String) async throws -> Data? {
        trace.addPoster(videoId)
        if posterFailures.contains(videoId) {
            throw MirrorAPIError.httpError(status: 500, detail: nil)
        }
        if heldPosterIds.contains(videoId) {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                posterWaiters[videoId, default: []].append(cont)
            }
        }
        return postersByVideoId[videoId]
    }

    func fetchThumbnail(urlString: String) async -> Data? {
        thumbnailsByUrl[urlString]
    }

    func reportStatus(
        mac: PairedMac,
        token: String,
        syncedCount: Int,
        totalCount: Int,
        background: Bool,
        items: [DeviceInventoryItem]?
    ) async {
        lastReportedItems = items
    }
    func unpair(mac: PairedMac, token: String) async {}
}

@MainActor
final class MirrorEngineTests: XCTestCase {
    private var tempRoot: URL!

    override func setUp() {
        super.setUp()
        tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("EarEngineTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        super.tearDown()
    }

    private func makeEngine(
        api: MirrorAPIClientProtocol,
        files: MirrorFileStoring,
        tokens: TokenStoring = InMemoryTokenStore()
    ) -> MirrorEngine {
        MirrorEngine(api: api, files: files, tokens: tokens, posterFrameExtractor: { _ in nil })
    }

    func testPairSyncDeleteUndoAndRemoteUnpair() async throws {
        let api = MockMirrorAPI()
        let payload = Data("offline video stream bytes".utf8)
        let sha = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        let captions = Data("""
        {"videoId":"v1","title":"Listening Lesson 1","track":{"languageCode":"en","name":"English","isAuto":false},"cues":[{"startMs":0,"endMs":1000,"text":"Hi there."}]}
        """.utf8)
        let thumbUrl = "https://i.ytimg.com/vi/v1/hqdefault.jpg"
        let thumbBytes = Data([0xFF, 0xD8, 0xFF, 0xD9])

        await api.setCatalog([
            RemoteCatalogItem(
                videoId: "v1",
                title: "Listening Lesson 1",
                thumbnailUrl: thumbUrl,
                url: "https://www.youtube.com/watch?v=v1",
                site: "YouTube",
                durationMs: 60_000,
                videoWidth: 1920,
                videoHeight: 1080,
                sizeBytes: Int64(payload.count),
                contentSha256: sha,
                quality: "1080p",
                subtitleLabel: "English · 人工",
                subtitleIsAuto: false,
                mediaExt: "mp4",
                mimeType: "video/mp4",
                hasCaptions: true,
                hasPoster: true,
                createdAt: 900,
                updatedAt: 1000
            )
        ])
        await api.setMedia(payload, for: "v1")
        await api.setCaptions(captions, for: "v1")
        await api.setPoster(thumbBytes, for: "v1")
        await api.setThumbnail(thumbBytes, for: thumbUrl)

        let files = DiskMirrorFileStore(rootURL: tempRoot)
        let tokens = InMemoryTokenStore()
        let engine = makeEngine(api: api, files: files, tokens: tokens)
        await engine.hydrate()

        let paired = try await engine.pairWith(host: "192.168.1.50", port: 32783, code: "1234", deviceName: "Test iPhone")
        XCTAssertEqual(paired.id, "mac-1")
        XCTAssertEqual(tokens.token(forServerId: "mac-1"), "tok_0123456789abcdef0123456789")

        // Schedule and wait briefly for local in-memory transfer to finish.
        engine.scheduleTransfers()
        for _ in 0..<40 {
            if engine.localItems["v1"]?.state == .ready { break }
            try await Task.sleep(for: .milliseconds(25))
        }

        XCTAssertEqual(engine.localItems["v1"]?.state, .ready)
        XCTAssertEqual(engine.localItems["v1"]?.url, "https://www.youtube.com/watch?v=v1")
        XCTAssertEqual(engine.localItems["v1"]?.site, "YouTube")
        XCTAssertEqual(engine.localItems["v1"]?.videoWidth, 1920)
        XCTAssertEqual(engine.localItems["v1"]?.videoHeight, 1080)
        XCTAssertEqual(engine.localItems["v1"]?.quality, "1080p")
        XCTAssertEqual(engine.localItems["v1"]?.subtitleLabel, "English · 人工")
        XCTAssertEqual(engine.localItems["v1"]?.subtitleIsAuto, false)
        XCTAssertEqual(engine.localItems["v1"]?.thumbnailFileName, "posters/Listening Lesson 1 [v1].jpg")
        XCTAssertEqual(engine.localItems["v1"]?.createdAt, 900)

        let viewItem = try XCTUnwrap(engine.library.first(where: { $0.videoId == "v1" }))
        XCTAssertEqual(viewItem.mediaAspect ?? 0, 16.0 / 9.0, accuracy: 0.001)
        let localThumbURL = await engine.thumbnailURL(for: viewItem)
        XCTAssertNotNil(localThumbURL)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(localThumbURL)), thumbBytes)

        let loadedCaptions = await engine.loadCaptions(for: "v1")
        XCTAssertEqual(loadedCaptions.videoId, "v1")
        XCTAssertEqual(loadedCaptions.track, CaptionTrackInfo(lang: "en", name: "English", isAuto: false))
        XCTAssertEqual(loadedCaptions.sentences.count, 1)

        // Study state persistence via MirrorEngine
        let studyState = VideoStudyState(bookmarkedIndices: [0], starredWords: ["hi"], blockerEnabled: true)
        engine.saveStudyState(studyState, for: "v1")
        try await Task.sleep(for: .milliseconds(50))
        let loadedStudy = await engine.loadStudyState(for: "v1")
        XCTAssertEqual(loadedStudy, studyState)

        // Delete and undo restore
        let snapshot = engine.deleteLocal(videoId: "v1")
        XCTAssertEqual(engine.localItems["v1"]?.state, .removed)
        engine.restoreLocal(videoId: "v1", previous: snapshot)
        XCTAssertEqual(engine.localItems["v1"]?.state, .ready)

        // Remote unpair removes Mac and surfaces notice while keeping offline copy
        await api.setUnpaired(true)
        await engine.pollAllMacs()
        XCTAssertTrue(engine.macs.isEmpty)
        XCTAssertEqual(engine.lastNotice, .removedByPC(macName: "Home"))
        XCTAssertEqual(engine.localItems["v1"]?.state, .ready)
    }

    func testContinueLearningCandidateAndClearAllPreservesProgressAndPairing() async throws {
        let api = MockMirrorAPI()
        let payload1 = Data("video-one-bytes".utf8)
        let payload2 = Data("video-two-bytes".utf8)
        let sha1 = SHA256.hash(data: payload1).map { String(format: "%02x", $0) }.joined()
        let sha2 = SHA256.hash(data: payload2).map { String(format: "%02x", $0) }.joined()

        await api.setCatalog([
            RemoteCatalogItem(videoId: "v1", title: "Lesson One", durationMs: 100_000, sizeBytes: Int64(payload1.count), contentSha256: sha1, updatedAt: 100),
            RemoteCatalogItem(videoId: "v2", title: "Lesson Two", durationMs: 100_000, sizeBytes: Int64(payload2.count), contentSha256: sha2, updatedAt: 200),
        ])
        await api.setMedia(payload1, for: "v1")
        await api.setMedia(payload2, for: "v2")

        let files = DiskMirrorFileStore(rootURL: tempRoot)
        let engine = makeEngine(api: api, files: files)
        await engine.hydrate()
        _ = try await engine.pairWith(host: "192.168.1.50", port: 32783, code: "1234", deviceName: "Test iPhone")

        engine.scheduleTransfers()
        for _ in 0..<40 {
            if engine.localItems["v1"]?.state == .ready && engine.localItems["v2"]?.state == .ready { break }
            try await Task.sleep(for: .milliseconds(25))
        }

        // No opened video yet -> Hero hidden.
        XCTAssertNil(engine.continueLearningCandidate)

        // Open v1 (42% watched) and v2 (98% completed, opened later).
        engine.saveStudyState(
            VideoStudyState(lastPositionSec: 42, lastOpenedAt: 1000, lastSentenceIndex: 10, totalSentences: 30),
            for: "v1",
            durationSec: 100
        )
        engine.saveStudyState(
            VideoStudyState(lastPositionSec: 98, lastOpenedAt: 2000, lastSentenceIndex: 29, totalSentences: 30),
            for: "v2",
            durationSec: 100
        )

        // Completed v2 should not be picked; unfinished v1 should be the hero candidate.
        XCTAssertEqual(engine.continueLearningCandidate?.item.videoId, "v1")
        XCTAssertTrue(engine.progress(for: "v2")?.isCompleted == true)

        // Clear all downloads -> removes files, marks .removed, keeps study progress and paired Mac.
        let cleared = await engine.clearAllDownloads()
        XCTAssertEqual(cleared.count, 2)
        XCTAssertEqual(cleared.freedBytes, Int64(payload1.count + payload2.count))
        XCTAssertEqual(engine.localItems["v1"]?.state, .removed)
        XCTAssertEqual(engine.localItems["v2"]?.state, .removed)
        XCTAssertEqual(engine.macs.count, 1)
        XCTAssertEqual(engine.progress(for: "v1")?.lastSentenceIndex, 10)

        let preservedStudy = await engine.loadStudyState(for: "v1")
        XCTAssertEqual(preservedStudy.lastPositionSec, 42)
    }

    func testHydrateBackfillsStudyProgressAndCleansRemovedOrphans() async throws {
        let files = DiskMirrorFileStore(rootURL: tempRoot)
        let mediaBytes = Data("ready-video".utf8)
        _ = try await files.appendMediaChunk(videoId: "v1", ext: "mp4", data: mediaBytes, expectedOffset: 0)
        let mediaName = try await files.finalizeMedia(videoId: "v1", title: "Lesson One", ext: "mp4", expectedSha256: nil)

        let ready = LocalItemRecord(
            videoId: "v1",
            state: .ready,
            title: "Lesson One",
            durationMs: 100_000,
            sizeBytes: Int64(mediaBytes.count),
            downloadedBytes: Int64(mediaBytes.count),
            mediaExt: "mp4",
            localFileName: mediaName,
            updatedAt: 100
        )
        await files.saveStudyState(
            videoId: "v1",
            state: VideoStudyState(
                lastPositionSec: 42,
                lastOpenedAt: 1_700_000_010_000,
                lastSentenceIndex: 10,
                totalSentences: 30
            )
        )

        let orphanTitle = "Orphan Video"
        let orphanId = "v_orphan"
        let orphanMedia = DiskMirrorFileStore.publicMediaFileName(title: orphanTitle, videoId: orphanId, ext: "mp4")
        let orphanCaps = DiskMirrorFileStore.publicCaptionsRelativePath(title: orphanTitle, videoId: orphanId)
        try FileManager.default.createDirectory(
            at: files.documentsDirectoryURL.appendingPathComponent("subtitles", isDirectory: true),
            withIntermediateDirectories: true
        )
        let orphanMediaURL = files.documentsDirectoryURL.appendingPathComponent(orphanMedia)
        let maybeOrphanCapsURL = await files.publicCaptionsURL(relativePath: orphanCaps)
        let orphanCapsURL = try XCTUnwrap(maybeOrphanCapsURL)
        try Data("visible-orphan".utf8).write(to: orphanMediaURL)
        try Data("{}".utf8).write(to: orphanCapsURL)

        let removed = LocalItemRecord(
            videoId: orphanId,
            state: .removed,
            title: orphanTitle,
            sizeBytes: 14,
            mediaExt: "mp4",
            hasCaptions: true,
            updatedAt: 50
        )

        await files.saveState(PersistedMobileData(
            localItems: ["v1": ready, orphanId: removed],
            studyProgress: [:]
        ))

        let engine = makeEngine(api: MockMirrorAPI(), files: files)
        await engine.hydrate()

        XCTAssertEqual(engine.progress(for: "v1")?.lastSentenceIndex, 10)
        XCTAssertEqual(engine.progress(for: "v1")?.lastPositionSec, 42)
        XCTAssertEqual(engine.progress(for: "v1")?.durationSec, 100)
        XCTAssertEqual(engine.continueLearningCandidate?.item.videoId, "v1")
        XCTAssertEqual(engine.localItems["v1"]?.state, .ready)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanMediaURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanCapsURL.path))
    }

    func testClearAllDownloadsLeavesQueuedAndAwayItemsEligible() async throws {
        let files = DiskMirrorFileStore(rootURL: tempRoot)
        let payload = Data("ready-only".utf8)
        _ = try await files.appendMediaChunk(videoId: "v1", ext: "mp4", data: payload, expectedOffset: 0)
        let mediaName = try await files.finalizeMedia(videoId: "v1", title: "Ready One", ext: "mp4", expectedSha256: nil)

        let ready = LocalItemRecord(
            videoId: "v1",
            state: .ready,
            title: "Ready One",
            sizeBytes: Int64(payload.count),
            downloadedBytes: Int64(payload.count),
            mediaExt: "mp4",
            localFileName: mediaName,
            updatedAt: 100
        )
        let partial = LocalItemRecord(
            videoId: "v3",
            state: .partial,
            title: "Partial Three",
            sizeBytes: 80,
            downloadedBytes: 10,
            mediaExt: "mp4",
            updatedAt: 150
        )
        let mac = PairedMac(
            id: "mac-1",
            name: "Yule's MacBook",
            shortName: "Home",
            host: "192.168.1.50",
            port: 32783,
            deviceId: "ios-dev-1",
            pairedAt: 1
        )
        let catalog = [
            RemoteCatalogItem(videoId: "v1", title: "Ready One", sizeBytes: Int64(payload.count), updatedAt: 100),
            RemoteCatalogItem(videoId: "v2", title: "Away Two", sizeBytes: 40, updatedAt: 200),
            RemoteCatalogItem(videoId: "v3", title: "Partial Three", sizeBytes: 80, updatedAt: 150),
        ]
        await files.saveState(PersistedMobileData(
            macs: [mac],
            localItems: ["v1": ready, "v3": partial],
            catalogs: ["mac-1": catalog]
        ))

        let engine = makeEngine(api: MockMirrorAPI(), files: files)
        await engine.hydrate()
        XCTAssertEqual(engine.library.first(where: { $0.videoId == "v2" })?.status, .away)

        engine.onlineMacIds.insert("mac-1")
        XCTAssertEqual(engine.library.first(where: { $0.videoId == "v2" })?.status, .queued)

        let cleared = await engine.clearAllDownloads()
        XCTAssertEqual(cleared.count, 1)
        XCTAssertEqual(cleared.freedBytes, Int64(payload.count))
        XCTAssertEqual(engine.localItems["v1"]?.state, .removed)
        XCTAssertEqual(engine.localItems["v3"]?.state, .removed)
        XCTAssertNil(engine.localItems["v2"])
        XCTAssertEqual(engine.library.first(where: { $0.videoId == "v2" })?.status, .queued)
        XCTAssertEqual(engine.macs.count, 1)
    }

    func testQueuedPosterIsOnTheCardBeforeMediaBytes() async throws {
        let trace = TransferTrace()
        let api = MockMirrorAPI(trace: trace)
        await api.holdMedia()
        let poster = Data([0xFF, 0xD8, 0xFF, 0xD9])
        var items: [RemoteCatalogItem] = []
        for idx in 1...4 {
            let videoId = "v\(idx)"
            let payload = Data("video-\(idx)".utf8)
            items.append(RemoteCatalogItem(
                videoId: videoId,
                title: "Lesson \(idx)",
                sizeBytes: Int64(payload.count),
                contentSha256: sha256Hex(payload),
                hasPoster: true,
                updatedAt: Int64(idx)
            ))
            await api.setMedia(payload, for: videoId)
            await api.setPoster(poster, for: videoId)
        }
        await api.setCatalog(items)

        let files = DiskMirrorFileStore(rootURL: tempRoot)
        let engine = makeEngine(api: api, files: files)
        await engine.hydrate()
        _ = try await engine.pairWith(host: "192.168.1.50", port: 32783, code: "1234", deviceName: "Test iPhone")
        engine.scheduleTransfers()

        var sawEveryPoster = false
        for _ in 0..<80 {
            let readyPosters = (1...4).filter { engine.localItems["v\($0)"]?.thumbnailFileName != nil }
            if readyPosters.count == 4 {
                sawEveryPoster = true
                break
            }
            try await Task.sleep(for: .milliseconds(25))
        }

        let idleWithPoster = (1...4).map { "v\($0)" }.filter { videoId in
            engine.localItems[videoId]?.thumbnailFileName != nil && !engine.activeVideoIds.contains(videoId)
        }
        XCTAssertTrue(sawEveryPoster)
        XCTAssertFalse(idleWithPoster.isEmpty)
        for videoId in idleWithPoster {
            XCTAssertEqual(trace.mediaCount(videoId), 0)
            let card = try XCTUnwrap(engine.library.first(where: { $0.videoId == videoId }))
            XCTAssertNotNil(card.thumbnailFileName)
            XCTAssertNotEqual(card.status, .ready)
        }

        await api.releaseMedia()
        for _ in 0..<80 {
            let done = (1...4).allSatisfy { engine.localItems["v\($0)"]?.state == .ready }
            if done { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        for idx in 1...4 {
            XCTAssertEqual(engine.localItems["v\(idx)"]?.state, .ready)
            XCTAssertEqual(trace.posterCount("v\(idx)"), 1)
        }
    }

    func testSlowPostersDoNotOccupyVideoSlots() async throws {
        let trace = TransferTrace()
        let api = MockMirrorAPI(trace: trace)
        for videoId in ["v1", "v2", "v3"] {
            await api.holdPoster(for: videoId)
        }
        let poster = Data([0xFF, 0xD8, 0xFF, 0xD9])
        var items: [RemoteCatalogItem] = []
        for idx in 1...4 {
            let videoId = "v\(idx)"
            let payload = Data("slot-\(idx)".utf8)
            items.append(RemoteCatalogItem(
                videoId: videoId,
                title: "Slot \(idx)",
                sizeBytes: Int64(payload.count),
                contentSha256: sha256Hex(payload),
                hasPoster: true,
                updatedAt: Int64((5 - idx) * 100)
            ))
            await api.setMedia(payload, for: videoId)
            if videoId != "v4" {
                await api.setPoster(poster, for: videoId)
            }
        }
        let fastPoster = Data([0xFF, 0xD8, 0xFF, 0xDB])
        await api.setPoster(fastPoster, for: "v4")
        await api.setCatalog(items)

        let files = DiskMirrorFileStore(rootURL: tempRoot)
        let engine = makeEngine(api: api, files: files)
        await engine.hydrate()
        _ = try await engine.pairWith(host: "192.168.1.50", port: 32783, code: "1234", deviceName: "Test iPhone")
        engine.scheduleTransfers()

        var fastReady = false
        for _ in 0..<80 {
            if engine.localItems["v4"]?.state == .ready {
                fastReady = true
                break
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertTrue(fastReady)
        XCTAssertEqual(trace.mediaCount("v1"), 0)
        XCTAssertEqual(trace.mediaCount("v2"), 0)
        XCTAssertEqual(trace.mediaCount("v3"), 0)
        XCTAssertEqual(trace.posterCount("v4"), 1)

        for videoId in ["v1", "v2", "v3"] {
            await api.releasePoster(for: videoId)
        }
        for _ in 0..<80 {
            let done = ["v1", "v2", "v3"].allSatisfy { engine.localItems[$0]?.state == .ready }
            if done { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        for videoId in ["v1", "v2", "v3", "v4"] {
            XCTAssertEqual(engine.localItems[videoId]?.state, .ready)
            XCTAssertEqual(trace.posterCount(videoId), 1)
        }
    }

    func testPosterFailureStillDownloadsVideoOnce() async throws {
        let trace = TransferTrace()
        let api = MockMirrorAPI(trace: trace)
        await api.failPoster(for: "v1")
        let payload1 = Data("no-poster-video".utf8)
        let payload2 = Data("nil-poster-video".utf8)
        await api.setCatalog([
            RemoteCatalogItem(
                videoId: "v1",
                title: "Broken Poster",
                sizeBytes: Int64(payload1.count),
                contentSha256: sha256Hex(payload1),
                hasPoster: true,
                updatedAt: 20
            ),
            RemoteCatalogItem(
                videoId: "v2",
                title: "Missing Poster",
                sizeBytes: Int64(payload2.count),
                contentSha256: sha256Hex(payload2),
                hasPoster: true,
                updatedAt: 10
            ),
        ])
        await api.setMedia(payload1, for: "v1")
        await api.setMedia(payload2, for: "v2")

        let files = DiskMirrorFileStore(rootURL: tempRoot)
        let engine = makeEngine(api: api, files: files)
        await engine.hydrate()
        _ = try await engine.pairWith(host: "192.168.1.50", port: 32783, code: "1234", deviceName: "Test iPhone")
        engine.scheduleTransfers()

        for _ in 0..<80 {
            if engine.localItems["v1"]?.state == .ready && engine.localItems["v2"]?.state == .ready { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(engine.localItems["v1"]?.state, .ready)
        XCTAssertEqual(engine.localItems["v2"]?.state, .ready)
        XCTAssertEqual(trace.posterCount("v1"), 1)
        XCTAssertEqual(trace.posterCount("v2"), 1)
    }

    func testDeltaSyncPullsStagedCaptionsForReadyVideoAndReportsInventory() async throws {
        let trace = TransferTrace()
        let api = MockMirrorAPI(trace: trace)
        let files = DiskMirrorFileStore(rootURL: tempRoot)
        let payload = Data("already-on-ios-video".utf8)
        _ = try await files.appendMediaChunk(videoId: "iosOnly1234", ext: "mp4", data: payload, expectedOffset: 0)
        let finalFile = try await files.finalizeMedia(
            videoId: "iosOnly1234",
            title: "Old iOS Video",
            ext: "mp4",
            expectedSha256: sha256Hex(payload)
        )
        let existing = LocalItemRecord(
            videoId: "iosOnly1234",
            state: .ready,
            title: "Old iOS Video",
            sizeBytes: Int64(payload.count),
            contentSha256: sha256Hex(payload),
            downloadedBytes: Int64(payload.count),
            hasCaptions: false,
            hasSecondaryCaptions: false,
            localFileName: finalFile,
            updatedAt: 100
        )
        await files.saveLocalItem(existing)
        await files.saveState(PersistedMobileData(localItems: ["iosOnly1234": existing]))

        let primaryData = Data(#"{"videoId":"iosOnly1234","cues":[{"start":0,"end":1,"text":"Hello"}]}"#.utf8)
        let secondaryData = Data(#"{"videoId":"iosOnly1234","cues":[{"start":0,"end":1,"text":"你好"}]}"#.utf8)
        await api.setCaptions(primaryData, for: "iosOnly1234")
        await api.setSecondaryCaptions(secondaryData, for: "iosOnly1234")
        await api.setCaptionUpdates([
            RemoteCaptionUpdate(
                videoId: "iosOnly1234",
                subtitleLabel: "English",
                subtitleIsAuto: false,
                secondarySubtitleLabel: "简体中文 · CC",
                secondarySubtitleIsAuto: true,
                hasCaptions: true,
                hasSecondaryCaptions: true,
                captionsSha256: sha256Hex(primaryData),
                secondaryCaptionsSha256: sha256Hex(secondaryData),
                updatedAt: 200
            )
        ])

        let engine = makeEngine(api: api, files: files)
        await engine.hydrate()
        _ = try await engine.pairWith(host: "192.168.1.50", port: 32783, code: "1234", deviceName: "Test iPhone")

        XCTAssertEqual(trace.mediaCount("iosOnly1234"), 0)
        let updated = engine.localItems["iosOnly1234"]
        XCTAssertEqual(updated?.hasCaptions, true)
        XCTAssertEqual(updated?.hasSecondaryCaptions, true)
        XCTAssertEqual(updated?.captionsSha256, sha256Hex(primaryData))
        XCTAssertEqual(updated?.secondaryCaptionsSha256, sha256Hex(secondaryData))
        XCTAssertNotNil(updated?.captionsFileName)
        XCTAssertNotNil(updated?.secondaryCaptionsFileName)

        let reported = await api.getLastReportedItems()
        XCTAssertEqual(reported?.count, 1)
        XCTAssertEqual(reported?.first?.videoId, "iosOnly1234")
        XCTAssertEqual(reported?.first?.hasCaptions, true)
        XCTAssertEqual(reported?.first?.hasSecondaryCaptions, true)
        XCTAssertEqual(reported?.first?.captionsSha256, sha256Hex(primaryData))
        XCTAssertEqual(reported?.first?.secondaryCaptionsSha256, sha256Hex(secondaryData))
    }
}

private func sha256Hex(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
