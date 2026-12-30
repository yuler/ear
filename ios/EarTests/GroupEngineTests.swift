import CryptoKit
import XCTest
@testable import Ear

private actor MockGroupAPI: MirrorAPIClientProtocol {
    var groupId = "grp_home"
    var groupName = "Home Group"
    var groupSecret = "grp_secret_0123456789abcdef0123456789"
    var hostMember: GroupMember
    var members: [GroupMember] = []
    var revocations: [RevokedDevice] = []
    var libraryByHub: [String: [RemoteCatalogItem]] = [:]
    var mediaByVideoId: [String: Data] = [:]
    var captionsByVideoId: [String: Data] = [:]
    var postersByVideoId: [String: Data] = [:]
    var deletedVideos: [(hubId: String, videoId: String)] = []
    var revokedTargets: [String] = []
    var shouldReturnRevoked = false

    init() {
        let ep = DeviceEndpoint(kind: .lan, scheme: "http", host: "192.168.1.42", port: 32783)
        self.hostMember = GroupMember(
            id: "hub-1",
            name: "Home Mac",
            role: .hub,
            endpoints: [ep],
            joinedAt: 100,
            lastSeenAt: 200,
            online: true
        )
        self.members = [
            hostMember,
            GroupMember(id: "mob-1", name: "Test iPhone", role: .mobile, joinedAt: 150, lastSeenAt: 200, online: true)
        ]
    }

    func setLibrary(_ items: [RemoteCatalogItem], forHub hubId: String) { libraryByHub[hubId] = items }
    func setMedia(_ data: Data, for videoId: String) { mediaByVideoId[videoId] = data }
    func setCaptions(_ data: Data, for videoId: String) { captionsByVideoId[videoId] = data }
    func setPoster(_ data: Data, for videoId: String) { postersByVideoId[videoId] = data }
    func addMember(_ member: GroupMember) { members.append(member) }
    func setShouldReturnRevoked(_ value: Bool) { shouldReturnRevoked = value }
    func getDeletedVideos() -> [(hubId: String, videoId: String)] { deletedVideos }
    func getRevokedTargets() -> [String] { revokedTargets }

    // Legacy v1 stubs (unused in Group tests)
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
        guard code == "4829" else { throw MirrorAPIError.invalidCode(attemptsRemaining: 2) }
        let chosen = endpoints.first ?? DeviceEndpoint(kind: .lan, host: "192.168.1.42", port: 32783)
        let resp = GroupJoinResponse(
            groupId: groupId,
            groupName: groupName,
            groupSecret: groupSecret,
            keyVersion: 1,
            deviceId: deviceId ?? "mob-1",
            hostDevice: hostMember,
            members: members,
            revocations: revocations
        )
        return (resp, chosen)
    }

    func fetchGroupLibrary(
        mac: PairedMac,
        auth: GroupAuthContext
    ) async throws -> (response: GroupLibraryResponse, endpoint: DeviceEndpoint) {
        if shouldReturnRevoked { throw MirrorAPIError.revoked }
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
        if shouldReturnRevoked { throw MirrorAPIError.revoked }
        let ep = mac.resolvedEndpoints.first ?? DeviceEndpoint(kind: .lan, host: mac.host, port: mac.port)
        let resp = GroupSyncResponse(
            ok: true,
            groupId: groupId,
            groupName: groupName,
            keyVersion: 1,
            members: members,
            revocations: revocations,
            libraryCount: libraryByHub[mac.id]?.count ?? 0
        )
        return (resp, ep)
    }

    func revokeGroupDevice(
        mac: PairedMac,
        auth: GroupAuthContext,
        targetDeviceId: String
    ) async throws -> GroupRevokeResponse {
        revokedTargets.append(targetDeviceId)
        let entry = RevokedDevice(deviceId: targetDeviceId, revokedAt: 500, revokedBy: auth.deviceId, version: 1)
        revocations.append(entry)
        members.removeAll { $0.id == targetDeviceId }
        return GroupRevokeResponse(ok: true, revocations: revocations)
    }

    func deleteGroupVideo(
        mac: PairedMac,
        auth: GroupAuthContext,
        videoId: String
    ) async throws -> GroupDeleteVideoResponse {
        deletedVideos.append((mac.id, videoId))
        libraryByHub[mac.id]?.removeAll { $0.videoId == videoId }
        return GroupDeleteVideoResponse(ok: true, videoId: videoId, deleted: true)
    }

    func fetchGroupMediaRange(
        mac: PairedMac,
        auth: GroupAuthContext,
        videoId: String,
        start: Int64,
        end: Int64,
        options: MediaRangeOptions
    ) async throws -> Data {
        if shouldReturnRevoked { throw MirrorAPIError.revoked }
        guard let full = mediaByVideoId[videoId] else {
            throw MirrorAPIError.httpError(status: 404, detail: nil)
        }
        return full.subdata(in: Int(start)..<Int(end + 1))
    }

    func fetchGroupCaptions(mac: PairedMac, auth: GroupAuthContext, videoId: String) async throws -> Data? {
        captionsByVideoId[videoId]
    }

    func fetchGroupSecondaryCaptions(mac: PairedMac, auth: GroupAuthContext, videoId: String) async throws -> Data? {
        nil
    }

    func fetchGroupPoster(mac: PairedMac, auth: GroupAuthContext, videoId: String) async throws -> Data? {
        postersByVideoId[videoId]
    }
}

@MainActor
final class GroupEngineTests: XCTestCase {
    private var tempRoot: URL!

    override func setUp() {
        super.setUp()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("EarGroupTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        super.tearDown()
    }

    func testJoinGroupSyncMultiHubDownloadRevokeAndDeleteFromGroup() async throws {
        let api = MockGroupAPI()
        let videoBytes = Data("group-v2-video-bytes".utf8)
        let videoSha = GroupCrypto.sha256Hex(videoBytes)
        let capBytes = Data(#"{"videoId":"gvid1","title":"Group Lesson","cues":[{"startMs":0,"endMs":1000,"text":"Hello"}]}"#.utf8)
        let posterBytes = Data([0xFF, 0xD8, 0xFF, 0xD9])

        await api.setLibrary([
            RemoteCatalogItem(
                videoId: "gvid1",
                title: "Group Lesson",
                sizeBytes: Int64(videoBytes.count),
                contentSha256: videoSha,
                hasCaptions: true,
                hasPoster: true,
                updatedAt: 1000
            )
        ], forHub: "hub-1")
        await api.setMedia(videoBytes, for: "gvid1")
        await api.setCaptions(capBytes, for: "gvid1")
        await api.setPoster(posterBytes, for: "gvid1")

        let files = DiskMirrorFileStore(rootURL: tempRoot)
        let tokens = InMemoryTokenStore()
        let engine = MirrorEngine(
            api: api,
            files: files,
            tokens: tokens,
            enableBonjour: false,
            posterFrameExtractor: { _ in nil }
        )
        await engine.hydrate()

        let joinURL = "ear://group/join?v=2&host=192.168.1.42&port=32783&code=4829&name=Home%20Mac&gid=grp_home&ts=100.64.0.5"
        let payload = try XCTUnwrap(MirrorValidation.parseGroupJoinUrl(joinURL))
        let identity = try await engine.joinGroup(payload: payload, deviceName: "Test iPhone")

        XCTAssertEqual(identity.groupId, "grp_home")
        XCTAssertEqual(identity.groupName, "Home Group")
        XCTAssertEqual(tokens.loadGroupSecret(forGroupId: "grp_home"), "grp_secret_0123456789abcdef0123456789")
        XCTAssertEqual(engine.macs.map(\.id), ["hub-1"])
        XCTAssertEqual(engine.activeGroupRouteKind, .lan)

        // Wait for v2 transfer to finish.
        engine.scheduleTransfers()
        for _ in 0..<40 {
            if engine.localItems["gvid1"]?.state == .ready { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(engine.localItems["gvid1"]?.state, .ready)
        XCTAssertNotNil(engine.localItems["gvid1"]?.captionsFileName)
        XCTAssertNotNil(engine.localItems["gvid1"]?.thumbnailFileName)

        // Add second hub via Group gossip sync -> auto-hydrated into macs.
        let officeEp = DeviceEndpoint(kind: .tailscale, scheme: "http", host: "100.64.0.99", port: 32783)
        await api.addMember(
            GroupMember(id: "hub-2", name: "Office Mac", role: .hub, endpoints: [officeEp], joinedAt: 200, lastSeenAt: 300, online: true)
        )
        await engine.pollAllMacs()
        XCTAssertEqual(Set(engine.macs.map(\.id)), Set(["hub-1", "hub-2"]))

        // Manual WAN endpoint persistence.
        let manualEp = try XCTUnwrap(MirrorValidation.parseManualEndpoint("https://ear.example.com:8443"))
        engine.addManualEndpoint(manualEp)
        XCTAssertEqual(engine.group?.manualEndpoints, [manualEp])

        // Revoke hub-2 from Group.
        try await engine.revokeDevice(deviceId: "hub-2")
        let revokedTargets = await api.getRevokedTargets()
        XCTAssertEqual(revokedTargets, ["hub-2"])
        XCTAssertEqual(engine.macs.map(\.id), ["hub-1"])
        XCTAssertEqual(engine.localItems["gvid1"]?.state, .ready)

        // Delete video from Group calls DELETE /v2/videos/:id and removes local copy.
        await engine.deleteVideoFromGroup(videoId: "gvid1")
        let deleted = await api.getDeletedVideos()
        XCTAssertEqual(deleted.count, 1)
        XCTAssertEqual(deleted.first?.videoId, "gvid1")
        XCTAssertNil(engine.localItems["gvid1"])
    }

    func testSelfRevocationLeavesGroupWhilePreservingReadyMedia() async throws {
        let api = MockGroupAPI()
        let videoBytes = Data("keep-offline-video".utf8)
        let videoSha = GroupCrypto.sha256Hex(videoBytes)

        await api.setLibrary([
            RemoteCatalogItem(
                videoId: "keep1",
                title: "Keep Offline",
                sizeBytes: Int64(videoBytes.count),
                contentSha256: videoSha,
                updatedAt: 500
            )
        ], forHub: "hub-1")
        await api.setMedia(videoBytes, for: "keep1")

        let files = DiskMirrorFileStore(rootURL: tempRoot)
        let tokens = InMemoryTokenStore()
        let engine = MirrorEngine(
            api: api,
            files: files,
            tokens: tokens,
            enableBonjour: false,
            posterFrameExtractor: { _ in nil }
        )
        await engine.hydrate()
        _ = try await engine.joinGroup(host: "192.168.1.42", port: 32783, code: "4829", deviceName: "Test iPhone")

        engine.scheduleTransfers()
        for _ in 0..<40 {
            if engine.localItems["keep1"]?.state == .ready { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(engine.localItems["keep1"]?.state, .ready)

        // Server starts returning 401 revoked -> mobile leaves group cleanly, keeping ready files.
        await api.setShouldReturnRevoked(true)
        await engine.pollAllMacs()

        XCTAssertNil(engine.group)
        XCTAssertTrue(engine.macs.isEmpty)
        XCTAssertNil(tokens.loadGroupSecret(forGroupId: "grp_home"))
        XCTAssertEqual(engine.lastNotice, .revokedFromGroup(groupName: "Home Group"))
        XCTAssertEqual(engine.localItems["keep1"]?.state, .ready)
    }
}
