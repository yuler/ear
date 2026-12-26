import Foundation

/// Data path contract shared with `desktop/env.ts`, `desktop/library/paths.ts`, and `cli/`.
public struct DataPaths: Sendable, Equatable {
    public static let bundleIdentifier = "dev.yuler.ear"

    public let dataDir: URL
    public let defaultDownloadFolder: URL

    public init(dataDir: URL, defaultDownloadFolder: URL) {
        self.dataDir = dataDir
        self.defaultDownloadFolder = defaultDownloadFolder
    }

    /// Resolves paths using the current process environment and bundle metadata.
    public static func current(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default,
        bundleShortVersion: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
        bundleIdentifier: String? = Bundle.main.bundleIdentifier,
        isDebugBuild: Bool = Self.defaultIsDebugBuild
    ) -> DataPaths {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let baseDataDir = appSupport.appendingPathComponent(Self.bundleIdentifier, isDirectory: true)
        let resolvedDataDir = resolveDataDir(
            baseDataDir: baseDataDir,
            environment: environment,
            bundleShortVersion: bundleShortVersion,
            bundleIdentifier: bundleIdentifier,
            isDebugBuild: isDebugBuild
        )
        let downloads = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        return DataPaths(dataDir: resolvedDataDir, defaultDownloadFolder: downloads)
    }

    public static var defaultIsDebugBuild: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    /// Returns true when running in local development mode.
    ///
    /// Matches `desktop/env.ts`:
    /// - `EAR_ENV=dev` forces dev mode
    /// - `EAR_ENV=prod` forces prod mode
    /// - Otherwise, `.dev` bundle IDs, `"0.0.0"` version, or Debug builds default to dev mode
    public static func isDevMode(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundleShortVersion: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
        bundleIdentifier: String? = Bundle.main.bundleIdentifier,
        isDebugBuild: Bool = Self.defaultIsDebugBuild
    ) -> Bool {
        let override = environment["EAR_ENV"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if override == "dev" { return true }
        if override == "prod" { return false }
        if bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(".dev") == true {
            return true
        }
        if bundleShortVersion?.trimmingCharacters(in: .whitespacesAndNewlines) == "0.0.0" {
            return true
        }
        return isDebugBuild
    }

    /// Resolves the effective app data directory.
    ///
    /// - Honors `EAR_DATA_DIR` when explicitly provided.
    /// - In Dev mode, isolates data under `<baseDataDir>/dev` so Production data is untouched.
    public static func resolveDataDir(
        baseDataDir: URL,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundleShortVersion: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
        bundleIdentifier: String? = Bundle.main.bundleIdentifier,
        isDebugBuild: Bool = Self.defaultIsDebugBuild
    ) -> URL {
        if let override = environment["EAR_DATA_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty {
            let expanded = (override as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL
        }
        if isDevMode(
            environment: environment,
            bundleShortVersion: bundleShortVersion,
            bundleIdentifier: bundleIdentifier,
            isDebugBuild: isDebugBuild
        ) {
            return baseDataDir.appendingPathComponent("dev", isDirectory: true).standardizedFileURL
        }
        return baseDataDir.standardizedFileURL
    }

    /// Where video/audio files land (`~/Downloads` or a user-chosen folder).
    public func mediaRoot(downloadFolder: String? = nil) -> URL {
        if let folder = downloadFolder?.trimmingCharacters(in: .whitespacesAndNewlines),
           !folder.isEmpty {
            let expanded = (folder as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL
        }
        return defaultDownloadFolder.standardizedFileURL
    }

    /// App-private library metadata root: `<dataDir>/library`.
    public var libraryRoot: URL {
        dataDir.appendingPathComponent("library", isDirectory: true)
    }

    /// Per-video captions and assets directory: `library/<videoId>/`.
    public func entryDir(videoId: String) -> URL {
        libraryRoot.appendingPathComponent(videoId, isDirectory: true)
    }

    /// Entry metadata file: `library/<videoId>.json`.
    public func entryMetaFile(videoId: String) -> URL {
        libraryRoot.appendingPathComponent("\(videoId).json", isDirectory: false)
    }

    public func captionsFile(videoId: String) -> URL {
        entryDir(videoId: videoId).appendingPathComponent("captions.json", isDirectory: false)
    }

    public func secondaryCaptionsFile(videoId: String) -> URL {
        entryDir(videoId: videoId).appendingPathComponent("captions.secondary.json", isDirectory: false)
    }

    public func posterFile(videoId: String) -> URL {
        entryDir(videoId: videoId).appendingPathComponent("poster.jpg", isDirectory: false)
    }

    /// Dedup index: `library/archive.jsonl`.
    public var archiveFile: URL {
        libraryRoot.appendingPathComponent("archive.jsonl", isDirectory: false)
    }

    /// Staged captions root for iOS-only videos: `<dataDir>/mirror-captions`.
    public var stagedCaptionsRoot: URL {
        dataDir.appendingPathComponent("mirror-captions", isDirectory: true)
    }

    /// Unified study state root: `<dataDir>/study`.
    public var studyRoot: URL {
        dataDir.appendingPathComponent("study", isDirectory: true)
    }

    /// Per-video study state file: `<dataDir>/study/<videoId>.json`.
    public func studyFile(videoId: String) -> URL {
        studyRoot.appendingPathComponent("\(videoId).json", isDirectory: false)
    }

    public func videoFile(videoId: String, ext: String = "mp4", downloadFolder: String? = nil) -> URL {
        mediaRoot(downloadFolder: downloadFolder).appendingPathComponent("\(videoId).\(ext)", isDirectory: false)
    }

    public func audioFile(videoId: String, ext: String = "m4a", downloadFolder: String? = nil) -> URL {
        mediaRoot(downloadFolder: downloadFolder).appendingPathComponent("\(videoId).\(ext)", isDirectory: false)
    }
}
