import Foundation

public enum GroupJoinUrlDiagnosis: Equatable, Sendable {
    case valid(GroupJoinPayload)
    case invalid(PairUrlErrorReason)
}

extension MirrorValidation {
    public static func diagnoseGroupJoinUrl(_ raw: String) -> GroupJoinUrlDiagnosis {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("ear://group/join?") else {
            return .invalid(.notEarUrl)
        }
        guard let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "ear",
              components.host?.lowercased() == "group",
              components.path.lowercased() == "/join",
              let queryItems = components.queryItems else {
            return .invalid(.malformedQuery)
        }

        var params: [String: String] = [:]
        for item in queryItems {
            params[item.name] = item.value ?? ""
        }

        let version = (params["v"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard version == "2" else {
            return .invalid(.unsupportedTransport)
        }

        let host = (params["host"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if host.isEmpty { return .invalid(.missingHost) }
        guard isValidLanHost(host) else { return .invalid(.invalidHost) }

        let portRaw = (params["port"] ?? "\(MirrorConstants.defaultPort)").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !portRaw.isEmpty, portRaw.count <= 5, portRaw.allSatisfy(\.isNumber),
              let port = Int(portRaw), port > 0, port <= 65535 else {
            return .invalid(.invalidPort)
        }

        let code = (params["code"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard code.count == 4, code.allSatisfy(\.isNumber) else {
            return .invalid(.invalidCode)
        }

        let rawName = params["name"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = rawName.flatMap { $0.isEmpty ? nil : String($0.prefix(128)) }

        let rawGid = params["gid"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanGid = rawGid.flatMap { $0.isEmpty ? nil : String($0.prefix(128)) }

        var endpoints: [DeviceEndpoint] = [
            DeviceEndpoint(kind: .lan, scheme: "http", host: host, port: port, label: "LAN")
        ]

        if let rawTs = params["ts"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawTs.isEmpty {
            if let parsedTs = parseHostAndPort(rawTs) {
                let tsPort = rawTs.contains(":") && !rawTs.hasSuffix("]") ? parsedTs.port : port
                endpoints.append(
                    DeviceEndpoint(kind: .tailscale, scheme: "http", host: parsedTs.host, port: tsPort, label: "Tailscale")
                )
            } else if isValidLanHost(rawTs) {
                endpoints.append(
                    DeviceEndpoint(kind: .tailscale, scheme: "http", host: rawTs, port: port, label: "Tailscale")
                )
            }
        }

        return .valid(
            GroupJoinPayload(
                endpoints: endpoints,
                code: code,
                serverName: cleanName,
                groupId: cleanGid
            )
        )
    }

    public static func parseGroupJoinUrl(_ raw: String) -> GroupJoinPayload? {
        if case let .valid(payload) = diagnoseGroupJoinUrl(raw) {
            return payload
        }
        return nil
    }

    public static func parseDeepLink(_ raw: String) -> IncomingDeepLink? {
        if let groupPayload = parseGroupJoinUrl(raw) {
            return .groupJoin(groupPayload)
        }
        if let pairPayload = parsePairUrl(raw) {
            return .pair(pairPayload)
        }
        return nil
    }

    public static func parseManualEndpoint(_ input: String) -> DeviceEndpoint? {
        var clean = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        if clean.contains(where: { $0.isWhitespace || "?#\\@".contains($0) }) { return nil }

        let scheme: String
        let defaultPort: Int
        if clean.lowercased().hasPrefix("https://") {
            scheme = "https"
            defaultPort = 443
            clean = String(clean.dropFirst("https://".count))
        } else if clean.lowercased().hasPrefix("http://") {
            scheme = "http"
            defaultPort = MirrorConstants.defaultPort
            clean = String(clean.dropFirst("http://".count))
        } else {
            scheme = "http"
            defaultPort = MirrorConstants.defaultPort
        }

        while clean.hasSuffix("/") { clean.removeLast() }
        guard !clean.isEmpty, !clean.contains("/") else { return nil }

        guard let parsed = parseHostAndPort(clean) else { return nil }
        let hasExplicitPort: Bool
        if clean.hasPrefix("[") {
            if let closeIdx = clean.firstIndex(of: "]") {
                hasExplicitPort = clean[clean.index(after: closeIdx)...].hasPrefix(":")
            } else {
                return nil
            }
        } else {
            hasExplicitPort = clean.contains(":")
        }
        let port = hasExplicitPort ? parsed.port : defaultPort
        return DeviceEndpoint(kind: .manual, scheme: scheme, host: parsed.host, port: port, label: "Manual")
    }
}
