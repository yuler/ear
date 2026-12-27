import AppKit
import CoreImage
import Foundation
import Observation

public enum DeviceRole: String, Codable, Equatable, Sendable {
    case hub
    case mobile
}

public enum EndpointKind: String, Codable, Equatable, Sendable {
    case bonjour
    case lan
    case tailscale
    case manual
}

public struct DeviceEndpoint: Identifiable, Codable, Equatable, Sendable {
    public var id: String { "\(kind.rawValue):\(scheme)://\(host):\(port)" }
    public let kind: EndpointKind
    public let scheme: String
    public let host: String
    public let port: Int
    public let label: String?

    public init(
        kind: EndpointKind,
        scheme: String = "http",
        host: String,
        port: Int,
        label: String? = nil
    ) {
        self.kind = kind
        self.scheme = scheme
        self.host = host
        self.port = port
        self.label = label
    }

    public var urlString: String {
        let isDefaultPort = (scheme == "http" && port == 80) || (scheme == "https" && port == 443)
        return isDefaultPort ? "\(scheme)://\(host)" : "\(scheme)://\(host):\(port)"
    }
}

public struct MirrorDeviceVideo: Identifiable, Codable, Equatable, Sendable {
    public var id: String { videoId }
    public let videoId: String
    public let title: String
    public let thumbnailUrl: String
    public let url: String?
    public let durationMs: Int64?
    public let hasCaptions: Bool
    public let hasSecondaryCaptions: Bool
    public let subtitleLabel: String?
    public let subtitleIsAuto: Bool?
    public let secondarySubtitleLabel: String?
    public let secondarySubtitleIsAuto: Bool?
    public let updatedAt: Int64

    public init(
        videoId: String,
        title: String,
        thumbnailUrl: String = "",
        url: String? = nil,
        durationMs: Int64? = nil,
        hasCaptions: Bool = false,
        hasSecondaryCaptions: Bool = false,
        subtitleLabel: String? = nil,
        subtitleIsAuto: Bool? = nil,
        secondarySubtitleLabel: String? = nil,
        secondarySubtitleIsAuto: Bool? = nil,
        updatedAt: Int64 = 0
    ) {
        self.videoId = videoId
        self.title = title
        self.thumbnailUrl = thumbnailUrl
        self.url = url
        self.durationMs = durationMs
        self.hasCaptions = hasCaptions
        self.hasSecondaryCaptions = hasSecondaryCaptions
        self.subtitleLabel = subtitleLabel
        self.subtitleIsAuto = subtitleIsAuto
        self.secondarySubtitleLabel = secondarySubtitleLabel
        self.secondarySubtitleIsAuto = secondarySubtitleIsAuto
        self.updatedAt = updatedAt
    }

    public var resolvedThumbnailURL: URL? {
        if !thumbnailUrl.isEmpty, let parsed = URL(string: thumbnailUrl) {
            return parsed
        }
        return URL(string: YouTubeURLParser.defaultThumbnailURL(videoId: videoId))
    }

    public var formattedDuration: String? {
        guard let durationMs, durationMs > 0 else { return nil }
        return MediaFormatters.formatDuration(ms: durationMs)
    }
}

public struct MirrorDevice: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let pairedAt: Int64
    public let lastSeenAt: Int64
    public let syncedCount: Int
    public let totalCount: Int
    public let background: Bool
    public let online: Bool
    public let inventory: [MirrorDeviceVideo]?
    public let inventoryUpdatedAt: Int64?
    public let role: DeviceRole?
    public let endpoints: [DeviceEndpoint]?

    public init(
        id: String,
        name: String,
        pairedAt: Int64 = 0,
        lastSeenAt: Int64 = 0,
        syncedCount: Int = 0,
        totalCount: Int = 0,
        background: Bool = false,
        online: Bool = false,
        inventory: [MirrorDeviceVideo]? = nil,
        inventoryUpdatedAt: Int64? = nil,
        role: DeviceRole? = nil,
        endpoints: [DeviceEndpoint]? = nil
    ) {
        self.id = id
        self.name = name
        self.pairedAt = pairedAt
        self.lastSeenAt = lastSeenAt
        self.syncedCount = syncedCount
        self.totalCount = totalCount
        self.background = background
        self.online = online
        self.inventory = inventory
        self.inventoryUpdatedAt = inventoryUpdatedAt
        self.role = role
        self.endpoints = endpoints
    }
}

public struct MirrorServerSnapshot: Codable, Equatable, Sendable {
    public let serverId: String
    public let serverName: String
    public let shortName: String
    public let host: String
    public let port: Int
    public let code: String
    public let codeExpiresAt: Int64
    public let pairUrl: String
    public let pairLocked: Bool?
    public let pairLockedUntil: Int64?
    public let pairAttemptsRemaining: Int?
    public let libraryCount: Int
    public let devices: [MirrorDevice]
    public let groupId: String?
    public let groupName: String?
    public let groupKeyVersion: Int?
    public let role: DeviceRole?
    public let endpoints: [DeviceEndpoint]?
    public let manualEndpoint: String?
    public let revokedDeviceIds: [String]?
    public let activeSessions: [NowPlayingPresence]?

    public init(
        serverId: String,
        serverName: String,
        shortName: String,
        host: String,
        port: Int,
        code: String,
        codeExpiresAt: Int64,
        pairUrl: String,
        pairLocked: Bool? = nil,
        pairLockedUntil: Int64? = nil,
        pairAttemptsRemaining: Int? = nil,
        libraryCount: Int,
        devices: [MirrorDevice],
        groupId: String? = nil,
        groupName: String? = nil,
        groupKeyVersion: Int? = nil,
        role: DeviceRole? = nil,
        endpoints: [DeviceEndpoint]? = nil,
        manualEndpoint: String? = nil,
        revokedDeviceIds: [String]? = nil,
        activeSessions: [NowPlayingPresence]? = nil
    ) {
        self.serverId = serverId
        self.serverName = serverName
        self.shortName = shortName
        self.host = host
        self.port = port
        self.code = code
        self.codeExpiresAt = codeExpiresAt
        self.pairUrl = pairUrl
        self.pairLocked = pairLocked
        self.pairLockedUntil = pairLockedUntil
        self.pairAttemptsRemaining = pairAttemptsRemaining
        self.libraryCount = libraryCount
        self.devices = devices
        self.groupId = groupId
        self.groupName = groupName
        self.groupKeyVersion = groupKeyVersion
        self.role = role
        self.endpoints = endpoints
        self.manualEndpoint = manualEndpoint
        self.revokedDeviceIds = revokedDeviceIds
        self.activeSessions = activeSessions
    }

    public var lanAddress: String {
        "http://\(host):\(port)"
    }

    public var shortGroupId: String? {
        guard let groupId, !groupId.isEmpty else { return nil }
        return String(groupId.prefix(8))
    }

    public var effectiveEndpoints: [DeviceEndpoint] {
        if let endpoints, !endpoints.isEmpty {
            return endpoints
        }
        return [DeviceEndpoint(kind: .lan, scheme: "http", host: host, port: port)]
    }

    public var onlineDeviceCount: Int {
        devices.filter(\.online).count
    }

    public var remoteActiveSessions: [NowPlayingPresence] {
        (activeSessions ?? [])
            .filter { $0.deviceId != serverId && !$0.videoId.isEmpty }
            .sorted { lhs, rhs in
                if lhs.isPlaying != rhs.isPlaying { return lhs.isPlaying }
                return lhs.updatedAt > rhs.updatedAt
            }
    }
}

public enum MirrorServeEvent: Equatable, Sendable {
    case ready(MirrorServerSnapshot)
    case state(MirrorServerSnapshot)
    case error(String)
    case remoteCommand(RemoteControlCommand)
    case remoteStates([RemotePlaybackState])
}

/// Manages the `ear serve` LAN mirror child process for iOS pairing and sync.
@MainActor
@Observable
public final class MirrorService {
    private let paths: DataPaths
    private let cliRunner: EarCLIRunner

    public private(set) var isRunning = false
    public private(set) var isStarting = false
    public private(set) var snapshot: MirrorServerSnapshot?
    public private(set) var remoteStates: [RemotePlaybackState] = []
    public private(set) var qrImage: NSImage?
    public private(set) var errorMessage: String?
    @ObservationIgnored public var onRemoteCommand: ((RemoteControlCommand) -> Void)?

    @ObservationIgnored private var activeProcess: Process?
    @ObservationIgnored private var stdinHandle: FileHandle?
    @ObservationIgnored private var readerTask: Task<Void, Never>?
    @ObservationIgnored private let bonjourAdvertiser = GroupBonjourAdvertiser()

    public init(paths: DataPaths = .current(), cliRunner: EarCLIRunner = EarCLIRunner()) {
        self.paths = paths
        self.cliRunner = cliRunner
    }

    /// Parses one NDJSON line emitted by `ear serve --json`.
    public static func parseServeEventLine(_ line: String) -> MirrorServeEvent? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8) else {
            return nil
        }

        struct RawEvent: Decodable {
            let type: String?
            let state: MirrorServerSnapshot?
            let message: String?
            let command: RemoteControlCommand?
            let states: [RemotePlaybackState]?
        }

        guard let decoded = try? JSONDecoder().decode(RawEvent.self, from: data) else {
            return nil
        }
        switch decoded.type {
        case "ready":
            if let state = decoded.state { return .ready(state) }
        case "state":
            if let state = decoded.state { return .state(state) }
        case "error":
            if let message = decoded.message { return .error(message) }
        case "remote_command":
            if let command = decoded.command { return .remoteCommand(command) }
        case "remote_states":
            if let states = decoded.states { return .remoteStates(states) }
        default:
            break
        }
        return nil
    }

    /// Generates a crisp QR code `NSImage` for the given `ear://pair?...` URL using CoreImage.
    public static func generateQRImage(from payload: String, scale: CGFloat = 8.0) -> NSImage? {
        guard !payload.isEmpty, let data = payload.data(using: .utf8) else {
            return nil
        }
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else {
            return nil
        }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")

        guard let outputImage = filter.outputImage else {
            return nil
        }
        let transform = CGAffineTransform(scaleX: scale, y: scale)
        let scaled = outputImage.transformed(by: transform)
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: scaled.extent.width, height: scaled.extent.height))
    }

    public func start() {
        guard !isRunning && !isStarting else { return }

        errorMessage = nil
        isStarting = true

        let binary: URL
        do {
            binary = try cliRunner.resolvedExecutableURL()
        } catch {
            isStarting = false
            errorMessage = error.localizedDescription
            return
        }

        let process = Process()
        process.executableURL = binary
        process.arguments = [
            "serve",
            "--json",
            "--control-stdin",
            "--library-dir",
            paths.libraryRoot.path,
        ]
        process.environment = cliRunner.baseEnvironment

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            isStarting = false
            errorMessage = error.localizedDescription
            return
        }

        activeProcess = process
        stdinHandle = stdinPipe.fileHandleForWriting

        readerTask = Task { [weak self] in
            let stdoutTask = Task {
                for try await line in stdoutPipe.fileHandleForReading.bytes.lines {
                    guard let event = Self.parseServeEventLine(line) else { continue }
                    await MainActor.run { [weak self] in
                        self?.handleEvent(event)
                    }
                }
            }

            let stderrTask = Task {
                for try await line in stderrPipe.fileHandleForReading.bytes.lines {
                    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { continue }
                    await MainActor.run { [weak self] in
                        guard let self, self.activeProcess === process else { return }
                        if !self.isRunning {
                            self.errorMessage = trimmed
                        }
                    }
                }
            }

            let exitCode: Int32 = await Task.detached(priority: .userInitiated) {
                process.waitUntilExit()
                return process.terminationStatus
            }.value

            _ = try? await stdoutTask.value
            _ = try? await stderrTask.value

            await MainActor.run { [weak self] in
                guard let self else { return }
                // A previous serve process can exit after a new one has started.
                guard self.activeProcess === process || self.activeProcess == nil else { return }
                if self.activeProcess === process {
                    self.activeProcess = nil
                    self.stdinHandle = nil
                }
                self.isStarting = false
                self.isRunning = false
                self.remoteStates = []
                self.bonjourAdvertiser.stop()
                if exitCode != 0 && self.errorMessage == nil {
                    self.errorMessage = "ear serve exited with status \(exitCode)."
                }
            }
        }
    }

    public func stop() {
        readerTask?.cancel()
        readerTask = nil

        if let process = activeProcess {
            sendControlCommand(["cmd": "stop"])
            if process.isRunning {
                process.terminate()
            }
        }
        activeProcess = nil
        stdinHandle = nil
        isRunning = false
        isStarting = false
        remoteStates = []
        bonjourAdvertiser.stop()
    }

    public func refreshCode() {
        sendControlCommand(["cmd": "refresh_code"])
    }

    public func removeDevice(id deviceId: String) {
        sendControlCommand(["cmd": "remove_device", "deviceId": deviceId])
    }

    public func resetGroupKey() {
        sendControlCommand(["cmd": "reset_group_key"])
    }

    public func setManualEndpoint(_ url: String) {
        sendControlCommand([
            "cmd": "set_manual_endpoint",
            "url": url.trimmingCharacters(in: .whitespacesAndNewlines),
        ])
    }

    public func reportNowPlaying(_ presence: NowPlayingPresence?) {
        guard let line = Self.encodeSetNowPlayingCommand(presence) else { return }
        writeControlLine(line)
    }

    /// Encodes the `set_now_playing` control-stdin JSON line (`nowPlaying` is explicit `null` when clearing).
    public static func encodeSetNowPlayingCommand(_ presence: NowPlayingPresence?) -> String? {
        struct Payload: Encodable {
            let cmd = "set_now_playing"
            let nowPlaying: NowPlayingPresence?

            enum CodingKeys: String, CodingKey {
                case cmd
                case nowPlaying
            }

            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(cmd, forKey: .cmd)
                if let nowPlaying {
                    try container.encode(nowPlaying, forKey: .nowPlaying)
                } else {
                    try container.encodeNil(forKey: .nowPlaying)
                }
            }
        }

        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(Payload(nowPlaying: presence)),
              let line = String(data: data, encoding: .utf8) else {
            return nil
        }
        return line
    }

    private func handleEvent(_ event: MirrorServeEvent) {
        switch event {
        case .ready(let state), .state(let state):
            let previousURL = snapshot?.pairUrl
            snapshot = state
            isStarting = false
            isRunning = true
            errorMessage = nil
            if previousURL != state.pairUrl || qrImage == nil {
                qrImage = Self.generateQRImage(from: state.pairUrl)
            }
            if let groupId = state.groupId, !groupId.isEmpty, state.port > 0 {
                let advertiseName = state.shortName.isEmpty ? state.serverName : state.shortName
                bonjourAdvertiser.start(
                    groupId: groupId,
                    deviceId: state.serverId,
                    name: advertiseName,
                    port: state.port
                )
            } else {
                bonjourAdvertiser.stop()
            }
        case .error(let message):
            errorMessage = message
        case .remoteCommand(let command):
            onRemoteCommand?(command)
        case .remoteStates(let states):
            remoteStates = states
        }
    }

    private func sendControlCommand(_ payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let line = String(data: data, encoding: .utf8) else {
            return
        }
        writeControlLine(line)
    }

    func writeControlLine(_ line: String) {
        guard let handle = stdinHandle,
              let bytes = (line + "\n").data(using: .utf8) else {
            return
        }
        try? handle.write(contentsOf: bytes)
    }
}
