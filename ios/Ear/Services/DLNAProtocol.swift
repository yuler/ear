import Foundation

/// Discovered or manually added DLNA MediaRenderer (`AVTransport:1`).
public struct DLNADevice: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let locationURL: String
    public let controlURL: String
    public let host: String
    public var isManual: Bool

    public init(
        id: String,
        name: String,
        locationURL: String,
        controlURL: String,
        host: String,
        isManual: Bool = false
    ) {
        self.id = id
        self.name = name
        self.locationURL = locationURL
        self.controlURL = controlURL
        self.host = host
        self.isManual = isManual
    }
}

/// Pure UPnP/DLNA protocol helpers (SSDP parsing, device XML parsing, SOAP envelopes, time formatting).
public enum DLNAProtocol {
    public static let avTransportServiceType = "urn:schemas-upnp-org:service:AVTransport:1"

    public static let mediaRendererDeviceType = "urn:schemas-upnp-org:device:MediaRenderer:1"

    public static let ssdpSearchTargets: [String] = [
        mediaRendererDeviceType,
        avTransportServiceType,
        "ssdp:all",
    ]

    public static let commonProbePaths: [(port: Int, path: String)] = [
        (1902, "/"),
        (1434, "/"),
        (49152, "/description.xml"),
        (49152, "/dmr.xml"),
        (49152, "/upnp/renderdesc.xml"),
        (49152, "/MediaRenderer/desc.xml"),
        (49153, "/description.xml"),
        (49154, "/description.xml"),
        (8200, "/rootDesc.xml"),
        (38400, "/description.xml"),
        (57645, "/description.xml"),
        (9999, "/description.xml"),
        (52235, "/dmr/SamsungMRDesc.xml"),
        (1567, "/description.xml"),
        (1990, "/"),
        (55000, "/dmr/SamsungMRDesc.xml"),
    ]

    /// Unique DLNA ports ordered by popularity for fast LAN TCP pre-filtering.
    public static var commonProbePorts: [Int] {
        var seen = Set<Int>()
        return commonProbePaths.compactMap { entry in
            seen.insert(entry.port).inserted ? entry.port : nil
        }
    }

    public static func probePaths(forPort port: Int) -> [String] {
        commonProbePaths.filter { $0.port == port }.map(\.path)
    }

    public static func ssdpSearchPacket(st: String = avTransportServiceType, host: String = "239.255.255.250:1900") -> String {
        "M-SEARCH * HTTP/1.1\r\n" +
        "HOST: \(host)\r\n" +
        "MAN: \"ssdp:discover\"\r\n" +
        "MX: 2\r\n" +
        "ST: \(st)\r\n\r\n"
    }

    /// Generates the 253 peer IPv4 addresses on the same `/24` subnet as `localIP` (excluding `.0`, `.255`, and `localIP`).
    public static func subnetHostIPs(for localIP: String) -> [String] {
        let parts = localIP.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else {
            return []
        }
        let prefix = "\(parts[0]).\(parts[1]).\(parts[2])"
        let selfOctet = parts[3]
        return (1...254).compactMap { octet in
            octet == selfOctet ? nil : "\(prefix).\(octet)"
        }
    }

    public static func parseSSDPLocation(from packet: String) -> URL? {
        for rawLine in packet.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.lowercased().hasPrefix("location:") {
                let rawURL = line.dropFirst(9).trimmingCharacters(in: .whitespaces)
                if let url = URL(string: rawURL), url.scheme?.lowercased() == "http" {
                    return url
                }
            }
        }
        return nil
    }

    public static func parseDeviceDescription(xml: String, locationURL: URL, isManual: Bool = false) -> DLNADevice? {
        let services = extractBlocks(tag: "service", in: xml)
        var matchedControl: String?
        for service in services {
            guard let serviceType = extractTag("serviceType", in: service),
                  serviceType.contains("AVTransport") else {
                continue
            }
            if let ctrl = extractTag("controlURL", in: service), !ctrl.isEmpty {
                matchedControl = ctrl
                break
            }
        }
        guard let rawControl = matchedControl,
              let resolvedControl = URL(string: rawControl, relativeTo: locationURL)?.absoluteURL else {
            return nil
        }

        let friendlyName = extractTag("friendlyName", in: xml)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let udn = extractTag("UDN", in: xml)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let host = locationURL.host ?? resolvedControl.host ?? ""
        let name = (friendlyName?.isEmpty == false) ? friendlyName! : (host.isEmpty ? "DLNA TV" : host)
        let id = (udn?.isEmpty == false) ? udn! : resolvedControl.absoluteString

        return DLNADevice(
            id: id,
            name: name,
            locationURL: locationURL.absoluteString,
            controlURL: resolvedControl.absoluteString,
            host: host,
            isManual: isManual
        )
    }

    public static func buildDIDLLite(title: String, mediaURL: URL, mimeType: String) -> String {
        let safeTitle = xmlEscape(title.isEmpty ? "Ear Video" : title)
        let safeURL = xmlEscape(mediaURL.absoluteString)
        return """
        <DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/"><item id="0" parentID="-1" restricted="1"><dc:title>\(safeTitle)</dc:title><upnp:class>object.item.videoItem</upnp:class><res protocolInfo="http-get:*:\(mimeType):*">\(safeURL)</res></item></DIDL-Lite>
        """
    }

    public static func buildSOAPEnvelope(action: String, bodyXML: String) -> String {
        """
        <?xml version="1.0" encoding="utf-8"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:\(action) xmlns:u="\(avTransportServiceType)">\(bodyXML)</u:\(action)></s:Body></s:Envelope>
        """
    }

    public static func formatDLNATime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.isFinite ? seconds.rounded(.down) : 0))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    public static func parseDLNATime(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "NOT_IMPLEMENTED" else { return nil }
        let parts = trimmed.split(separator: ":")
        guard parts.count == 3,
              let h = Double(parts[0]),
              let m = Double(parts[1]),
              let s = Double(parts[2]),
              h.isFinite, m.isFinite, s.isFinite else {
            return nil
        }
        return max(0, h * 3600 + m * 60 + s)
    }

    public static func parsePositionInfo(xml: String) -> (positionSec: Double, durationSec: Double)? {
        guard let relRaw = extractTag("RelTime", in: xml),
              let pos = parseDLNATime(relRaw) else {
            return nil
        }
        let dur = extractTag("TrackDuration", in: xml).flatMap(parseDLNATime) ?? 0
        return (pos, dur)
    }

    public static func parseTransportState(xml: String) -> String? {
        extractTag("CurrentTransportState", in: xml)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func candidateProbeURLs(for rawInput: String) -> [URL] {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            return URL(string: trimmed).map { [$0] } ?? []
        }
        // Check explicit host:port
        if let colonIdx = trimmed.lastIndex(of: ":"),
           let port = Int(trimmed[trimmed.index(after: colonIdx)...]), port > 0, port <= 65535 {
            let host = String(trimmed[..<colonIdx])
            let paths = ["/", "/description.xml", "/dmr.xml", "/rootDesc.xml"]
            return paths.compactMap { URL(string: "http://\(host):\(port)\($0)") }
        }
        return commonProbePaths.compactMap { URL(string: "http://\(trimmed):\($0.port)\($0.path)") }
    }

    public static func xmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static func extractTag(_ tag: String, in xml: String) -> String? {
        let pattern = "<(?:[A-Za-z0-9_\\-]+:)?\(tag)(?:\\s[^>]*)?>(.*?)</(?:[A-Za-z0-9_\\-]+:)?\(tag)>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else {
            return nil
        }
        let range = NSRange(xml.startIndex..., in: xml)
        guard let match = regex.firstMatch(in: xml, range: range),
              let contentRange = Range(match.range(at: 1), in: xml) else {
            return nil
        }
        return String(xml[contentRange])
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
    }

    private static func extractBlocks(tag: String, in xml: String) -> [String] {
        let pattern = "<(?:[A-Za-z0-9_\\-]+:)?\(tag)(?:\\s[^>]*)?>.*?</(?:[A-Za-z0-9_\\-]+:)?\(tag)>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else {
            return []
        }
        let range = NSRange(xml.startIndex..., in: xml)
        return regex.matches(in: xml, range: range).compactMap { match in
            Range(match.range, in: xml).map { String(xml[$0]) }
        }
    }
}
