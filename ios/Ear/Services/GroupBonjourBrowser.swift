import Darwin
import Foundation
import Network

public struct BonjourPeerMeta: Equatable, Sendable {
    public let groupId: String
    public let deviceId: String
    public let role: DeviceRole
    public let name: String

    public init(groupId: String, deviceId: String, role: DeviceRole, name: String) {
        self.groupId = groupId
        self.deviceId = deviceId
        self.role = role
        self.name = name
    }
}

public final class GroupBonjourBrowser: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.yuler.ear.bonjour.group", qos: .utility)
    private var browser: NWBrowser?
    private var activeConnections: [NWEndpoint: NWConnection] = [:]
    private var resolvedByEndpoint: [NWEndpoint: (deviceId: String, endpoint: DeviceEndpoint)] = [:]
    private var activeGroupId: String?
    private var selfDeviceId: String?
    private var onPeersChanged: (@Sendable ([String: [DeviceEndpoint]]) -> Void)?

    public init() {}

    public static func parseTXTRecord(
        _ dict: [String: String],
        activeGroupId: String,
        selfDeviceId: String
    ) -> BonjourPeerMeta? {
        guard dict["v"] == "2",
              let gid = dict["gid"], !gid.isEmpty, gid == activeGroupId,
              let did = dict["did"], !did.isEmpty, did != selfDeviceId else {
            return nil
        }
        let role = DeviceRole(rawValue: (dict["role"] ?? "hub").lowercased()) ?? .hub
        let name = (dict["name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return BonjourPeerMeta(
            groupId: gid,
            deviceId: did,
            role: role,
            name: name.isEmpty ? did : name
        )
    }

    public func start(
        groupId: String,
        selfDeviceId: String,
        onPeersChanged: @escaping @Sendable ([String: [DeviceEndpoint]]) -> Void
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopLocked()
            self.activeGroupId = groupId
            self.selfDeviceId = selfDeviceId
            self.onPeersChanged = onPeersChanged

            let params = NWParameters.tcp
            params.includePeerToPeer = true
            let browser = NWBrowser(
                for: .bonjourWithTXTRecord(type: "_ear._tcp", domain: nil),
                using: params
            )
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                self?.handleResultsLocked(results)
            }
            browser.stateUpdateHandler = { [weak self] state in
                if case .failed = state {
                    self?.stopLocked()
                }
            }
            self.browser = browser
            browser.start(queue: self.queue)
        }
    }

    public func stop() {
        queue.async { [weak self] in
            self?.stopLocked()
        }
    }

    private func stopLocked() {
        browser?.cancel()
        browser = nil
        for conn in activeConnections.values {
            conn.cancel()
        }
        activeConnections.removeAll()
        resolvedByEndpoint.removeAll()
        activeGroupId = nil
        selfDeviceId = nil
        onPeersChanged = nil
    }

    private func handleResultsLocked(_ results: Set<NWBrowser.Result>) {
        guard let activeGroupId, let selfDeviceId else { return }
        var matchingEndpoints: Set<NWEndpoint> = []

        for result in results {
            guard case .bonjour(let txtRecord) = result.metadata else { continue }
            guard let meta = Self.parseTXTRecord(
                txtRecord.dictionary,
                activeGroupId: activeGroupId,
                selfDeviceId: selfDeviceId
            ) else {
                continue
            }
            matchingEndpoints.insert(result.endpoint)
            if resolvedByEndpoint[result.endpoint] == nil && activeConnections[result.endpoint] == nil {
                resolveEndpointLocked(result.endpoint, meta: meta)
            }
        }

        var removedAny = false
        for ep in Array(resolvedByEndpoint.keys) where !matchingEndpoints.contains(ep) {
            resolvedByEndpoint.removeValue(forKey: ep)
            removedAny = true
        }
        for ep in Array(activeConnections.keys) where !matchingEndpoints.contains(ep) {
            activeConnections.removeValue(forKey: ep)?.cancel()
        }

        if removedAny {
            emitSnapshotLocked()
        }
    }

    private func resolveEndpointLocked(_ nwEndpoint: NWEndpoint, meta: BonjourPeerMeta) {
        let connection = NWConnection(to: nwEndpoint, using: .tcp)
        activeConnections[nwEndpoint] = connection

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                if case .hostPort(let host, let port) = connection.currentPath?.remoteEndpoint,
                   let hostString = Self.formatHost(host) {
                    let portNum = Int(port.rawValue)
                    if portNum > 0 && portNum <= 65535 {
                        let resolved = DeviceEndpoint(
                            kind: .bonjour,
                            scheme: "http",
                            host: hostString,
                            port: portNum,
                            label: meta.name
                        )
                        self.resolvedByEndpoint[nwEndpoint] = (meta.deviceId, resolved)
                        self.emitSnapshotLocked()
                    }
                }
                self.activeConnections.removeValue(forKey: nwEndpoint)?.cancel()
            case .failed, .cancelled:
                self.activeConnections.removeValue(forKey: nwEndpoint)
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    private func emitSnapshotLocked() {
        var grouped: [String: [DeviceEndpoint]] = [:]
        for entry in resolvedByEndpoint.values {
            grouped[entry.deviceId, default: []].append(entry.endpoint)
        }
        for (did, list) in grouped {
            grouped[did] = GroupStateMerge.mergeEndpoints(list, [])
        }
        onPeersChanged?(grouped)
    }

    private static func formatHost(_ host: NWEndpoint.Host) -> String? {
        switch host {
        case .ipv4(let addr):
            let bytes = [UInt8](addr.rawValue)
            guard bytes.count == 4 else { return nil }
            return "\(bytes[0]).\(bytes[1]).\(bytes[2]).\(bytes[3])"
        case .ipv6(let addr):
            let bytes = [UInt8](addr.rawValue)
            guard bytes.count == 16 else { return nil }
            // Skip link-local fe80::/10 addresses that require interface scopes unsupported by URLSession.
            if bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80 {
                return nil
            }
            var addr6 = in6_addr()
            withUnsafeMutableBytes(of: &addr6) { dst in
                dst.copyBytes(from: bytes)
            }
            var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            let result = withUnsafePointer(to: &addr6) { ptr in
                inet_ntop(AF_INET6, ptr, &buffer, socklen_t(INET6_ADDRSTRLEN))
            }
            guard result != nil else { return nil }
            let ip = String(cString: buffer)
            return ip.isEmpty ? nil : "[\(ip)]"
        case .name(let name, _):
            return name.isEmpty ? nil : name
        @unknown default:
            return nil
        }
    }
}
