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
}
