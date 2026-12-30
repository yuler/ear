import Foundation
import XCTest
@testable import Ear

private actor MockHandoffSyncAPI: MirrorAPIClientProtocol {
    var groupId = "grp_study"
    var groupName = "Study Group"
    var groupSecret = "grp_secret_m2_study_sync_0123456789abcdef"
    var hostMember: GroupMember
    var members: [GroupMember]
    var libraryByHub: [String: [RemoteCatalogItem]] = [:]
    var mediaByVideoId: [String: Data] = [:]
    var captionsByVideoId: [String: Data] = [:]
    var remoteStudyStates: [String: SyncedStudyState] = [:]
    var activeSessionsToReturn: [NowPlayingPresence]? = nil
    var receivedStudyRequests: [StudySyncRequest] = []
    var receivedSyncRequests: [GroupSyncRequest] = []

    init() {
        let ep = DeviceEndpoint(kind: .lan, scheme: "http", host: "192.168.1.50", port: 32783)
        self.hostMember = GroupMember(
            id: "hub-mac",
            name: "Yule's MacBook",
            role: .hub,
            endpoints: [ep],
            joinedAt: 100,
            lastSeenAt: 200,
            online: true
        )
        self.members = [
            hostMember,
            GroupMember(id: "ios-self", name: "Yule's iPhone", role: .mobile, joinedAt: 120, lastSeenAt: 200, online: true)
        ]
    }

    func setLibrary(_ items: [RemoteCatalogItem], forHub hubId: String) { libraryByHub[hubId] = items }
    func setMedia(_ data: Data, for videoId: String) { mediaByVideoId[videoId] = data }
    func setCaptions(_ data: Data, for videoId: String) { captionsByVideoId[videoId] = data }
    func setRemoteStudyState(_ state: SyncedStudyState) { remoteStudyStates[state.videoId] = state }
    func setActiveSessions(_ sessions: [NowPlayingPresence]?) { activeSessionsToReturn = sessions }

    // Legacy v1 stubs
    func pair(host: String, port: Int, code: String, deviceName: String, deviceId: String?) async throws -> PairResponse {
        throw MirrorAPIError.httpError(status: 404, detail: nil)
    }
    func fetchLibrary(mac: PairedMac, token: String) async throws -> CatalogResponse {
        throw MirrorAPIError.httpError(status: 404, detail: nil)
    }
    func fetchMediaRange(mac: PairedMac, token: String, videoId: String, start: Int64, end: Int64, options: MediaRangeOptions) async throws -> Data {
        throw MirrorAPIError.httpError(status: 404, detail: nil)
    }
    func fetchCaptions(mac: PairedMac, token: String, videoId: String) async throws -> Data? { nil }
    func fetchPoster(mac: PairedMac, token: String, videoId: String) async throws -> Data? { nil }
    func fetchThumbnail(urlString: String) async -> Data? { nil }
    func reportStatus(mac: PairedMac, token: String, syncedCount: Int, totalCount: Int, background: Bool, items: [DeviceInventoryItem]?) async {}
    func unpair(mac: PairedMac, token: String) async {}

    // Group v2 + M2 Study Sync
    func joinGroup(
        endpoints: [DeviceEndpoint],
        code: String,
        deviceName: String,
        deviceId: String?,
        selfEndpoints: [DeviceEndpoint]
    ) async throws -> (response: GroupJoinResponse, endpoint: DeviceEndpoint) {
        let ep = endpoints.first ?? DeviceEndpoint(kind: .lan, host: "192.168.1.50", port: 32783)
        let resp = GroupJoinResponse(
            groupId: groupId,
            groupName: groupName,
            groupSecret: groupSecret,
            keyVersion: 1,
            deviceId: deviceId ?? "ios-self",
            hostDevice: hostMember,
            members: members,
            revocations: []
        )
        return (resp, ep)
    }

    func fetchGroupLibrary(
        mac: PairedMac,
        auth: GroupAuthContext
    ) async throws -> (response: GroupLibraryResponse, endpoint: DeviceEndpoint) {
        let ep = mac.resolvedEndpoints.first ?? DeviceEndpoint(kind: .lan, host: mac.host, port: mac.port)
        let resp = GroupLibraryResponse(
            groupId: groupId,
            deviceId: mac.id,
            deviceName: mac.name,
            items: libraryByHub[mac.id] ?? [],
            captionUpdates: []
        )
        return (resp, ep)
    }

    func syncGroup(
        mac: PairedMac,
        auth: GroupAuthContext,
        request: GroupSyncRequest
    ) async throws -> (response: GroupSyncResponse, endpoint: DeviceEndpoint) {
        receivedSyncRequests.append(request)
        let ep = mac.resolvedEndpoints.first ?? DeviceEndpoint(kind: .lan, host: mac.host, port: mac.port)
        let resp = GroupSyncResponse(
            ok: true,
            groupId: groupId,
            groupName: groupName,
            keyVersion: 1,
            hostDevice: hostMember,
            members: members,
            revocations: [],
            libraryCount: libraryByHub[mac.id]?.count ?? 0,
            activeSessions: activeSessionsToReturn
        )
        return (resp, ep)
    }

    func fetchGroupMediaRange(
        mac: PairedMac,
        auth: GroupAuthContext,
        videoId: String,
        start: Int64,
        end: Int64,
        options: MediaRangeOptions
    ) async throws -> Data {
        guard let full = mediaByVideoId[videoId] else {
            // Simulate an in-flight large transfer so the background download loop
            // does not mark the mock hub offline before Handoff assertions run.
            try await Task.sleep(for: .seconds(10))
            throw CancellationError()
        }
        return full.subdata(in: Int(start)..<Int(end + 1))
    }

    func fetchGroupCaptions(mac: PairedMac, auth: GroupAuthContext, videoId: String) async throws -> Data? {
        captionsByVideoId[videoId]
    }

    func syncStudyStates(
        to mac: PairedMac,
        auth: GroupAuthContext,
        request: StudySyncRequest
    ) async throws -> StudySyncResponse {
        receivedStudyRequests.append(request)
        for incoming in request.states {
            if let existing = remoteStudyStates[incoming.videoId] {
                remoteStudyStates[incoming.videoId] = StudyStateMerge.merge(existing, incoming)
            } else {
                remoteStudyStates[incoming.videoId] = incoming
            }
        }
        return StudySyncResponse(
            ok: true,
            serverTime: 1_735_240_999,
            states: Array(remoteStudyStates.values)
        )
    }
}

@MainActor
final class HandoffPlaybackTests: XCTestCase {
    private var tempRoot: URL!

    override func setUp() {
        super.setUp()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("EarHandoffTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        super.tearDown()
    }

    func testPrepareHandoffPlaybackLocalReadyVsStreamingWithBackgroundDownload() async throws {
        let api = MockHandoffSyncAPI()
        let videoBytes = Data("handoff-ready-video-bytes".utf8)
        let videoSha = GroupCrypto.sha256Hex(videoBytes)
        let streamCaps = Data(#"{"videoId":"vid_stream","title":"Stream Lesson","cues":[{"startMs":0,"endMs":2000,"text":"Streamed caption line"}]}"#.utf8)

        await api.setLibrary([
            RemoteCatalogItem(
                videoId: "vid_ready",
                title: "Local Ready Lesson",
                durationMs: 300_000,
                sizeBytes: Int64(videoBytes.count),
                contentSha256: videoSha,
                updatedAt: 1000
            ),
            RemoteCatalogItem(
                videoId: "vid_stream",
                title: "Stream Lesson",
                durationMs: 600_000,
                sizeBytes: 50_000_000,
                hasCaptions: true,
                updatedAt: 1100
            )
        ], forHub: "hub-mac")
        await api.setMedia(videoBytes, for: "vid_ready")
        await api.setCaptions(streamCaps, for: "vid_stream")

        let nowSec = Int64(Date().timeIntervalSince1970)
        await api.setActiveSessions([
            NowPlayingPresence(
                deviceId: "hub-mac",
                deviceName: "Yule's MacBook",
                role: .hub,
                videoId: "vid_stream",
                title: "Stream Lesson",
                positionSec: 222.5,
                durationSec: 600.0,
                isPlaying: true,
                updatedAt: nowSec
            ),
            NowPlayingPresence(
                deviceId: "ios-self",
                deviceName: "Yule's iPhone",
                role: .mobile,
                videoId: "vid_ready",
                title: "Local Ready Lesson",
                positionSec: 10,
                durationSec: 300,
                isPlaying: true,
                updatedAt: nowSec
            )
        ])

        await api.setRemoteStudyState(
            SyncedStudyState(
                videoId: "vid_ready",
                progress: StudyProgressRecord(
                    positionSec: 88.0,
                    durationSec: 300.0,
                    sentenceIndex: 7,
                    totalSentences: 40,
                    updatedAt: nowSec,
                    deviceId: "hub-mac",
                    deviceName: "Yule's MacBook"
                ),
                bookmarks: ["7": BoolPresenceRecord(present: true, updatedAt: nowSec)],
                notes: ["7": NoteRecord(text: "synced from mac", deleted: false, updatedAt: nowSec)],
                updatedAt: nowSec
            )
        )

        let files = DiskMirrorFileStore(rootURL: tempRoot)
        let tokens = InMemoryTokenStore()
        // Pre-seed device-local blocker preference for vid_ready to prove sync preserves it.
        let seededStudy = VideoStudyState(
            blockerEnabled: true,
            blockerRect: SubtitleBlockerRect(x: 8, y: 74, width: 84, height: 16)
        )
        await files.saveStudyState(videoId: "vid_ready", state: seededStudy)

        let engine = MirrorEngine(
            api: api,
            files: files,
            tokens: tokens,
            enableBonjour: false,
            posterFrameExtractor: { _ in nil }
        )
        await engine.hydrate()
        _ = try await engine.joinGroup(host: "192.168.1.50", port: 32783, code: "4829", deviceName: "Yule's iPhone")

        // Active sessions exclude self and keep hub-mac.
        XCTAssertEqual(engine.remoteActiveSessions.map(\.deviceId), ["hub-mac"])

        // Remote study state merged into study.json + studyProgress while keeping blockerEnabled.
        let mergedLocal = await engine.loadStudyState(for: "vid_ready")
        XCTAssertTrue(mergedLocal.blockerEnabled)
        XCTAssertEqual(mergedLocal.bookmarkedIndices, [7])
        XCTAssertEqual(mergedLocal.notes, [7: "synced from mac"])
        XCTAssertEqual(engine.studyProgress["vid_ready"]?.lastPositionSec, 88.0)

        let syncedNotice = await engine.syncedStudyNotice(for: "vid_ready")
        XCTAssertEqual(syncedNotice?.deviceName, "Yule's MacBook")
        XCTAssertEqual(syncedNotice?.positionSec, 88.0)

        // Case 1: Uncached video -> Stream-then-Mirror returns signed remoteStream, fetches captions, & prioritizes download!
        let streamSession = try XCTUnwrap(engine.remoteActiveSessions.first)
        let rawStreamTarget = await engine.prepareHandoffPlayback(for: streamSession)
        let streamTarget = try XCTUnwrap(rawStreamTarget)
        XCTAssertTrue(streamTarget.isStreaming)
        XCTAssertEqual(streamTarget.positionSec, 222.5)
        XCTAssertEqual(streamTarget.captions?.sentences.first?.text, "Streamed caption line")
        XCTAssertTrue(engine.priorityQueue.contains("vid_stream"))
        if case .remoteStream(let url, let headers, let hubId) = streamTarget.source {
            XCTAssertEqual(hubId, "hub-mac")
            XCTAssertTrue(url.absoluteString.hasSuffix("/v2/videos/vid_stream/media"))
            XCTAssertEqual(headers["X-Ear-Group-Id"], "grp_study")
            XCTAssertEqual(headers["X-Ear-Device-Id"], "ios-self")
            XCTAssertNotNil(headers["X-Ear-Timestamp"])
            XCTAssertNotNil(headers["X-Ear-Nonce"])
            XCTAssertNotNil(headers["X-Ear-Signature"])
        } else {
            XCTFail("Expected .remoteStream for uncached handoff target")
        }

        // Case 2: Once vid_ready finishes downloading locally -> Handoff chooses .localFile!
        for _ in 0..<40 {
            if engine.localItems["vid_ready"]?.state == .ready { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(engine.localItems["vid_ready"]?.state, .ready)

        let readySession = NowPlayingPresence(
            deviceId: "hub-mac",
            deviceName: "Yule's MacBook",
            role: .hub,
            videoId: "vid_ready",
            title: "Local Ready Lesson",
            positionSec: 45.0,
            durationSec: 300.0,
            isPlaying: true,
            updatedAt: nowSec
        )
        let rawLocalTarget = await engine.prepareHandoffPlayback(for: readySession)
        let localTarget = try XCTUnwrap(rawLocalTarget)
        XCTAssertFalse(localTarget.isStreaming)
        XCTAssertEqual(localTarget.positionSec, 45.0)
        if case .localFile(let fileURL) = localTarget.source {
            XCTAssertTrue(fileURL.isFileURL)
        } else {
            XCTFail("Expected .localFile when video is already ready locally")
        }
    }
}
