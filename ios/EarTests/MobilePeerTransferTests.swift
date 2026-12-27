import Foundation
import XCTest
@testable import Ear

private actor MockMobilePeerAPI: MirrorAPIClientProtocol {
    var groupId = "grp_m3"
    var groupName = "Study Devices"
    var groupSecret = "grp_secret_m3_peer_transfer_0123456789ab"
    var hostMember: GroupMember
    var members: [GroupMember]
    var libraryByDeviceId: [String: [RemoteCatalogItem]] = [:]
    var mediaByVideoId: [String: Data] = [:]
    var captionsByVideoId: [String: Data] = [:]
    var offlineDeviceIds: Set<String> = []
    var fetchedMediaVideoIds: [String] = []

    init(ipadOnline: Bool = false) {
        let hubEp = DeviceEndpoint(kind: .lan, scheme: "http", host: "192.168.1.50", port: 32783)
        let ipadEp = DeviceEndpoint(kind: .lan, scheme: "http", host: "192.168.1.60", port: 32790)
        self.hostMember = GroupMember(
            id: "hub-mac",
            name: "Yule's Mac",
            role: .hub,
            endpoints: [hubEp],
            joinedAt: 100,
            lastSeenAt: 200,
            online: true
        )
        let ipadMember = GroupMember(
            id: "ipad-peer",
            name: "Yule's iPad",
            role: .mobile,
            endpoints: [ipadEp],
            joinedAt: 110,
            lastSeenAt: 200,
            online: ipadOnline,
            inventory: [
                DeviceInventoryItem(
                    videoId: "peer_vid_1",
                    title: "iPad Lesson 1",
                    durationMs: 180_000,
                    hasCaptions: true,
                    updatedAt: 500
                ),
                DeviceInventoryItem(
                    videoId: "peer_vid_2",
                    title: "iPad Lesson 2",
                    durationMs: 240_000,
                    hasCaptions: false,
                    updatedAt: 600
                )
            ],
            inventoryUpdatedAt: 600
        )
        self.members = [
            hostMember,
            GroupMember(id: "iphone-self", name: "Yule's iPhone", role: .mobile, joinedAt: 120, lastSeenAt: 200, online: true),
            ipadMember
        ]
        if !ipadOnline {
            self.offlineDeviceIds.insert("ipad-peer")
        }
    }

    func setLibrary(_ items: [RemoteCatalogItem], forDevice deviceId: String) {
        libraryByDeviceId[deviceId] = items
    }

    func setMedia(_ data: Data, for videoId: String) {
        mediaByVideoId[videoId] = data
    }

    func setCaptions(_ data: Data, for videoId: String) {
        captionsByVideoId[videoId] = data
    }

    func setOffline(_ offline: Bool, forDevice deviceId: String) {
        if offline {
            offlineDeviceIds.insert(deviceId)
        } else {
            offlineDeviceIds.remove(deviceId)
        }
        if let idx = members.firstIndex(where: { $0.id == deviceId }) {
            members[idx].online = !offline
        }
    }

    func getFetchedMediaVideoIds() -> [String] {
        fetchedMediaVideoIds
    }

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

    // Group v2 API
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
            deviceId: deviceId ?? "iphone-self",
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
        if offlineDeviceIds.contains(mac.id) {
            throw MirrorAPIError.unreachable("Offline")
        }
        let ep = mac.resolvedEndpoints.first ?? DeviceEndpoint(kind: .lan, host: mac.host, port: mac.port)
        let resp = GroupLibraryResponse(
            groupId: groupId,
            deviceId: mac.id,
            deviceName: mac.name,
            items: libraryByDeviceId[mac.id] ?? [],
            captionUpdates: []
        )
        return (resp, ep)
    }

    func syncGroup(
        mac: PairedMac,
        auth: GroupAuthContext,
        request: GroupSyncRequest
    ) async throws -> (response: GroupSyncResponse, endpoint: DeviceEndpoint) {
        if offlineDeviceIds.contains(mac.id) {
            throw MirrorAPIError.unreachable("Offline")
        }
        let ep = mac.resolvedEndpoints.first ?? DeviceEndpoint(kind: .lan, host: mac.host, port: mac.port)
        let resp = GroupSyncResponse(
            ok: true,
            groupId: groupId,
            groupName: groupName,
            keyVersion: 1,
            hostDevice: members.first(where: { $0.id == mac.id }),
            members: members,
            revocations: [],
            libraryCount: libraryByDeviceId[mac.id]?.count ?? 0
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
        if offlineDeviceIds.contains(mac.id) {
            throw MirrorAPIError.unreachable("Offline")
        }
        fetchedMediaVideoIds.append(videoId)
        guard let full = mediaByVideoId[videoId] else {
            throw MirrorAPIError.httpError(status: 404, detail: nil)
        }
        return full.subdata(in: Int(start)..<Int(end + 1))
    }

    func fetchGroupCaptions(mac: PairedMac, auth: GroupAuthContext, videoId: String) async throws -> Data? {
        if offlineDeviceIds.contains(mac.id) {
            throw MirrorAPIError.unreachable("Offline")
        }
        return captionsByVideoId[videoId]
    }
}

@MainActor
final class MobilePeerTransferTests: XCTestCase {
    private var tempRoot: URL!

    override func setUp() {
        super.setUp()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("EarMobilePeerTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        super.tearDown()
    }

    func testDataSourceReadyCatalogJoinAndStudySync() async throws {
        let api = MockMobilePeerAPI(ipadOnline: false)
        let files = DiskMirrorFileStore(rootURL: tempRoot)
        let tokens = InMemoryTokenStore()
        let engine = MirrorEngine(
            api: api,
            files: files,
            tokens: tokens,
            enableBonjour: false,
            enablePeerServer: false,
            posterFrameExtractor: { _ in nil }
        )
        await engine.hydrate()
        _ = try await engine.joinGroup(host: "192.168.1.50", port: 32783, code: "4829", deviceName: "Yule's iPhone")

        // Seed a ready local video + a partial local video.
        let mediaBytes = Data("local-ready-mp4".utf8)
        let mediaSha = GroupCrypto.sha256Hex(mediaBytes)
        _ = try await files.appendMediaChunk(videoId: "vid_local", ext: "mp4", data: mediaBytes, expectedOffset: 0)
        let finalMediaName = try await files.finalizeMedia(videoId: "vid_local", title: "Local Ready", ext: "mp4", expectedSha256: mediaSha)
        let capName = try await files.writeCaptions(
            videoId: "vid_local",
            title: "Local Ready",
            data: Data(#"{"videoId":"vid_local","cues":[]}"#.utf8)
        )
        engine.localItems["vid_local"] = LocalItemRecord(
            videoId: "vid_local",
            state: .ready,
            title: "Local Ready",
            sizeBytes: Int64(mediaBytes.count),
            contentSha256: mediaSha,
            downloadedBytes: Int64(mediaBytes.count),
            hasCaptions: true,
            localFileName: finalMediaName,
            captionsFileName: capName,
            updatedAt: 900
        )
        engine.localItems["vid_partial"] = LocalItemRecord(
            videoId: "vid_partial",
            state: .partial,
            title: "Partial Video",
            sizeBytes: 1000,
            downloadedBytes: 200,
            updatedAt: 950
        )

        // 1. readyCatalogItems() only exposes .ready items with localFileName.
        let catalog = engine.readyCatalogItems()
        XCTAssertEqual(catalog.map(\.videoId), ["vid_local"])
        XCTAssertEqual(catalog.first?.sizeBytes, Int64(mediaBytes.count))
        XCTAssertTrue(catalog.first?.hasCaptions == true)

        let mediaInfo = engine.mediaFileInfo(videoId: "vid_local")
        XCTAssertNotNil(mediaInfo)
        XCTAssertEqual(mediaInfo?.contentSha256, mediaSha)
        XCTAssertNotNil(engine.captionsFileURL(videoId: "vid_local", secondary: false))
        XCTAssertNil(engine.mediaFileInfo(videoId: "vid_partial"))

        // 2. handleIncomingGroupJoin adds new iPad Mini and returns groupSecret + members.
        let newEp = DeviceEndpoint(kind: .lan, host: "192.168.1.77", port: 32791)
        let joinResp = try XCTUnwrap(
            engine.handleIncomingGroupJoin(
                deviceId: "ipad-mini",
                deviceName: "iPad Mini",
                role: .mobile,
                endpoints: [newEp]
            )
        )
        XCTAssertEqual(joinResp.groupId, "grp_m3")
        XCTAssertEqual(joinResp.groupSecret, "grp_secret_m3_peer_transfer_0123456789ab")
        XCTAssertEqual(joinResp.deviceId, "ipad-mini")
        XCTAssertTrue(joinResp.members.contains(where: { $0.id == "ipad-mini" }))
        XCTAssertTrue(engine.onlinePeerIds.contains("ipad-mini"))

        // 3. handleIncomingStudySync merges CRDT state into study.json & studyProgress.
        let nowSec = Int64(Date().timeIntervalSince1970)
        let incomingStudy = SyncedStudyState(
            videoId: "vid_local",
            progress: StudyProgressRecord(
                positionSec: 125.0,
                durationSec: 300.0,
                sentenceIndex: 12,
                totalSentences: 30,
                updatedAt: nowSec,
                deviceId: "ipad-mini",
                deviceName: "iPad Mini"
            ),
            bookmarks: ["12": BoolPresenceRecord(present: true, updatedAt: nowSec)],
            notes: ["12": NoteRecord(text: "peer note", deleted: false, updatedAt: nowSec)],
            updatedAt: nowSec
        )
        let syncResp = engine.handleIncomingStudySync(
            request: StudySyncRequest(since: 0, states: [incomingStudy])
        )
        XCTAssertTrue(syncResp.ok)
        XCTAssertEqual(syncResp.states.map(\.videoId), ["vid_local"])
        XCTAssertEqual(engine.studyProgress["vid_local"]?.lastPositionSec, 125.0)
        let persistedStudy = await engine.loadStudyState(for: "vid_local")
        XCTAssertEqual(persistedStudy.bookmarkedIndices, [12])
        XCTAssertEqual(persistedStudy.notes, [12: "peer note"])
    }

    func testMobilePeersAreNotAutoMirrored() async throws {
        let api = MockMobilePeerAPI(ipadOnline: true)
        let peerBytes = Data("ipad-only-video".utf8)
        let peerSha = GroupCrypto.sha256Hex(peerBytes)
        await api.setLibrary([
            RemoteCatalogItem(
                videoId: "peer_vid_1",
                title: "iPad Lesson 1",
                durationMs: 180_000,
                sizeBytes: Int64(peerBytes.count),
                contentSha256: peerSha,
                updatedAt: 500
            )
        ], forDevice: "ipad-peer")
        await api.setMedia(peerBytes, for: "peer_vid_1")

        let files = DiskMirrorFileStore(rootURL: tempRoot)
        let tokens = InMemoryTokenStore()
        let engine = MirrorEngine(
            api: api,
            files: files,
            tokens: tokens,
            enableBonjour: false,
            enablePeerServer: false,
            posterFrameExtractor: { _ in nil }
        )
        await engine.hydrate()
        _ = try await engine.joinGroup(host: "192.168.1.50", port: 32783, code: "4829", deviceName: "Yule's iPhone")
        await engine.pollAllMacs()
        engine.scheduleTransfers()
        try await Task.sleep(for: .milliseconds(80))

        XCTAssertTrue(engine.isMobilePeerOnline("ipad-peer"))
        XCTAssertNil(engine.localItems["peer_vid_1"])
        let fetched = await api.getFetchedMediaVideoIds()
        XCTAssertTrue(fetched.isEmpty, "Mobile peer videos must never be auto-mirrored without explicit user pull")
    }

    func testOnDemandPullOfflineQueuesAndAutoStartsWhenPeerComesOnline() async throws {
        let api = MockMobilePeerAPI(ipadOnline: false)
        let peerBytes = Data("on-demand-ipad-video-bytes".utf8)
        let peerSha = GroupCrypto.sha256Hex(peerBytes)
        await api.setLibrary([
            RemoteCatalogItem(
                videoId: "peer_vid_1",
                title: "iPad Lesson 1",
                durationMs: 180_000,
                sizeBytes: Int64(peerBytes.count),
                contentSha256: peerSha,
                updatedAt: 500
            )
        ], forDevice: "ipad-peer")
        await api.setMedia(peerBytes, for: "peer_vid_1")

        let files = DiskMirrorFileStore(rootURL: tempRoot)
        let tokens = InMemoryTokenStore()
        let engine = MirrorEngine(
            api: api,
            files: files,
            tokens: tokens,
            enableBonjour: false,
            enablePeerServer: false,
            posterFrameExtractor: { _ in nil }
        )
        await engine.hydrate()
        _ = try await engine.joinGroup(host: "192.168.1.50", port: 32783, code: "4829", deviceName: "Yule's iPhone")

        // iPad is offline -> pull queues PendingPeerPull and returns .waitingForPeerOnline.
        let offlineOutcome = await engine.pullVideoFromMobilePeer(videoId: "peer_vid_1", peerId: "ipad-peer")
        XCTAssertEqual(offlineOutcome, .waitingForPeerOnline(peerName: "Yule's iPad"))
        XCTAssertTrue(engine.hasPendingPull(videoId: "peer_vid_1", peerId: "ipad-peer"))
        XCTAssertNil(engine.localItems["peer_vid_1"])

        // iPad opens Ear and appears via Bonjour -> pending pull flushes & downloads automatically!
        await api.setOffline(false, forDevice: "ipad-peer")
        let bonjourEp = DeviceEndpoint(kind: .bonjour, scheme: "http", host: "192.168.1.60", port: 32790)
        engine.applyBonjourPeers(["ipad-peer": [bonjourEp]])

        for _ in 0..<40 {
            if engine.localItems["peer_vid_1"]?.state == .ready { break }
            try await Task.sleep(for: .milliseconds(25))
        }

        XCTAssertEqual(engine.localItems["peer_vid_1"]?.state, .ready)
        XCTAssertFalse(engine.hasPendingPull(videoId: "peer_vid_1", peerId: "ipad-peer"))

        // Pulling again after ready returns .alreadyReady.
        let alreadyOutcome = await engine.pullVideoFromMobilePeer(videoId: "peer_vid_1", peerId: "ipad-peer")
        XCTAssertEqual(alreadyOutcome, .alreadyReady)
    }

    func testHandoffFallsBackToOnlineMobilePeerWhenHubsAreOffline() async throws {
        let api = MockMobilePeerAPI(ipadOnline: true)
        let peerBytes = Data("handoff-peer-stream-bytes".utf8)
        let peerSha = GroupCrypto.sha256Hex(peerBytes)
        let peerCaps = Data(#"{"videoId":"peer_vid_1","title":"iPad Lesson 1","cues":[{"startMs":0,"endMs":1500,"text":"From iPad peer"}]}"#.utf8)
        await api.setLibrary([
            RemoteCatalogItem(
                videoId: "peer_vid_1",
                title: "iPad Lesson 1",
                durationMs: 180_000,
                sizeBytes: Int64(peerBytes.count),
                contentSha256: peerSha,
                hasCaptions: true,
                updatedAt: 500
            )
        ], forDevice: "ipad-peer")
        await api.setMedia(peerBytes, for: "peer_vid_1")
        await api.setCaptions(peerCaps, for: "peer_vid_1")

        let files = DiskMirrorFileStore(rootURL: tempRoot)
        let tokens = InMemoryTokenStore()
        let engine = MirrorEngine(
            api: api,
            files: files,
            tokens: tokens,
            enableBonjour: false,
            enablePeerServer: false,
            posterFrameExtractor: { _ in nil }
        )
        await engine.hydrate()
        _ = try await engine.joinGroup(host: "192.168.1.50", port: 32783, code: "4829", deviceName: "Yule's iPhone")

        // Take the Mac Hub completely offline; keep iPad online.
        await api.setOffline(true, forDevice: "hub-mac")
        await engine.pollAllMacs()
        XCTAssertTrue(engine.onlineMacIds.isEmpty)
        XCTAssertTrue(engine.isMobilePeerOnline("ipad-peer"))

        let nowSec = Int64(Date().timeIntervalSince1970)
        let ipadSession = NowPlayingPresence(
            deviceId: "ipad-peer",
            deviceName: "Yule's iPad",
            role: .mobile,
            videoId: "peer_vid_1",
            title: "iPad Lesson 1",
            positionSec: 64.0,
            durationSec: 180.0,
            isPlaying: true,
            updatedAt: nowSec
        )

        let rawTarget = await engine.prepareHandoffPlayback(for: ipadSession)
        let target = try XCTUnwrap(rawTarget)
        XCTAssertTrue(target.isStreaming)
        XCTAssertEqual(target.positionSec, 64.0)
        XCTAssertEqual(target.captions?.sentences.first?.text, "From iPad peer")
        if case .remoteStream(let url, let headers, let sourceId) = target.source {
            XCTAssertEqual(sourceId, "ipad-peer")
            XCTAssertTrue(url.absoluteString.contains("192.168.1.60:32790"))
            XCTAssertTrue(url.absoluteString.hasSuffix("/v2/videos/peer_vid_1/media"))
            XCTAssertEqual(headers["X-Ear-Group-Id"], "grp_m3")
            XCTAssertNotNil(headers["X-Ear-Signature"])
        } else {
            XCTFail("Expected .remoteStream from online mobile peer when all hubs are offline")
        }

        // Background on-demand pull triggered by handoff completes the local copy.
        for _ in 0..<40 {
            if engine.localItems["peer_vid_1"]?.state == .ready { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(engine.localItems["peer_vid_1"]?.state, .ready)
    }
}
