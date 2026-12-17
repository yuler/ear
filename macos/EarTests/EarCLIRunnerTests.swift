import XCTest
@testable import Ear

final class EarCLIRunnerTests: XCTestCase {
    private let bundleURL = URL(fileURLWithPath: "/Applications/Ear.app", isDirectory: true)
    private let homeURL = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
    private let repoURL = URL(fileURLWithPath: "/Users/tester/Projects/ear", isDirectory: true)

    func testBinaryLocatorPriorityOrder() {
        let envPath = "/custom/bin/ear"
        let bundleHelperPath = "/Applications/Ear.app/Contents/Helpers/ear"
        let debugTargetPath = "/Users/tester/Projects/ear/cli/target/debug/ear"
        let localBinPath = "/Users/tester/.local/bin/ear"

        // 1. EAR_CLI_BIN wins over everything else.
        let first = EarCLIRunner.locateBinary(
            environment: ["EAR_CLI_BIN": envPath],
            bundleURL: bundleURL,
            homeDirectory: homeURL,
            debugRepoRoot: repoURL,
            isDebugBuild: true,
            isExecutable: { [envPath, bundleHelperPath, debugTargetPath, localBinPath].contains($0.path) }
        )
        XCTAssertEqual(first?.path, envPath)

        // 2. Bundle helper wins when EAR_CLI_BIN is unset.
        let second = EarCLIRunner.locateBinary(
            environment: [:],
            bundleURL: bundleURL,
            homeDirectory: homeURL,
            debugRepoRoot: repoURL,
            isDebugBuild: true,
            isExecutable: { [bundleHelperPath, debugTargetPath, localBinPath].contains($0.path) }
        )
        XCTAssertEqual(second?.path, bundleHelperPath)

        // 3. cli/target/debug/ear is used in Debug builds when bundle helper is absent.
        let third = EarCLIRunner.locateBinary(
            environment: [:],
            bundleURL: bundleURL,
            homeDirectory: homeURL,
            debugRepoRoot: repoURL,
            isDebugBuild: true,
            isExecutable: { [debugTargetPath, localBinPath].contains($0.path) }
        )
        XCTAssertEqual(third?.path, debugTargetPath)

        // 4. cli/target/debug/ear is skipped in Release builds, falling back to ~/.local/bin/ear.
        let fourth = EarCLIRunner.locateBinary(
            environment: [:],
            bundleURL: bundleURL,
            homeDirectory: homeURL,
            debugRepoRoot: repoURL,
            isDebugBuild: false,
            isExecutable: { [debugTargetPath, localBinPath].contains($0.path) }
        )
        XCTAssertEqual(fourth?.path, localBinPath)
    }

    func testRunJSONDecodesStructuredOutput() async throws {
        struct Payload: Decodable, Equatable {
            let status: String
            let count: Int
        }

        let runner = EarCLIRunner(executableURL: URL(fileURLWithPath: "/bin/sh"))
        let payload = try await runner.runJSON(
            Payload.self,
            arguments: ["-c", "printf '{\"status\":\"ok\",\"count\":42}'"]
        )
        XCTAssertEqual(payload, Payload(status: "ok", count: 42))
    }

    func testStreamLinesYieldsStdoutAndStderr() async throws {
        let runner = EarCLIRunner(executableURL: URL(fileURLWithPath: "/bin/sh"))
        var stdoutLines: [String] = []
        var stderrLines: [String] = []

        for try await event in runner.streamLines(arguments: ["-c", "echo out1; echo err1 >&2; echo out2"]) {
            switch event {
            case .stdout(let line):
                stdoutLines.append(line)
            case .stderr(let line):
                stderrLines.append(line)
            }
        }

        XCTAssertEqual(stdoutLines, ["out1", "out2"])
        XCTAssertEqual(stderrLines, ["err1"])
    }

    func testStreamLinesThrowsOnNonZeroExit() async {
        let runner = EarCLIRunner(executableURL: URL(fileURLWithPath: "/bin/sh"))
        do {
            for try await _ in runner.streamLines(arguments: ["-c", "echo boom >&2; exit 7"]) {}
            XCTFail("Expected nonZeroExit error")
        } catch let error as EarCLIError {
            XCTAssertEqual(error, .nonZeroExit(code: 7, stderr: "boom"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testRunCancellationTerminatesChildProcess() async {
        let runner = EarCLIRunner(executableURL: URL(fileURLWithPath: "/bin/sleep"))
        let task = Task {
            try await runner.run(arguments: ["30"])
        }

        try? await Task.sleep(for: .milliseconds(100))
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch let error as EarCLIError {
            XCTAssertEqual(error, .cancelled)
        } catch is CancellationError {
            // Also acceptable if cancelled before Process.run().
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
