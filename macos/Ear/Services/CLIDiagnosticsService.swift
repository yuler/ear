import Foundation
import Observation

public struct DoctorDependencyStatus: Codable, Equatable, Sendable {
    public let name: String
    public let required: Bool
    public let ok: Bool
    public let path: String?
    public let version: String?
    public let details: String?
    public let installCommand: String?

    public init(
        name: String,
        required: Bool = false,
        ok: Bool,
        path: String? = nil,
        version: String? = nil,
        details: String? = nil,
        installCommand: String? = nil
    ) {
        self.name = name
        self.required = required
        self.ok = ok
        self.path = path
        self.version = version
        self.details = details
        self.installCommand = installCommand
    }
}

public struct CLIDiagnosticsReport: Equatable, Sendable {
    public var cliFound: Bool
    public var cliPath: String?
    public var cliVersion: String?
    public var isInstalledInLocalBin: Bool
    public var localBinPath: String
    public var ffmpeg: DoctorDependencyStatus

    public init(
        cliFound: Bool = false,
        cliPath: String? = nil,
        cliVersion: String? = nil,
        isInstalledInLocalBin: Bool = false,
        localBinPath: String = "~/.local/bin/ear",
        ffmpeg: DoctorDependencyStatus = DoctorDependencyStatus(
            name: "ffmpeg",
            ok: false,
            details: "Required for muxing downloaded video and audio tracks",
            installCommand: "brew install ffmpeg"
        )
    ) {
        self.cliFound = cliFound
        self.cliPath = cliPath
        self.cliVersion = cliVersion
        self.isInstalledInLocalBin = isInstalledInLocalBin
        self.localBinPath = localBinPath
        self.ffmpeg = ffmpeg
    }
}

/// Checks `ear` CLI installation, version, and `ffmpeg` availability via `ear doctor --json`.
@MainActor
@Observable
public final class CLIDiagnosticsService {
    private let cliRunner: EarCLIRunner
    private let fileManager: FileManager

    public private(set) var report = CLIDiagnosticsReport()
    public private(set) var isChecking = false
    public private(set) var isInstallingCLI = false
    public private(set) var installMessage: String?

    public init(
        cliRunner: EarCLIRunner = EarCLIRunner(),
        fileManager: FileManager = .default
    ) {
        self.cliRunner = cliRunner
        self.fileManager = fileManager
    }

    /// Parses the `dependencies.ffmpeg` entry from `ear doctor --json`.
    public static func parseDoctorFFmpeg(from output: String) -> DoctorDependencyStatus? {
        struct DoctorDependencies: Decodable {
            let ffmpeg: DoctorDependencyStatus?
        }
        struct DoctorPayload: Decodable {
            let type: String?
            let dependencies: DoctorDependencies?
        }

        let decoder = JSONDecoder()
        for line in output.split(whereSeparator: \.isNewline).reversed() {
            let trimmed = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8) else { continue }
            if let decoded = try? decoder.decode(DoctorPayload.self, from: data),
               let ffmpeg = decoded.dependencies?.ffmpeg {
                return ffmpeg
            }
        }
        return nil
    }

    public static func parseVersionOutput(_ output: String) -> String? {
        let firstLine = output
            .split(whereSeparator: \.isNewline)
            .first
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let firstLine, !firstLine.isEmpty else { return nil }
        return firstLine
    }

    public func refresh() async {
        isChecking = true
        defer { isChecking = false }

        let localBin = fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/bin/ear", isDirectory: false)
        let localInstalled = fileManager.isExecutableFile(atPath: localBin.path)

        let located = try? cliRunner.resolvedExecutableURL()
        var next = CLIDiagnosticsReport(
            cliFound: located != nil,
            cliPath: located?.path,
            cliVersion: nil,
            isInstalledInLocalBin: localInstalled,
            localBinPath: localBin.path,
            ffmpeg: fallbackProbeFFmpeg()
        )

        if located != nil {
            if let versionOut = try? await cliRunner.run(arguments: ["--version"]),
               versionOut.exitCode == 0 {
                next.cliVersion = Self.parseVersionOutput(versionOut.stdout)
            }
            if let doctorOut = try? await cliRunner.run(arguments: ["doctor", "--json"]),
               let ffmpegStatus = Self.parseDoctorFFmpeg(from: doctorOut.stdout) {
                next.ffmpeg = ffmpegStatus
            }
        }

        self.report = next
    }

    public func installCLI() async {
        isInstallingCLI = true
        installMessage = nil
        defer { isInstallingCLI = false }

        do {
            let output = try await cliRunner.run(arguments: ["install-cli"])
            if output.exitCode == 0 {
                let text = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                installMessage = text.isEmpty ? "Installed ear CLI." : text
            } else {
                let err = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                installMessage = err.isEmpty ? "ear install-cli exited with status \(output.exitCode)." : err
            }
        } catch {
            installMessage = error.localizedDescription
        }

        await refresh()
    }

    private func fallbackProbeFFmpeg() -> DoctorDependencyStatus {
        let candidates = [
            "/opt/homebrew/bin/ffmpeg",
            "/usr/local/bin/ffmpeg",
            "/usr/bin/ffmpeg",
        ]
        for path in candidates where fileManager.isExecutableFile(atPath: path) {
            return DoctorDependencyStatus(
                name: "ffmpeg",
                ok: true,
                path: path,
                version: nil,
                details: "Available for audio/video muxing and extraction",
                installCommand: nil
            )
        }
        return DoctorDependencyStatus(
            name: "ffmpeg",
            ok: false,
            path: nil,
            version: nil,
            details: "Required for muxing downloaded video and audio tracks",
            installCommand: "brew install ffmpeg"
        )
    }
}
