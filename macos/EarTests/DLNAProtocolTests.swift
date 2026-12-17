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
        XCTAssertEqual(dev?.name, "客厅电视-DLNA")
        XCTAssertEqual(dev?.host, "192.168.50.104")
        XCTAssertEqual(
            dev?.controlURL,
            "http://192.168.50.104:1902/AVTransport/4c6f958ddbd944b2-dmr/control.xml"
        )
    }

    func testTimeAndByteRangeParsing() {
        XCTAssertEqual(DLNAProtocol.formatDLNATime(3665.8), "01:01:05")
        XCTAssertEqual(DLNAProtocol.parseDLNATime("00:02:15"), 135)
        XCTAssertEqual(
            LocalHTTPByteRange.parse(rangeHeader: "bytes=0-1", fileSize: 1000),
            LocalHTTPByteRange(start: 0, end: 1, isPartial: true)
        )
        XCTAssertNil(LocalHTTPByteRange.parse(rangeHeader: "bytes=2000-3000", fileSize: 1000))
    }
}
