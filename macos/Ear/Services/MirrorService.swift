import AppKit
import CoreImage
import Foundation
import Observation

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
        inventoryUpdatedAt: Int64? = nil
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

    public var lanAddress: String {
        "http://\(host):\(port)"
    }
}

public enum MirrorServeEvent: Equatable, Sendable {
    case ready(MirrorServerSnapshot)
    case state(MirrorServerSnapshot)
    case error(String)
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
    public private(set) var qrImage: NSImage?
    public private(set) var errorMessage: String?

    @ObservationIgnored private var activeProcess: Process?
    @ObservationIgnored private var stdinHandle: FileHandle?
    @ObservationIgnored private var readerTask: Task<Void, Never>?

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
    }

    public func refreshCode() {
        sendControlCommand(["cmd": "refresh_code"])
    }

    public func removeDevice(id deviceId: String) {
        sendControlCommand(["cmd": "remove_device", "deviceId": deviceId])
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
        case .error(let message):
            errorMessage = message
        }
    }

    private func sendControlCommand(_ payload: [String: String]) {
        guard let handle = stdinHandle,
              let data = try? JSONSerialization.data(withJSONObject: payload),
              var line = String(data: data, encoding: .utf8) else {
            return
        }
        line.append("\n")
        if let bytes = line.data(using: .utf8) {
            try? handle.write(contentsOf: bytes)
        }
    }
}
