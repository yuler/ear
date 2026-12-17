import Foundation

public struct CLIOutput: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public enum CLIStreamEvent: Sendable, Equatable {
    case stdout(String)
    case stderr(String)
}

public enum EarCLIError: LocalizedError, Equatable {
    case binaryNotFound([String])
    case launchFailed(String)
    case nonZeroExit(code: Int32, stderr: String)
    case invalidJSON(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound(let searched):
            return "Could not locate `ear` CLI binary. Searched: \(searched.joined(separator: ", "))"
        case .launchFailed(let message):
            return "Failed to launch `ear` CLI: \(message)"
        case .nonZeroExit(let code, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "`ear` exited with status \(code)."
            }
            return "`ear` exited with status \(code): \(trimmed)"
        case .invalidJSON(let message):
            return "Failed to decode JSON output from `ear`: \(message)"
        case .cancelled:
            return "`ear` command was cancelled."
        }
    }
}

/// Bridges the Rust `ear` CLI via `Process`, supporting binary discovery,
/// structured JSON execution, line-by-line streaming, and Swift Task cancellation.
public struct EarCLIRunner: Sendable {
    public let executableURL: URL?
    public let baseEnvironment: [String: String]

    public init(
        executableURL: URL? = nil,
        baseEnvironment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.executableURL = executableURL
        self.baseEnvironment = baseEnvironment
    }

    /// Locates the `ear` CLI binary in documented priority order:
    /// 1. `EAR_CLI_BIN` environment variable
    /// 2. `Bundle.main` `Contents/Helpers/ear`
    /// 3. `cli/target/debug/ear` (Debug builds only)
    /// 4. `~/.local/bin/ear`
    public static func locateBinary(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundleURL: URL = Bundle.main.bundleURL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        debugRepoRoot: URL? = Self.defaultDebugRepoRoot(),
        isDebugBuild: Bool = DataPaths.defaultIsDebugBuild,
        isExecutable: (URL) -> Bool = { FileManager.default.isExecutableFile(atPath: $0.path) }
    ) -> URL? {
        for candidate in candidateBinaryURLs(
            environment: environment,
            bundleURL: bundleURL,
            homeDirectory: homeDirectory,
            debugRepoRoot: debugRepoRoot,
            isDebugBuild: isDebugBuild
        ) {
            if isExecutable(candidate) {
                return candidate
            }
        }
        return nil
    }

    public static func candidateBinaryURLs(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundleURL: URL = Bundle.main.bundleURL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        debugRepoRoot: URL? = Self.defaultDebugRepoRoot(),
        isDebugBuild: Bool = DataPaths.defaultIsDebugBuild
    ) -> [URL] {
        var candidates: [URL] = []

        if let envBin = environment["EAR_CLI_BIN"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envBin.isEmpty {
            let expanded = (envBin as NSString).expandingTildeInPath
            candidates.append(URL(fileURLWithPath: expanded).standardizedFileURL)
        }

        candidates.append(
            bundleURL
                .appendingPathComponent("Contents/Helpers/ear", isDirectory: false)
                .standardizedFileURL
        )

        if isDebugBuild, let repoRoot = debugRepoRoot {
            candidates.append(
                repoRoot
                    .appendingPathComponent("cli/target/debug/ear", isDirectory: false)
                    .standardizedFileURL
            )
        }

        candidates.append(
            homeDirectory
                .appendingPathComponent(".local/bin/ear", isDirectory: false)
                .standardizedFileURL
        )

        return candidates
    }

    public static func defaultDebugRepoRoot(sourceFile: StaticString = #filePath) -> URL? {
        #if DEBUG
        // `macos/Ear/Services/EarCLIRunner.swift` -> repo root is 4 levels up.
        let fileURL = URL(fileURLWithPath: "\(sourceFile)")
        let repoRoot = fileURL
            .deletingLastPathComponent() // Services
            .deletingLastPathComponent() // Ear
            .deletingLastPathComponent() // macos
            .deletingLastPathComponent() // repo root
        return repoRoot.standardizedFileURL
        #else
        return nil
        #endif
    }

    public func resolvedExecutableURL() throws -> URL {
        if let executableURL {
            return executableURL
        }
        if let found = Self.locateBinary(environment: baseEnvironment) {
            return found
        }
        let searched = Self.candidateBinaryURLs(environment: baseEnvironment).map(\.path)
        throw EarCLIError.binaryNotFound(searched)
    }

    /// Runs a command to completion, returning exit code, stdout, and stderr.
    /// Supports Swift Task cancellation by terminating the underlying `Process`.
    public func run(
        arguments: [String],
        environment extraEnvironment: [String: String] = [:]
    ) async throws -> CLIOutput {
        let binary = try resolvedExecutableURL()
        let mergedEnv = baseEnvironment.merging(extraEnvironment) { _, new in new }

        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        process.environment = mergedEnv

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let state = ProcessCancellationState(process: process)

        return try await withTaskCancellationHandler {
            try Task.checkCancellation()

            do {
                try process.run()
            } catch {
                throw EarCLIError.launchFailed(error.localizedDescription)
            }

            if Task.isCancelled {
                state.cancel()
                throw EarCLIError.cancelled
            }

            async let stdoutData = Self.readAll(from: stdoutPipe.fileHandleForReading)
            async let stderrData = Self.readAll(from: stderrPipe.fileHandleForReading)
            let exitCode = await Self.waitForExit(of: process)
            let out = String(decoding: await stdoutData, as: UTF8.self)
            let err = String(decoding: await stderrData, as: UTF8.self)

            if state.wasCancelled || Task.isCancelled {
                throw EarCLIError.cancelled
            }

            return CLIOutput(exitCode: exitCode, stdout: out, stderr: err)
        } onCancel: {
            state.cancel()
        }
    }

    /// Runs a command and decodes its stdout as JSON.
    public func runJSON<T: Decodable>(
        _ type: T.Type,
        arguments: [String],
        environment extraEnvironment: [String: String] = [:],
        decoder: JSONDecoder = JSONDecoder()
    ) async throws -> T {
        let output = try await run(arguments: arguments, environment: extraEnvironment)
        if output.exitCode != 0 {
            throw EarCLIError.nonZeroExit(code: output.exitCode, stderr: output.stderr)
        }
        guard let data = output.stdout.data(using: .utf8) else {
            throw EarCLIError.invalidJSON("Stdout was not valid UTF-8.")
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw EarCLIError.invalidJSON(error.localizedDescription)
        }
    }

    /// Streams stdout and stderr lines incrementally as the child process runs.
    /// Terminates the process if the stream consumer cancels iteration.
    public func streamLines(
        arguments: [String],
        environment extraEnvironment: [String: String] = [:]
    ) -> AsyncThrowingStream<CLIStreamEvent, Error> {
        let env = baseEnvironment.merging(extraEnvironment) { _, new in new }

        return AsyncThrowingStream { continuation in
            let binary: URL
            do {
                binary = try self.resolvedExecutableURL()
            } catch {
                continuation.finish(throwing: error)
                return
            }

            let process = Process()
            process.executableURL = binary
            process.arguments = arguments
            process.environment = env

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            let state = ProcessCancellationState(process: process)

            let worker = Task {
                do {
                    try process.run()
                } catch {
                    continuation.finish(throwing: EarCLIError.launchFailed(error.localizedDescription))
                    return
                }

                let stderrBuffer = LockedStringBuffer()

                let stdoutTask = Task {
                    for try await line in stdoutPipe.fileHandleForReading.bytes.lines {
                        continuation.yield(.stdout(line))
                    }
                }

                let stderrTask = Task {
                    for try await line in stderrPipe.fileHandleForReading.bytes.lines {
                        stderrBuffer.append(line)
                        continuation.yield(.stderr(line))
                    }
                }

                let exitCode = await Self.waitForExit(of: process)
                _ = try? await stdoutTask.value
                _ = try? await stderrTask.value

                if state.wasCancelled || Task.isCancelled {
                    continuation.finish(throwing: EarCLIError.cancelled)
                    return
                }

                if exitCode != 0 {
                    continuation.finish(
                        throwing: EarCLIError.nonZeroExit(code: exitCode, stderr: stderrBuffer.value)
                    )
                } else {
                    continuation.finish()
                }
            }

            continuation.onTermination = { _ in
                state.cancel()
                worker.cancel()
            }
        }
    }

    private static func readAll(from handle: FileHandle) async -> Data {
        await Task.detached(priority: .userInitiated) {
            handle.readDataToEndOfFile()
        }.value
    }

    private static func waitForExit(of process: Process) async -> Int32 {
        await Task.detached(priority: .userInitiated) {
            process.waitUntilExit()
            return process.terminationStatus
        }.value
    }
}

private final class ProcessCancellationState: @unchecked Sendable {
    private let lock = NSLock()
    private let process: Process
    private var cancelled = false

    init(process: Process) {
        self.process = process
    }

    var wasCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let running = process.isRunning
        lock.unlock()

        if running {
            process.terminate()
        }
    }
}

private final class LockedStringBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func append(_ line: String) {
        lock.lock()
        lines.append(line)
        lock.unlock()
    }

    var value: String {
        lock.lock()
        defer { lock.unlock() }
        return lines.joined(separator: "\n")
    }
}
