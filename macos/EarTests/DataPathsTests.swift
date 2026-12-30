import XCTest
@testable import Ear

final class DataPathsTests: XCTestCase {
    private let baseDir = URL(fileURLWithPath: "/Users/tester/Library/Application Support/dev.yuler.ear", isDirectory: true)
    private let downloadsDir = URL(fileURLWithPath: "/Users/tester/Downloads", isDirectory: true)

    func testProductionDataDirUsesBaseDirectory() {
        let resolved = DataPaths.resolveDataDir(
            baseDataDir: baseDir,
            environment: [:],
            bundleShortVersion: "1.2.3",
            isDebugBuild: false
        )
        XCTAssertEqual(resolved.path, "/Users/tester/Library/Application Support/dev.yuler.ear")
    }

    func testDevIsolationForDebugPlaceholderAndCanaryBundleId() {
        let debugResolved = DataPaths.resolveDataDir(
            baseDataDir: baseDir,
            environment: [:],
            bundleShortVersion: "1.2.3",
            bundleIdentifier: "dev.yuler.ear",
            isDebugBuild: true
        )
        XCTAssertEqual(debugResolved.path, "/Users/tester/Library/Application Support/dev.yuler.ear/dev")

        let placeholderResolved = DataPaths.resolveDataDir(
            baseDataDir: baseDir,
            environment: [:],
            bundleShortVersion: "0.0.0",
            bundleIdentifier: "dev.yuler.ear",
            isDebugBuild: false
        )
        XCTAssertEqual(placeholderResolved.path, "/Users/tester/Library/Application Support/dev.yuler.ear/dev")

        let canaryResolved = DataPaths.resolveDataDir(
            baseDataDir: baseDir,
            environment: [:],
            bundleShortVersion: "1.2.3",
            bundleIdentifier: "dev.yuler.ear.dev",
            isDebugBuild: false
        )
        XCTAssertEqual(canaryResolved.path, "/Users/tester/Library/Application Support/dev.yuler.ear/dev")
    }

    func testEarEnvOverridesMode() {
        let forceProd = DataPaths.resolveDataDir(
            baseDataDir: baseDir,
            environment: ["EAR_ENV": "PROD"],
            bundleShortVersion: "0.0.0",
            isDebugBuild: true
        )
        XCTAssertEqual(forceProd.path, "/Users/tester/Library/Application Support/dev.yuler.ear")

        let forceDev = DataPaths.resolveDataDir(
            baseDataDir: baseDir,
            environment: ["EAR_ENV": " dev "],
            bundleShortVersion: "2.0.0",
            isDebugBuild: false
        )
        XCTAssertEqual(forceDev.path, "/Users/tester/Library/Application Support/dev.yuler.ear/dev")
    }

    func testEarDataDirOverridesEverything() {
        let custom = DataPaths.resolveDataDir(
            baseDataDir: baseDir,
            environment: ["EAR_DATA_DIR": "/tmp/custom-ear", "EAR_ENV": "dev"],
            bundleShortVersion: "0.0.0",
            isDebugBuild: true
        )
        XCTAssertEqual(custom.path, "/tmp/custom-ear")
    }

    func testPerVideoAndMediaPathsMatchDesktopContract() {
        let paths = DataPaths(dataDir: baseDir, defaultDownloadFolder: downloadsDir)

        XCTAssertEqual(paths.libraryRoot.path, "/Users/tester/Library/Application Support/dev.yuler.ear/library")
        XCTAssertEqual(paths.entryMetaFile(videoId: "abc123").path, "/Users/tester/Library/Application Support/dev.yuler.ear/library/abc123.json")
        XCTAssertEqual(paths.entryDir(videoId: "abc123").path, "/Users/tester/Library/Application Support/dev.yuler.ear/library/abc123")
        XCTAssertEqual(paths.captionsFile(videoId: "abc123").path, "/Users/tester/Library/Application Support/dev.yuler.ear/library/abc123/captions.json")
        XCTAssertEqual(paths.secondaryCaptionsFile(videoId: "abc123").path, "/Users/tester/Library/Application Support/dev.yuler.ear/library/abc123/captions.secondary.json")
        XCTAssertEqual(paths.posterFile(videoId: "abc123").path, "/Users/tester/Library/Application Support/dev.yuler.ear/library/abc123/poster.jpg")
        XCTAssertEqual(paths.archiveFile.path, "/Users/tester/Library/Application Support/dev.yuler.ear/library/archive.jsonl")
        XCTAssertEqual(paths.stagedCaptionsRoot.path, "/Users/tester/Library/Application Support/dev.yuler.ear/mirror-captions")
        XCTAssertEqual(paths.studyRoot.path, "/Users/tester/Library/Application Support/dev.yuler.ear/study")
        XCTAssertEqual(paths.studyFile(videoId: "abc123").path, "/Users/tester/Library/Application Support/dev.yuler.ear/study/abc123.json")

        XCTAssertEqual(paths.videoFile(videoId: "abc123").path, "/Users/tester/Downloads/abc123.mp4")
        XCTAssertEqual(paths.audioFile(videoId: "abc123").path, "/Users/tester/Downloads/abc123.m4a")
        XCTAssertEqual(paths.videoFile(videoId: "abc123", ext: "webm", downloadFolder: "/Volumes/Media").path, "/Volumes/Media/abc123.webm")
    }
}
