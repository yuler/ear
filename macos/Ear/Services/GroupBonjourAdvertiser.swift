import Foundation

/// Publishes the Hub's `_ear._tcp.` Bonjour service pointing at the TCP port
/// already bound by `ear serve`, so Ear iOS devices on the LAN discover the Group
/// automatically without opening an extra listening socket.
@MainActor
public final class GroupBonjourAdvertiser {
    public static let serviceType = "_ear._tcp."
    public static let serviceDomain = ""

    private struct Config: Equatable {
        let groupId: String
        let deviceId: String
        let name: String
        let port: Int
    }

    private var activeConfig: Config?
    private var service: NetService?

    public init() {}

    /// Builds the RFC 6763 TXT record key/value dictionary for `_ear._tcp.` advertisement.
    nonisolated public static func txtRecordDictionary(
        groupId: String,
        deviceId: String,
        name: String,
        role: DeviceRole = .hub
    ) -> [String: Data] {
        let entries: [String: String] = [
            "v": "2",
            "gid": groupId,
            "did": deviceId,
            "role": role.rawValue,
            "name": String(name.prefix(48)),
        ]
        var result: [String: Data] = [:]
        result.reserveCapacity(entries.count)
        for (key, value) in entries {
            result[key] = Data(value.utf8)
        }
        return result
    }

    /// Encodes the TXT record into Bonjour wire format using `NetService.data(fromTXTRecord:)`.
    nonisolated public static func txtRecordData(
        groupId: String,
        deviceId: String,
        name: String,
        role: DeviceRole = .hub
    ) -> Data {
        NetService.data(
            fromTXTRecord: txtRecordDictionary(
                groupId: groupId,
                deviceId: deviceId,
                name: name,
                role: role
            )
        )
    }

    public var isAdvertising: Bool {
        service != nil
    }

    /// Starts or updates the Bonjour advertisement. Deduplicates calls when
    /// `groupId`, `deviceId`, `name`, and `port` have not changed.
    public func start(groupId: String, deviceId: String, name: String, port: Int) {
        guard !groupId.isEmpty, port > 0, port <= Int(Int32.max) else {
            stop()
            return
        }

        let serviceName = name.isEmpty ? "Ear Hub" : String(name.prefix(63))
        let next = Config(groupId: groupId, deviceId: deviceId, name: serviceName, port: port)
        if activeConfig == next, service != nil {
            return
        }

        stop()

        let netService = NetService(
            domain: Self.serviceDomain,
            type: Self.serviceType,
            name: serviceName,
            port: Int32(port)
        )
        let txt = Self.txtRecordData(
            groupId: groupId,
            deviceId: deviceId,
            name: serviceName,
            role: .hub
        )
        _ = netService.setTXTRecord(txt)
        netService.publish()

        service = netService
        activeConfig = next
    }

    public func stop() {
        service?.stop()
        service = nil
        activeConfig = nil
    }
}
