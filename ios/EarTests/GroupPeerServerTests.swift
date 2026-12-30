import Foundation
import XCTest
@testable import Ear

@MainActor
private final class MockGroupPeerDataSource: GroupPeerServerDataSource {
    var currentGroupIdentity: GroupIdentity?
    var currentGroupSecret: String?
    var currentNowPlaying: NowPlayingPresence?
    var currentActiveSessions: [NowPlayingPresence] = []
    var catalogItems: [CatalogItem] = []
    var mediaByVideoId: [String: (fileURL: URL, contentSha256: String?, mimeType: String)] = [:]
    var captionsByVideoId: [String: URL] = [:]
    var secondaryCaptionsByVideoId: [String: URL] = [:]
    var posterByVideoId: [String: URL] = [:]
    var lastJoinCaller: (deviceId: String, deviceName: String)?
    var lastSyncCallerId: String?

    func readyCatalogItems() -> [CatalogItem] { catalogItems }
    func mediaFileInfo(videoId: String) -> (fileURL: URL, contentSha256: String?, mimeType: String)? { mediaByVideoId[videoId] }
    func captionsFileURL(videoId: String, secondary: Bool) -> URL? {
        secondary ? secondaryCaptionsByVideoId[videoId] : captionsByVideoId[videoId]
    }
    func posterFileURL(videoId: String) -> URL? { posterByVideoId[videoId] }

    func handleIncomingGroupJoin(
        deviceId: String,
        deviceName: String,
        role: DeviceRole,
        endpoints: [DeviceEndpoint]
    ) -> GroupJoinResponse? {
        lastJoinCaller = (deviceId, deviceName)
        guard let id = currentGroupIdentity, let secret = currentGroupSecret else { return nil }
        return GroupJoinResponse(
            groupId: id.groupId,
            groupName: id.groupName,
            groupSecret: secret,
            keyVersion: id.keyVersion,
            deviceId: deviceId,
            hostDevice: GroupMember(id: id.selfDeviceId, name: id.selfDeviceName, role: id.selfRole),
            members: id.members,
            revocations: id.revocations
        )
    }

    func handleIncomingGroupSync(callerDeviceId: String, request: GroupSyncRequest) -> GroupSyncResponse? {
        lastSyncCallerId = callerDeviceId
        guard let id = currentGroupIdentity else { return nil }
        return GroupSyncResponse(
            ok: true,
            groupId: id.groupId,
            groupName: id.groupName,
            keyVersion: id.keyVersion,
            hostDevice: GroupMember(id: id.selfDeviceId, name: id.selfDeviceName, role: id.selfRole),
            members: id.members,
            revocations: id.revocations,
            libraryCount: catalogItems.count,
            activeSessions: currentActiveSessions
        )
    }

    func handleIncomingStudySync(request: StudySyncRequest) -> StudySyncResponse {
        StudySyncResponse(ok: true, serverTime: 1_735_200_500, states: request.states)
    }
}

final class GroupPeerServerTests: XCTestCase {
    private let groupId = "grp_peer_test"
    private let groupSecret = "super_secret_group_key_1234567890"
    private let hostDeviceId = "dev_iphone_host"
    private let peerDeviceId = "dev_ipad_peer"
    private let baseNow: Int64 = 1_735_200_000

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ear-peer-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func sign(
        method: String,
        path: String,
        body: Data = Data(),
        timestamp: Int64? = nil,
        nonce: String
    ) -> [String: String] {
        GroupCrypto.signRequest(
            method: method,
            path: path,
            body: body,
            groupId: groupId,
            deviceId: peerDeviceId,
            groupSecret: groupSecret,
            timestamp: timestamp ?? baseNow,
            nonce: nonce
        )
    }

    @MainActor
    private func makeServer() -> (GroupPeerHTTPServer, MockGroupPeerDataSource) {
        let source = MockGroupPeerDataSource()
        source.currentGroupIdentity = GroupIdentity(
            groupId: groupId,
            groupName: "Study Group",
            keyVersion: 2,
            selfDeviceId: hostDeviceId,
            selfDeviceName: "iPhone 16",
            selfRole: .mobile,
            members: [
                GroupMember(id: hostDeviceId, name: "iPhone 16", role: .mobile),
                GroupMember(id: peerDeviceId, name: "iPad Pro", role: .mobile)
            ]
        )
        source.currentGroupSecret = groupSecret
        return (GroupPeerHTTPServer(dataSource: source), source)
    }

    // MARK: - GroupPeerAuth

    func testAuthValidHMACCaseInsensitiveAndQueryStripping() {
        let cache = GroupPeerNonceCache()
        let body = Data(#"{"hello":"peer"}"#.utf8)
        let raw = sign(method: "post", path: "/v2/group/sync?foo=1", body: body, nonce: "n_ok_1")
        var mixed: [String: String] = [:]
        for (i, kv) in raw.enumerated() {
            mixed[i.isMultiple(of: 2) ? kv.key.lowercased() : kv.key.uppercased()] = kv.value
        }

        let res = GroupPeerAuth.verify(
            headers: mixed,
            method: "POST",
            path: "/v2/group/sync?bar=2",
            body: body,
            expectedGroupId: groupId,
            groupSecret: groupSecret,
            revocations: [],
            nonceCache: cache,
            now: baseNow + 15
        )
        guard case .success(let parsed) = res else { return XCTFail("Expected valid auth: \(res)") }
        XCTAssertEqual(parsed.groupId, groupId)
        XCTAssertEqual(parsed.deviceId, peerDeviceId)
    }

    func testAuthRejectsBadSigSkewReplayRevokedAndMismatch() {
        let cache = GroupPeerNonceCache()
        let body = Data(#"{"ok":true}"#.utf8)
        let headers = sign(method: "POST", path: "/v2/group/sync", body: body, nonce: "n_sec_1")
        func verify(_ hdrs: [String: String] = headers, _ b: Data = body, gid: String = groupId, rev: [RevokedDevice] = [], now: Int64 = baseNow) -> Result<GroupPeerSignedHeaders, GroupPeerAuthError> {
            GroupPeerAuth.verify(headers: hdrs, method: "POST", path: "/v2/group/sync", body: b, expectedGroupId: gid, groupSecret: groupSecret, revocations: rev, nonceCache: cache, now: now)
        }

        XCTAssertEqual(verify([:]), .failure(.missingHeaders))
        XCTAssertEqual(verify(gid: "grp_other"), .failure(.groupMismatch))
        XCTAssertEqual(verify(now: baseNow + 301), .failure(.invalidTimestamp))
        XCTAssertEqual(verify(now: baseNow - 301), .failure(.invalidTimestamp))
        let rev = [RevokedDevice(deviceId: peerDeviceId, revokedAt: baseNow - 5, revokedBy: hostDeviceId, version: 1)]
        XCTAssertEqual(verify(rev: rev), .failure(.deviceRevoked))
        XCTAssertEqual(verify(headers, Data(#"{"ok":false}"#.utf8)), .failure(.invalidSignature))

        XCTAssertNotNil(try? verify().get())
        XCTAssertEqual(verify(now: baseNow + 10), .failure(.replayDetected))
    }

    // MARK: - GroupPeerInviteGate

    func testInviteGateOneTimeExpiryLockoutAndClose() throws {
        let gate = GroupPeerInviteGate()
        let s1 = gate.open(host: "192.168.1.25", port: 49152, deviceName: "Yule iPhone", groupId: groupId, now: baseNow)
        let numeric = try XCTUnwrap(Int(s1.code))
        XCTAssertTrue((1000...9999).contains(numeric))
        XCTAssertEqual(s1.expiresAt, baseNow + 120)
        XCTAssertEqual(s1.attemptsRemaining, 5)

        let parsedURL = try XCTUnwrap(MirrorValidation.parseGroupJoinUrl(s1.joinURL))
        XCTAssertEqual(parsedURL.code, s1.code)
        XCTAssertEqual(parsedURL.groupId, groupId)
        XCTAssertEqual(parsedURL.primaryEndpoint?.port, 49152)

        // One-time use
        XCTAssertEqual(gate.verifyAndConsume(code: s1.code, now: baseNow + 5), .accepted)
        XCTAssertEqual(gate.verifyAndConsume(code: s1.code, now: baseNow + 6), .expired)

        // Expiry after 120s
        let s2 = gate.open(host: "10.0.0.5", port: 50000, deviceName: "iPhone", groupId: groupId, now: baseNow)
        XCTAssertEqual(gate.verifyAndConsume(code: s2.code, now: baseNow + 121), .expired)

        // 5-attempt lockout & close reset
        let s3 = gate.open(host: "10.0.0.5", port: 50000, deviceName: "iPhone", groupId: groupId, now: baseNow)
        let wrong = s3.code == "0000" ? "9999" : "0000"
        for expectedRemaining in stride(from: 4, through: 1, by: -1) {
            XCTAssertEqual(gate.verifyAndConsume(code: wrong, now: baseNow + 1), .invalidCode(attemptsRemaining: expectedRemaining))
        }
        XCTAssertEqual(gate.verifyAndConsume(code: wrong, now: baseNow + 2), .locked)
        XCTAssertEqual(gate.verifyAndConsume(code: s3.code, now: baseNow + 3), .locked)

        gate.close()
        XCTAssertNil(gate.currentSession(now: baseNow + 4))
        XCTAssertEqual(gate.verifyAndConsume(code: s3.code, now: baseNow + 4), .expired)
    }

    // MARK: - GroupPeerHTTPServer.routeRequest

    @MainActor
    func testRouteOrigin403AndHealth() throws {
        let (server, source) = makeServer()
        try withExtendedLifetime(source) {
            let blocked = server.routeRequest(GroupPeerHTTPRequest(method: "GET", path: "/v2/health", headers: ["Origin": "https://evil.test"]))
            XCTAssertEqual(blocked.statusCode, 403)

            let ok = server.routeRequest(GroupPeerHTTPRequest(method: "GET", path: "/v2/health"))
            XCTAssertEqual(ok.statusCode, 200)
            let obj = try XCTUnwrap(try JSONSerialization.jsonObject(with: try XCTUnwrap(ok.bodyData)) as? [String: Any])
            XCTAssertEqual(obj["ok"] as? Bool, true)
            XCTAssertEqual(obj["protocolVersion"] as? Int, 2)
            XCTAssertEqual(obj["groupId"] as? String, groupId)
            XCTAssertEqual(obj["role"] as? String, "mobile")
        }
    }

    @MainActor
    func testRouteGroupJoinStatuses() throws {
        let (server, source) = makeServer()
        let noInvite = try JSONEncoder().encode(GroupJoinRequest(code: "1234", deviceId: peerDeviceId, deviceName: "iPad"))
        XCTAssertEqual(server.routeRequest(GroupPeerHTTPRequest(method: "POST", path: "/v2/group/join", body: noInvite), now: baseNow).statusCode, 410)

        let session = server.inviteGate.open(host: "192.168.1.9", port: 51234, deviceName: "iPhone 16", groupId: groupId, now: baseNow)
        let badBody = try JSONEncoder().encode(GroupJoinRequest(code: session.code == "1111" ? "2222" : "1111", deviceId: peerDeviceId, deviceName: "iPad"))
        XCTAssertEqual(server.routeRequest(GroupPeerHTTPRequest(method: "POST", path: "/v2/group/join", body: badBody), now: baseNow + 1).statusCode, 401)

        let okBody = try JSONEncoder().encode(GroupJoinRequest(code: session.code, deviceId: peerDeviceId, deviceName: "iPad Pro"))
        let okResp = server.routeRequest(GroupPeerHTTPRequest(method: "POST", path: "/v2/group/join", body: okBody), now: baseNow + 2)
        XCTAssertEqual(okResp.statusCode, 200)
        let decoded = try JSONDecoder().decode(GroupJoinResponse.self, from: try XCTUnwrap(okResp.bodyData))
        XCTAssertEqual(decoded.groupSecret, groupSecret)
        XCTAssertEqual(source.lastJoinCaller?.deviceName, "iPad Pro")

        let s2 = server.inviteGate.open(host: "192.168.1.9", port: 51234, deviceName: "iPhone 16", groupId: groupId, now: baseNow + 10)
        let wrong2 = try JSONEncoder().encode(GroupJoinRequest(code: s2.code == "3333" ? "4444" : "3333", deviceId: peerDeviceId, deviceName: "iPad"))
        for _ in 0..<4 {
            XCTAssertEqual(server.routeRequest(GroupPeerHTTPRequest(method: "POST", path: "/v2/group/join", body: wrong2), now: baseNow + 11).statusCode, 401)
        }
        XCTAssertEqual(server.routeRequest(GroupPeerHTTPRequest(method: "POST", path: "/v2/group/join", body: wrong2), now: baseNow + 12).statusCode, 423)
    }

    @MainActor
    func testRouteSignedSyncStudyAndLibrary() throws {
        let (server, source) = makeServer()
        source.catalogItems = [
            CatalogItem(videoId: "vid_alpha_1", title: "Peer Video", sizeBytes: 1024, contentSha256: String(repeating: "a", count: 64), mediaExt: "mp4", mimeType: "video/mp4", hasCaptions: true, hasPoster: true, updatedAt: baseNow)
        ]

        let syncBody = try JSONEncoder().encode(GroupSyncRequest(deviceName: "iPad Pro", role: .mobile, syncedCount: 3, totalCount: 5, background: false))
        let syncResp = server.routeRequest(GroupPeerHTTPRequest(method: "POST", path: "/v2/group/sync", headers: sign(method: "POST", path: "/v2/group/sync", body: syncBody, nonce: "n_sync_1"), body: syncBody), now: baseNow)
        XCTAssertEqual(syncResp.statusCode, 200)
        let syncDecoded = try JSONDecoder().decode(GroupSyncResponse.self, from: try XCTUnwrap(syncResp.bodyData))
        XCTAssertEqual(syncDecoded.libraryCount, 1)
        XCTAssertEqual(source.lastSyncCallerId, peerDeviceId)

        let studyState = SyncedStudyState(videoId: "vid_alpha_1", progress: StudyProgressRecord(positionSec: 42.5, updatedAt: baseNow, deviceId: peerDeviceId, deviceName: "iPad Pro"), updatedAt: baseNow)
        let studyBody = try JSONEncoder().encode(StudySyncRequest(since: 0, states: [studyState]))
        let studyResp = server.routeRequest(GroupPeerHTTPRequest(method: "POST", path: "/v2/study/sync", headers: sign(method: "POST", path: "/v2/study/sync", body: studyBody, nonce: "n_study_1"), body: studyBody), now: baseNow)
        XCTAssertEqual(studyResp.statusCode, 200)
        let studyDecoded = try JSONDecoder().decode(StudySyncResponse.self, from: try XCTUnwrap(studyResp.bodyData))
        XCTAssertEqual(studyDecoded.states.first?.videoId, "vid_alpha_1")

        let libResp = server.routeRequest(GroupPeerHTTPRequest(method: "GET", path: "/v2/library", headers: sign(method: "GET", path: "/v2/library", nonce: "n_lib_1")), now: baseNow)
        XCTAssertEqual(libResp.statusCode, 200)
        let libObj = try XCTUnwrap(try JSONSerialization.jsonObject(with: try XCTUnwrap(libResp.bodyData)) as? [String: Any])
        let validated = try XCTUnwrap(HTTPMirrorAPIClient.validateGroupLibraryJSON(libObj))
        XCTAssertEqual(validated.items.first?.videoId, "vid_alpha_1")
    }

    @MainActor
    func testRouteSignedMediaRange206IfMatch412Range416HeadAndAssets() throws {
        let dir = try makeTempDir()
        let mediaURL = dir.appendingPathComponent("vid_m1.mp4")
        let mediaBytes = Data("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ".utf8)
        try mediaBytes.write(to: mediaURL)
        let sha = GroupCrypto.sha256Hex(mediaBytes)

        let capURL = dir.appendingPathComponent("vid_m1.cap.json")
        let secURL = dir.appendingPathComponent("vid_m1.sec.json")
        let posterURL = dir.appendingPathComponent("vid_m1.png")
        let posterBytes = Data([0x89, 0x50, 0x4E, 0x47])
        try Data(#"[{"text":"Hi"}]"#.utf8).write(to: capURL)
        try Data(#"[{"text":"你好"}]"#.utf8).write(to: secURL)
        try posterBytes.write(to: posterURL)

        let (server, source) = makeServer()
        source.mediaByVideoId["vid_m1"] = (mediaURL, sha, "video/mp4")
        source.captionsByVideoId["vid_m1"] = capURL
        source.secondaryCaptionsByVideoId["vid_m1"] = secURL
        source.posterByVideoId["vid_m1"] = posterURL

        var h206 = sign(method: "GET", path: "/v2/videos/vid_m1/media", nonce: "n_m_1")
        h206["Range"] = "bytes=10-19"
        h206["If-Match"] = "\"sha256:\(sha)\""
        let r206 = server.routeRequest(GroupPeerHTTPRequest(method: "GET", path: "/v2/videos/vid_m1/media", headers: h206), now: baseNow)
        XCTAssertEqual(r206.statusCode, 206)
        XCTAssertEqual(r206.headerValue("Content-Range"), "bytes 10-19/\(mediaBytes.count)")
        XCTAssertEqual(r206.headerValue("ETag"), "\"sha256:\(sha)\"")
        XCTAssertEqual(r206.headerValue("X-Ear-Content-Sha256"), sha)
        XCTAssertEqual(r206.bodyData, Data("ABCDEFGHIJ".utf8))

        // AVURLAsset reuses the same static signed headers across multiple byte-range requests.
        var h206Reuse = h206
        h206Reuse["Range"] = "bytes=0-3"
        let r206Reuse = server.routeRequest(GroupPeerHTTPRequest(method: "GET", path: "/v2/videos/vid_m1/media", headers: h206Reuse), now: baseNow)
        XCTAssertEqual(r206Reuse.statusCode, 206)
        XCTAssertEqual(r206Reuse.bodyData, Data("0123".utf8))

        var h412 = sign(method: "GET", path: "/v2/videos/vid_m1/media", nonce: "n_m_2")
        h412["If-Match"] = "\"sha256:\(String(repeating: "0", count: 64))\""
        XCTAssertEqual(server.routeRequest(GroupPeerHTTPRequest(method: "GET", path: "/v2/videos/vid_m1/media", headers: h412), now: baseNow).statusCode, 412)

        var h416 = sign(method: "GET", path: "/v2/videos/vid_m1/media", nonce: "n_m_3")
        h416["Range"] = "bytes=999-1200"
        let r416 = server.routeRequest(GroupPeerHTTPRequest(method: "GET", path: "/v2/videos/vid_m1/media", headers: h416), now: baseNow)
        XCTAssertEqual(r416.statusCode, 416)
        XCTAssertEqual(r416.headerValue("Content-Range"), "bytes */\(mediaBytes.count)")

        let headResp = server.routeRequest(GroupPeerHTTPRequest(method: "HEAD", path: "/v2/videos/vid_m1/media", headers: sign(method: "HEAD", path: "/v2/videos/vid_m1/media", nonce: "n_m_4")), now: baseNow)
        XCTAssertEqual(headResp.statusCode, 200)
        XCTAssertEqual(headResp.headerValue("Content-Length"), "\(mediaBytes.count)")
        XCTAssertEqual(headResp.bodyData, Data())

        let capResp = server.routeRequest(GroupPeerHTTPRequest(method: "GET", path: "/v2/videos/vid_m1/captions", headers: sign(method: "GET", path: "/v2/videos/vid_m1/captions", nonce: "n_c_1")), now: baseNow)
        XCTAssertEqual(capResp.statusCode, 200)
        XCTAssertEqual(capResp.bodyData, Data(#"[{"text":"Hi"}]"#.utf8))

        let secResp = server.routeRequest(GroupPeerHTTPRequest(method: "GET", path: "/v2/videos/vid_m1/secondary-captions", headers: sign(method: "GET", path: "/v2/videos/vid_m1/secondary-captions", nonce: "n_c_2")), now: baseNow)
        XCTAssertEqual(secResp.statusCode, 200)
        XCTAssertEqual(secResp.bodyData, Data(#"[{"text":"你好"}]"#.utf8))

        let posterResp = server.routeRequest(GroupPeerHTTPRequest(method: "GET", path: "/v2/videos/vid_m1/poster", headers: sign(method: "GET", path: "/v2/videos/vid_m1/poster", nonce: "n_p_1")), now: baseNow)
        XCTAssertEqual(posterResp.statusCode, 200)
        XCTAssertEqual(posterResp.headerValue("Content-Type"), "image/png")
        XCTAssertEqual(posterResp.bodyData, posterBytes)
    }

    func testHTTPWireParserContentLengthAndBodyCap() {
        let raw = "POST /v2/study/sync HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 11\r\n\r\n{\"since\":0}"
        if case .complete(let req) = GroupPeerHTTPServer.tryParseHTTPRequest(from: Data(raw.utf8)) {
            XCTAssertEqual(req.method, "POST")
            XCTAssertEqual(req.body, Data("{\"since\":0}".utf8))
        } else {
            XCTFail("Expected complete HTTP request")
        }

        let oversized = "POST /v2/study/sync HTTP/1.1\r\nContent-Length: 3000000\r\n\r\n"
        if case .error(let resp) = GroupPeerHTTPServer.tryParseHTTPRequest(from: Data(oversized.utf8)) {
            XCTAssertEqual(resp.statusCode, 413)
        } else {
            XCTFail("Expected 413 Payload Too Large")
        }
    }
}
