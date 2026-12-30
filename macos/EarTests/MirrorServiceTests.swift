import Foundation
import XCTest
@testable import Ear

final class MirrorServiceTests: XCTestCase {
    @MainActor
    func testParseServeEventLines() {
        let readyLine = """
        {"type":"ready","state":{"serverId":"srv-1","serverName":"MacBook Pro","shortName":"MBP","host":"192.168.1.42","port":32783,"code":"4829","codeExpiresAt":1799999999,"pairUrl":"ear://pair?h=192.168.1.42&p=32783&c=4829","libraryCount":12,"devices":[{"id":"dev-1","name":"iPhone 16","pairedAt":1000,"lastSeenAt":2000,"syncedCount":10,"totalCount":12,"background":false,"online":true}]}}
        """

        let event = MirrorService.parseServeEventLine(readyLine)
        guard case .ready(let snap) = event else {
            return XCTFail("Expected .ready event")
        }
        XCTAssertEqual(snap.host, "192.168.1.42")
        XCTAssertEqual(snap.port, 32783)
        XCTAssertEqual(snap.lanAddress, "http://192.168.1.42:32783")
        XCTAssertEqual(snap.code, "4829")
        XCTAssertEqual(snap.pairUrl, "ear://pair?h=192.168.1.42&p=32783&c=4829")
        XCTAssertEqual(snap.devices.count, 1)
        XCTAssertEqual(snap.devices[0].name, "iPhone 16")
        XCTAssertTrue(snap.devices[0].online)

        let errorEvent = MirrorService.parseServeEventLine(#"{"type":"error","message":"port in use"}"#)
        XCTAssertEqual(errorEvent, .error("port in use"))

        XCTAssertNil(MirrorService.parseServeEventLine("non-json log line"))
    }

    @MainActor
    func testGenerateQRImageProducesNonEmptyImage() {
        let image = MirrorService.generateQRImage(from: "ear://pair?h=192.168.1.42&p=32783&c=4829")
        XCTAssertNotNil(image)
        if let image {
            XCTAssertGreaterThan(image.size.width, 50)
            XCTAssertGreaterThan(image.size.height, 50)
        }
        XCTAssertNil(MirrorService.generateQRImage(from: ""))
    }

    @MainActor
    func testParseV2GroupSnapshotDecoding() {
        let v2Line = """
        {"v":2,"type":"state","state":{"serverId":"srv-hub-1","serverName":"MacBook Pro","shortName":"MBP","host":"192.168.1.42","port":32783,"code":"7314","codeExpiresAt":1799999999,"pairUrl":"ear://group/join?v=2&gid=grp_0123456789abcdef&h=192.168.1.42&p=32783&c=7314","libraryCount":24,"groupId":"grp_0123456789abcdef","groupName":"Yule's Devices","groupKeyVersion":3,"role":"hub","endpoints":[{"kind":"bonjour","scheme":"http","host":"mbp.local","port":32783,"label":"Bonjour"},{"kind":"lan","scheme":"http","host":"192.168.1.42","port":32783,"label":"en0"},{"kind":"tailscale","scheme":"http","host":"100.64.2.15","port":32783,"label":"utun4"},{"kind":"manual","scheme":"https","host":"ear.example.com","port":443,"label":null}],"manualEndpoint":"https://ear.example.com","revokedDeviceIds":["dev-old-1"],"devices":[{"id":"dev-1","name":"iPhone 16 Pro","pairedAt":1000,"lastSeenAt":2000,"syncedCount":20,"totalCount":24,"background":false,"online":true,"role":"mobile","endpoints":[{"kind":"lan","scheme":"http","host":"192.168.1.88","port":32783}]}]}}
        """

        let event = MirrorService.parseServeEventLine(v2Line)
        guard case .state(let snap) = event else {
            return XCTFail("Expected .state event")
        }

        XCTAssertEqual(snap.groupId, "grp_0123456789abcdef")
        XCTAssertEqual(snap.shortGroupId, "grp_0123")
        XCTAssertEqual(snap.groupName, "Yule's Devices")
        XCTAssertEqual(snap.groupKeyVersion, 3)
        XCTAssertEqual(snap.role, .hub)
        XCTAssertEqual(snap.manualEndpoint, "https://ear.example.com")
        XCTAssertEqual(snap.revokedDeviceIds, ["dev-old-1"])
        XCTAssertEqual(snap.endpoints?.count, 4)
        XCTAssertEqual(snap.endpoints?.map(\.kind), [.bonjour, .lan, .tailscale, .manual])
        XCTAssertEqual(snap.endpoints?[1].urlString, "http://192.168.1.42:32783")
        XCTAssertEqual(snap.endpoints?[3].urlString, "https://ear.example.com")
        XCTAssertEqual(snap.onlineDeviceCount, 1)
        XCTAssertEqual(snap.devices.first?.role, .mobile)
        XCTAssertEqual(snap.devices.first?.endpoints?.count, 1)
    }

    func testGroupBonjourAdvertiserTxtRecordDataRoundTrip() {
        let data = GroupBonjourAdvertiser.txtRecordData(
            groupId: "grp_abc12345",
            deviceId: "srv-hub-99",
            name: "Home Mac",
            role: .hub
        )
        XCTAssertFalse(data.isEmpty)

        let decoded = NetService.dictionary(fromTXTRecord: data)
        XCTAssertEqual(decoded["v"].flatMap { String(data: $0, encoding: .utf8) }, "2")
        XCTAssertEqual(decoded["gid"].flatMap { String(data: $0, encoding: .utf8) }, "grp_abc12345")
        XCTAssertEqual(decoded["did"].flatMap { String(data: $0, encoding: .utf8) }, "srv-hub-99")
        XCTAssertEqual(decoded["role"].flatMap { String(data: $0, encoding: .utf8) }, "hub")
        XCTAssertEqual(decoded["name"].flatMap { String(data: $0, encoding: .utf8) }, "Home Mac")
    }

    @MainActor
    func testParseActiveSessionsAndEncodeSetNowPlayingCommand() throws {
        let line = """
        {"v":2,"type":"state","state":{"serverId":"hub-1","serverName":"Home Mac","shortName":"Home","host":"192.168.1.42","port":32783,"code":"7314","codeExpiresAt":1799999999,"pairUrl":"ear://group/join?v=2&gid=grp_1","libraryCount":5,"devices":[],"activeSessions":[{"deviceId":"hub-1","deviceName":"Home Mac","role":"hub","videoId":"local1","title":"Local","positionSec":10,"durationSec":100,"isPlaying":true,"updatedAt":1735240010},{"deviceId":"ios-2","deviceName":"Yule's iPad","role":"mobile","videoId":"vid2","title":"Paused","positionSec":65,"durationSec":null,"isPlaying":false,"updatedAt":1735240020},{"deviceId":"ios-1","deviceName":"Yule's iPhone","role":"mobile","videoId":"vid1","title":"Playing","positionSec":222.5,"durationSec":600,"isPlaying":true,"updatedAt":1735240000}]}}
        """

        let event = MirrorService.parseServeEventLine(line)
        guard case .state(let snap) = event else {
            return XCTFail("Expected .state event")
        }

        XCTAssertEqual(snap.activeSessions?.count, 3)
        let remote = snap.remoteActiveSessions
        XCTAssertEqual(remote.map(\.deviceId), ["ios-1", "ios-2"])
        XCTAssertEqual(remote.first?.formattedPosition, "3:42")

        let presence = NowPlayingPresence(
            deviceId: "hub-1",
            deviceName: "Home Mac",
            role: .hub,
            videoId: "abc12345678",
            title: "Demo Video",
            positionSec: 120.5,
            durationSec: 600,
            isPlaying: true,
            updatedAt: 1735240000
        )
        let encodedActive = try XCTUnwrap(MirrorService.encodeSetNowPlayingCommand(presence))
        let activeObj = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(encodedActive.utf8)) as? [String: Any]
        )
        XCTAssertEqual(activeObj["cmd"] as? String, "set_now_playing")
        let npObj = try XCTUnwrap(activeObj["nowPlaying"] as? [String: Any])
        XCTAssertEqual(npObj["videoId"] as? String, "abc12345678")
        XCTAssertEqual(npObj["isPlaying"] as? Bool, true)

        let encodedNull = try XCTUnwrap(MirrorService.encodeSetNowPlayingCommand(nil))
        let nullObj = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(encodedNull.utf8)) as? [String: Any]
        )
        XCTAssertEqual(nullObj["cmd"] as? String, "set_now_playing")
        XCTAssertTrue(nullObj["nowPlaying"] is NSNull)
    }
}
