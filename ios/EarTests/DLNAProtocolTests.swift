import XCTest
@testable import Ear

final class DLNAProtocolTests: XCTestCase {
    func testParseSSDPLocation() {
        let packet = """
        HTTP/1.1 200 OK\r
        Location: http://192.168.50.104:1902/\r
        Server: UPnP/1.0 DLNADOC/1.50 Skyworth/1.0.4.18\r
        ST: urn:schemas-upnp-org:service:AVTransport:1\r
        """
        XCTAssertEqual(
            DLNAProtocol.parseSSDPLocation(from: packet)?.absoluteString,
            "http://192.168.50.104:1902/"
        )
    }

    func testParseDeviceDescriptionResolvesControlURL() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <root xmlns="urn:schemas-upnp-org:device-1-0">
          <device>
            <friendlyName>客厅电视-DLNA</friendlyName>
            <UDN>uuid:4c6f958ddbd944b2-dmr</UDN>
            <serviceList>
              <service>
                <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
                <controlURL>/AVTransport/4c6f958ddbd944b2-dmr/control.xml</controlURL>
              </service>
            </serviceList>
          </device>
        </root>
        """
        let loc = URL(string: "http://192.168.50.104:1902/")!
        let dev = DLNAProtocol.parseDeviceDescription(xml: xml, locationURL: loc)
        XCTAssertNotNil(dev)
        XCTAssertEqual(dev?.name, "客厅电视-DLNA")
        XCTAssertEqual(dev?.id, "uuid:4c6f958ddbd944b2-dmr")
        XCTAssertEqual(dev?.host, "192.168.50.104")
        XCTAssertEqual(
            dev?.controlURL,
            "http://192.168.50.104:1902/AVTransport/4c6f958ddbd944b2-dmr/control.xml"
        )
    }

    func testTimeFormatAndParse() {
        XCTAssertEqual(DLNAProtocol.formatDLNATime(0), "00:00:00")
        XCTAssertEqual(DLNAProtocol.formatDLNATime(3665.8), "01:01:05")
        XCTAssertEqual(DLNAProtocol.parseDLNATime("00:02:15"), 135)
        XCTAssertEqual(DLNAProtocol.parseDLNATime("01:01:05.5"), 3665.5)
        XCTAssertNil(DLNAProtocol.parseDLNATime("NOT_IMPLEMENTED"))
    }

    func testParsePositionAndTransportState() {
        let posXML = """
        <u:GetPositionInfoResponse>
          <TrackDuration>00:45:10</TrackDuration>
          <RelTime>00:12:34</RelTime>
        </u:GetPositionInfoResponse>
        """
        let pos = DLNAProtocol.parsePositionInfo(xml: posXML)
        XCTAssertEqual(pos?.positionSec, 754)
        XCTAssertEqual(pos?.durationSec, 2710)

        let stateXML = "<u:GetTransportInfoResponse><CurrentTransportState>PLAYING</CurrentTransportState></u:GetTransportInfoResponse>"
        XCTAssertEqual(DLNAProtocol.parseTransportState(xml: stateXML), "PLAYING")
    }

    func testCandidateProbeURLs() {
        let direct = DLNAProtocol.candidateProbeURLs(for: "http://192.168.50.104:1902/")
        XCTAssertEqual(direct.map(\.absoluteString), ["http://192.168.50.104:1902/"])

        let withPort = DLNAProtocol.candidateProbeURLs(for: "192.168.50.104:1902")
        XCTAssertTrue(withPort.map(\.absoluteString).contains("http://192.168.50.104:1902/"))

        let ipOnly = DLNAProtocol.candidateProbeURLs(for: "192.168.50.104")
        XCTAssertTrue(ipOnly.map(\.absoluteString).contains("http://192.168.50.104:1902/"))
        XCTAssertTrue(ipOnly.count >= 5)
    }

    func testSubnetHostIPsAndSearchTargets() {
        let hosts = DLNAProtocol.subnetHostIPs(for: "192.168.50.42")
        XCTAssertEqual(hosts.count, 253)
        XCTAssertTrue(hosts.contains("192.168.50.1"))
        XCTAssertTrue(hosts.contains("192.168.50.254"))
        XCTAssertFalse(hosts.contains("192.168.50.42"))
        XCTAssertFalse(hosts.contains("192.168.50.0"))
        XCTAssertFalse(hosts.contains("192.168.50.255"))
        XCTAssertTrue(DLNAProtocol.subnetHostIPs(for: "not-an-ip").isEmpty)

        XCTAssertTrue(DLNAProtocol.ssdpSearchTargets.contains(DLNAProtocol.mediaRendererDeviceType))
        XCTAssertTrue(DLNAProtocol.ssdpSearchTargets.contains(DLNAProtocol.avTransportServiceType))
        XCTAssertTrue(DLNAProtocol.ssdpSearchPacket(st: "ssdp:all").contains("ST: ssdp:all"))
        XCTAssertTrue(DLNAProtocol.commonProbePorts.contains(1902))
        XCTAssertTrue(DLNAProtocol.probePaths(forPort: 49152).contains("/description.xml"))
    }

    func testLocalHTTPByteRangeParsing() {
        let full = LocalHTTPByteRange.parse(rangeHeader: nil, fileSize: 1000)
        XCTAssertEqual(full, LocalHTTPByteRange(start: 0, end: 999, isPartial: false))
        XCTAssertEqual(full?.length, 1000)

        let partial = LocalHTTPByteRange.parse(rangeHeader: "bytes=0-1", fileSize: 1000)
        XCTAssertEqual(partial, LocalHTTPByteRange(start: 0, end: 1, isPartial: true))
        XCTAssertEqual(partial?.length, 2)

        let openEnd = LocalHTTPByteRange.parse(rangeHeader: "bytes=500-", fileSize: 1000)
        XCTAssertEqual(openEnd, LocalHTTPByteRange(start: 500, end: 999, isPartial: true))

        let suffix = LocalHTTPByteRange.parse(rangeHeader: "bytes=-200", fileSize: 1000)
        XCTAssertEqual(suffix, LocalHTTPByteRange(start: 800, end: 999, isPartial: true))

        XCTAssertNil(LocalHTTPByteRange.parse(rangeHeader: "bytes=1500-2000", fileSize: 1000))
    }
}
