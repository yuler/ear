import CryptoKit
import Foundation

public enum MirrorFileStoreError: Error, Equatable, Sendable {
    case unsafeIdentifier
    case offsetMismatch(expected: Int64, actual: Int64)
    case checksumMismatch(expected: String, actual: String)
    case missingPartialFile
}

public protocol MirrorFileStoring: Sendable {
    var documentsDirectoryURL: URL { get }
    func loadStateSync() -> PersistedMobileData?
    func loadState() async -> PersistedMobileData
    func saveState(_ data: PersistedMobileData) async
    func saveLocalItem(_ record: LocalItemRecord) async
    func partialByteCount(videoId: String, ext: String) async -> Int64
    func appendMediaChunk(videoId: String, ext: String, data: Data, expectedOffset: Int64) async throws -> Int64
    func finalizeMedia(videoId: String, title: String, ext: String, expectedSha256: String?) async throws -> String
    func writeCaptions(videoId: String, title: String, data: Data) async throws -> String
    func readCaptions(videoId: String, fileName: String?) async -> Data?
    func writeSecondaryCaptions(videoId: String, title: String, data: Data) async throws -> String
    func readSecondaryCaptions(videoId: String, fileName: String?) async -> Data?
    func mediaURL(videoId: String, fileName: String) async -> URL?
    func writeThumbnail(videoId: String, title: String, data: Data) async throws -> String
    func thumbnailURL(videoId: String, fileName: String) async -> URL?
    func loadStudyState(videoId: String) async -> VideoStudyState
    func saveStudyState(videoId: String, state: VideoStudyState) async
    func removeVideoFiles(
        videoId: String,
        localFileName: String?,
        captionsFileName: String?,
        secondaryCaptionsFileName: String?,
        thumbnailFileName: String?,
        preserveStudyState: Bool
    ) async
    func migrateLegacyFilesIfNeeded(localItems: [String: LocalItemRecord]) async -> [String: LocalItemRecord]
    func cleanupOrphanedPublicFiles(forRemovedItems localItems: [String: LocalItemRecord]) async
    func reconcileExternalDeletions(localItems: [String: LocalItemRecord]) async -> Set<String>
    func availableDeviceBytes() async -> Int64?
}

public extension MirrorFileStoring {
    func loadStateSync() -> PersistedMobileData? { nil }
    func writeSecondaryCaptions(videoId: String, title: String, data: Data) async throws -> String {
        ""
    }
    func readSecondaryCaptions(videoId: String, fileName: String?) async -> Data? { nil }
    func removeVideoFiles(
        videoId: String,
        localFileName: String?,
        captionsFileName: String?,
        thumbnailFileName: String?,
        preserveStudyState: Bool
    ) async {
        await removeVideoFiles(
            videoId: videoId,
            localFileName: localFileName,
            captionsFileName: captionsFileName,
            secondaryCaptionsFileName: nil,
            thumbnailFileName: thumbnailFileName,
            preserveStudyState: preserveStudyState
        )
    }
}

private struct PersistedAppState: Codable {
    var settings: MirrorSettings = MirrorSettings()
    var macs: [PairedMac] = []
    var catalogs: [String: [RemoteCatalogItem]] = [:]
    var removedItems: [String: LocalItemRecord] = [:]
    var studyProgress: [String: StudyProgressSummary] = [:]

    init(
        settings: MirrorSettings = MirrorSettings(),
        macs: [PairedMac] = [],
        catalogs: [String: [RemoteCatalogItem]] = [:],
        removedItems: [String: LocalItemRecord] = [:],
        studyProgress: [String: StudyProgressSummary] = [:]
    ) {
        self.settings = settings
        self.macs = macs
        self.catalogs = catalogs
        self.removedItems = removedItems
        self.studyProgress = studyProgress
    }

    private enum CodingKeys: String, CodingKey {
        case settings
        case macs
        case catalogs
        case removedItems
        case studyProgress
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.settings = try c.decodeIfPresent(MirrorSettings.self, forKey: .settings) ?? MirrorSettings()
        self.macs = try c.decodeIfPresent([PairedMac].self, forKey: .macs) ?? []
        // Lenient: a single bad catalog item must not wipe paired Macs / settings / progress.
        self.catalogs = Self.decodeCatalogsLeniently(from: c)
        self.removedItems = try c.decodeIfPresent([String: LocalItemRecord].self, forKey: .removedItems) ?? [:]
        self.studyProgress = try c.decodeIfPresent([String: StudyProgressSummary].self, forKey: .studyProgress) ?? [:]
    }

    private struct FailableCatalogItem: Decodable {
        let value: RemoteCatalogItem?
        init(from decoder: Decoder) throws {
            let single = try decoder.singleValueContainer()
            self.value = try? single.decode(RemoteCatalogItem.self)
        }
    }

    private static func decodeCatalogsLeniently(
        from container: KeyedDecodingContainer<CodingKeys>
    ) -> [String: [RemoteCatalogItem]] {
        let raw: [String: [FailableCatalogItem]]
        do {
            raw = try container.decodeIfPresent(
                [String: [FailableCatalogItem]].self,
                forKey: .catalogs
            ) ?? [:]
        } catch {
            return [:]
        }
        var result: [String: [RemoteCatalogItem]] = [:]
        for (macId, items) in raw {
            let kept = items.compactMap(\.value)
            if !kept.isEmpty {
                result[macId] = kept
            }
        }
        return result
    }
}

// Documents migration, reconciliation, and disk stats live in MirrorFileStore+Documents.swift.

public actor DiskMirrorFileStore: MirrorFileStoring {
    public let rootURL: URL
    public nonisolated let documentsDirectoryURL: URL
    let fm = FileManager.default

    public init(rootURL: URL? = nil, documentsURL: URL? = nil) {
        let resolvedRoot: URL
        if let rootURL {
            resolvedRoot = rootURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            resolvedRoot = appSupport.appendingPathComponent("EarMirror", isDirectory: true)
        }
        self.rootURL = resolvedRoot

        if let documentsURL {
            self.documentsDirectoryURL = documentsURL
        } else if rootURL != nil {
            self.documentsDirectoryURL = resolvedRoot.appendingPathComponent("Documents", isDirectory: true)
        } else {
            self.documentsDirectoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? resolvedRoot.appendingPathComponent("Documents", isDirectory: true)
        }

        Self.ensureInternalDirectory(self.rootURL)
        try? FileManager.default.createDirectory(at: self.documentsDirectoryURL, withIntermediateDirectories: true)
    }

    private static func ensureInternalDirectory(_ url: URL) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
    }

    private var stateURL: URL { rootURL.appendingPathComponent("state.json") }
    private var libraryRootURL: URL { rootURL.appendingPathComponent("library", isDirectory: true) }
    var subtitlesRootURL: URL { documentsDirectoryURL.appendingPathComponent("subtitles", isDirectory: true) }
    var postersRootURL: URL { documentsDirectoryURL.appendingPathComponent("posters", isDirectory: true) }

    public static func sanitizedPublicStem(title: String, videoId: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|\r\n\t")
        let cleanedScalars = title.unicodeScalars.map { scalar -> Character in
            if forbidden.contains(scalar) || CharacterSet.controlCharacters.contains(scalar) {
                return " "
            }
            return Character(scalar)
        }
        let collapsed = String(cleanedScalars)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let truncated = String(collapsed.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if truncated.isEmpty {
            return videoId
        }
        return "\(truncated) [\(videoId)]"
    }

    public static func publicMediaFileName(title: String, videoId: String, ext: String) -> String {
        let cleanExt = ext.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(sanitizedPublicStem(title: title, videoId: videoId)).\(cleanExt)"
    }

    public static func publicCaptionsRelativePath(title: String, videoId: String) -> String {
        "subtitles/\(sanitizedPublicStem(title: title, videoId: videoId)).json"
    }

    public static func publicSecondaryCaptionsRelativePath(title: String, videoId: String) -> String {
        "subtitles/\(sanitizedPublicStem(title: title, videoId: videoId)).secondary.json"
    }

    public static func publicPosterRelativePath(title: String, videoId: String) -> String {
        "posters/\(sanitizedPublicStem(title: title, videoId: videoId)).jpg"
    }

    func videoDir(videoId: String) throws -> URL {
        guard MirrorValidation.isSafeVideoId(videoId) else { throw MirrorFileStoreError.unsafeIdentifier }
        return libraryRootURL.appendingPathComponent(videoId, isDirectory: true)
    }

    private func videoMetadataURL(videoId: String) throws -> URL {
        guard MirrorValidation.isSafeVideoId(videoId) else { throw MirrorFileStoreError.unsafeIdentifier }
        return libraryRootURL.appendingPathComponent("\(videoId).json")
    }

    func sanitizeExt(_ ext: String) throws -> String {
        let clean = ext.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard MirrorValidation.isSafeMediaExt(clean) else { throw MirrorFileStoreError.unsafeIdentifier }
        return clean
    }

    func isSafeSingleFileName(_ name: String) -> Bool {
        guard !name.isEmpty, !name.contains("\0") else { return false }
        if name.contains("/") || name.contains("\\") { return false }
        // Reject `.` / `..` path components only. Titles like "Hello... World" are safe.
        if name == "." || name == ".." { return false }
        return true
    }

    func publicCaptionsURL(relativePath: String) -> URL? {
        guard !relativePath.isEmpty,
              !relativePath.hasPrefix("/"),
              !relativePath.hasPrefix("\\"),
              !relativePath.contains("\\"),
              !relativePath.contains("\0") else { return nil }
        if relativePath.hasPrefix("subtitles/") {
            let leaf = String(relativePath.dropFirst("subtitles/".count))
            guard isSafeSingleFileName(leaf) else { return nil }
            return subtitlesRootURL.appendingPathComponent(leaf)
        }
        guard isSafeSingleFileName(relativePath) else { return nil }
        return documentsDirectoryURL.appendingPathComponent(relativePath)
    }

    func publicPosterURL(relativePath: String) -> URL? {
        guard !relativePath.isEmpty,
              !relativePath.hasPrefix("/"),
              !relativePath.hasPrefix("\\"),
              !relativePath.contains("\\"),
              !relativePath.contains("\0") else { return nil }
        if relativePath.hasPrefix("posters/") {
            let leaf = String(relativePath.dropFirst("posters/".count))
            guard isSafeSingleFileName(leaf) else { return nil }
            return postersRootURL.appendingPathComponent(leaf)
        }
        guard isSafeSingleFileName(relativePath) else { return nil }
        return documentsDirectoryURL.appendingPathComponent(relativePath)
    }

    public nonisolated func loadStateSync() -> PersistedMobileData? {
        let stateFileURL = rootURL.appendingPathComponent("state.json")
        let libraryDirURL = rootURL.appendingPathComponent("library", isDirectory: true)
        let appState: PersistedAppState
        if let data = try? Data(contentsOf: stateFileURL),
           let decoded = try? JSONDecoder().decode(PersistedAppState.self, from: data) {
            appState = decoded
        } else {
            appState = PersistedAppState()
        }

        var localItems = appState.removedItems
        if let entries = try? FileManager.default.contentsOfDirectory(at: libraryDirURL, includingPropertiesForKeys: nil) {
            let decoder = JSONDecoder()
            for url in entries where url.pathExtension == "json" {
                let stem = url.deletingPathExtension().lastPathComponent
                guard MirrorValidation.isSafeVideoId(stem),
                      let raw = try? Data(contentsOf: url),
                      let record = try? decoder.decode(LocalItemRecord.self, from: raw),
                      record.videoId == stem else {
                    continue
                }
                localItems[record.videoId] = record
            }
        }

        return PersistedMobileData(
            settings: appState.settings,
            macs: appState.macs,
            localItems: localItems,
            catalogs: appState.catalogs,
            studyProgress: appState.studyProgress
        )
    }

    public func loadState() async -> PersistedMobileData {
        loadStateSync() ?? PersistedMobileData()
    }

    public func saveState(_ data: PersistedMobileData) async {
        Self.ensureInternalDirectory(rootURL)
        try? fm.createDirectory(at: libraryRootURL, withIntermediateDirectories: true)

        var removedItems: [String: LocalItemRecord] = [:]
        let encoder = JSONEncoder()
        for (videoId, record) in data.localItems {
            if record.state == .removed {
                removedItems[videoId] = record
                if let metaURL = try? videoMetadataURL(videoId: videoId), fm.fileExists(atPath: metaURL.path) {
                    try? fm.removeItem(at: metaURL)
                }
            } else if let metaURL = try? videoMetadataURL(videoId: videoId),
                      let encoded = try? encoder.encode(record) {
                try? encoded.write(to: metaURL, options: .atomic)
            }
        }

        let appState = PersistedAppState(
            settings: data.settings,
            macs: data.macs,
            catalogs: data.catalogs,
            removedItems: removedItems,
            studyProgress: data.studyProgress
        )
        guard let encoded = try? encoder.encode(appState) else { return }
        try? encoded.write(to: stateURL, options: .atomic)
    }

    public func saveLocalItem(_ record: LocalItemRecord) async {
        Self.ensureInternalDirectory(rootURL)
        guard let metaURL = try? videoMetadataURL(videoId: record.videoId) else { return }
        if record.state == .removed {
            try? fm.removeItem(at: metaURL)
            return
        }
        try? fm.createDirectory(at: libraryRootURL, withIntermediateDirectories: true)
        guard let encoded = try? JSONEncoder().encode(record) else { return }
        try? encoded.write(to: metaURL, options: .atomic)
    }

    public func partialByteCount(videoId: String, ext: String) async -> Int64 {
        guard let dir = try? videoDir(videoId: videoId),
              let safeExt = try? sanitizeExt(ext) else { return 0 }
        let partURL = dir.appendingPathComponent("media.\(safeExt).part")
        guard let attrs = try? fm.attributesOfItem(atPath: partURL.path),
              let size = attrs[.size] as? NSNumber else { return 0 }
        return max(0, size.int64Value)
    }

    public func appendMediaChunk(videoId: String, ext: String, data: Data, expectedOffset: Int64) async throws -> Int64 {
        let dir = try videoDir(videoId: videoId)
        let safeExt = try sanitizeExt(ext)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let partURL = dir.appendingPathComponent("media.\(safeExt).part")
        if !fm.fileExists(atPath: partURL.path) {
            guard expectedOffset == 0 else {
                throw MirrorFileStoreError.offsetMismatch(expected: expectedOffset, actual: 0)
            }
            fm.createFile(atPath: partURL.path, contents: nil)
        }

        let handle = try FileHandle(forUpdating: partURL)
        defer { try? handle.close() }
        let currentSize = Int64(try handle.seekToEnd())
        guard currentSize == expectedOffset else {
            throw MirrorFileStoreError.offsetMismatch(expected: expectedOffset, actual: currentSize)
        }
        try handle.write(contentsOf: data)
        return currentSize + Int64(data.count)
    }

    public func finalizeMedia(videoId: String, title: String, ext: String, expectedSha256: String?) async throws -> String {
        let dir = try videoDir(videoId: videoId)
        let safeExt = try sanitizeExt(ext)
        let partURL = dir.appendingPathComponent("media.\(safeExt).part")
        let finalFileName = Self.publicMediaFileName(title: title, videoId: videoId, ext: safeExt)
        try fm.createDirectory(at: documentsDirectoryURL, withIntermediateDirectories: true)
        let finalURL = documentsDirectoryURL.appendingPathComponent(finalFileName)

        guard fm.fileExists(atPath: partURL.path) else {
            throw MirrorFileStoreError.missingPartialFile
        }

        if let expected = expectedSha256?.lowercased(), MirrorValidation.isSha256Hex(expected) {
            let actual = try Self.streamSHA256Hex(of: partURL)
            guard actual == expected else {
                try? fm.removeItem(at: partURL)
                throw MirrorFileStoreError.checksumMismatch(expected: expected, actual: actual)
            }
        }

        if fm.fileExists(atPath: finalURL.path) {
            try fm.removeItem(at: finalURL)
        }
        try fm.moveItem(at: partURL, to: finalURL)
        return finalFileName
    }

    public func writeCaptions(videoId: String, title: String, data: Data) async throws -> String {
        guard MirrorValidation.isSafeVideoId(videoId) else { throw MirrorFileStoreError.unsafeIdentifier }
        try fm.createDirectory(at: subtitlesRootURL, withIntermediateDirectories: true)
        let relativePath = Self.publicCaptionsRelativePath(title: title, videoId: videoId)
        guard let fileURL = publicCaptionsURL(relativePath: relativePath) else {
            throw MirrorFileStoreError.unsafeIdentifier
        }
        try data.write(to: fileURL, options: .atomic)
        return relativePath
    }

    public func readCaptions(videoId: String, fileName: String?) async -> Data? {
        if let fileName, let url = publicCaptionsURL(relativePath: fileName),
           let data = try? Data(contentsOf: url) {
            return data
        }
        if let dir = try? videoDir(videoId: videoId) {
            let legacyURL = dir.appendingPathComponent("captions.json")
            if let data = try? Data(contentsOf: legacyURL) {
                return data
            }
        }
        return nil
    }

    public func writeSecondaryCaptions(videoId: String, title: String, data: Data) async throws -> String {
        guard MirrorValidation.isSafeVideoId(videoId) else { throw MirrorFileStoreError.unsafeIdentifier }
        try fm.createDirectory(at: subtitlesRootURL, withIntermediateDirectories: true)
        let relativePath = Self.publicSecondaryCaptionsRelativePath(title: title, videoId: videoId)
        guard let fileURL = publicCaptionsURL(relativePath: relativePath) else {
            throw MirrorFileStoreError.unsafeIdentifier
        }
        try data.write(to: fileURL, options: .atomic)
        return relativePath
    }

    public func readSecondaryCaptions(videoId: String, fileName: String?) async -> Data? {
        if let fileName, let url = publicCaptionsURL(relativePath: fileName),
           let data = try? Data(contentsOf: url) {
            return data
        }
        if let dir = try? videoDir(videoId: videoId) {
            let legacyURL = dir.appendingPathComponent("captions.secondary.json")
            if let data = try? Data(contentsOf: legacyURL) {
                return data
            }
        }
        return nil
    }

    public func mediaURL(videoId: String, fileName: String) async -> URL? {
        guard isSafeSingleFileName(fileName) else { return nil }
        let publicURL = documentsDirectoryURL.appendingPathComponent(fileName)
        if fm.fileExists(atPath: publicURL.path) {
            return publicURL
        }
        if let dir = try? videoDir(videoId: videoId) {
            let legacyURL = dir.appendingPathComponent(fileName)
            if fm.fileExists(atPath: legacyURL.path) {
                return legacyURL
            }
        }
        return nil
    }

    public func writeThumbnail(videoId: String, title: String, data: Data) async throws -> String {
        guard MirrorValidation.isSafeVideoId(videoId) else { throw MirrorFileStoreError.unsafeIdentifier }
        try fm.createDirectory(at: postersRootURL, withIntermediateDirectories: true)
        let relativePath = Self.publicPosterRelativePath(title: title, videoId: videoId)
        guard let fileURL = publicPosterURL(relativePath: relativePath) else {
            throw MirrorFileStoreError.unsafeIdentifier
        }
        try data.write(to: fileURL, options: .atomic)
        return relativePath
    }

    public func thumbnailURL(videoId: String, fileName: String) async -> URL? {
        if let publicURL = publicPosterURL(relativePath: fileName),
           fm.fileExists(atPath: publicURL.path) {
            return publicURL
        }
        if let dir = try? videoDir(videoId: videoId), isSafeSingleFileName(fileName) {
            let legacyURL = dir.appendingPathComponent(fileName)
            if fm.fileExists(atPath: legacyURL.path) {
                return legacyURL
            }
        }
        return nil
    }

    public func loadStudyState(videoId: String) async -> VideoStudyState {
        guard let dir = try? videoDir(videoId: videoId),
              let data = try? Data(contentsOf: dir.appendingPathComponent("study.json")),
              let decoded = try? JSONDecoder().decode(VideoStudyState.self, from: data) else {
            return VideoStudyState()
        }
        return decoded
    }

    public func saveStudyState(videoId: String, state: VideoStudyState) async {
        guard let dir = try? videoDir(videoId: videoId) else { return }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let encoded = try? JSONEncoder().encode(state) else { return }
        try? encoded.write(to: dir.appendingPathComponent("study.json"), options: .atomic)
    }

    public func removeVideoFiles(
        videoId: String,
        localFileName: String?,
        captionsFileName: String?,
        secondaryCaptionsFileName: String? = nil,
        thumbnailFileName: String? = nil,
        preserveStudyState: Bool
    ) async {
        if let localFileName, isSafeSingleFileName(localFileName) {
            let publicMedia = documentsDirectoryURL.appendingPathComponent(localFileName)
            try? fm.removeItem(at: publicMedia)
        }
        if let captionsFileName, let publicCaps = publicCaptionsURL(relativePath: captionsFileName) {
            try? fm.removeItem(at: publicCaps)
        }
        if let secondaryCaptionsFileName,
           let publicSecCaps = publicCaptionsURL(relativePath: secondaryCaptionsFileName) {
            try? fm.removeItem(at: publicSecCaps)
        }
        if let thumbnailFileName, let publicPoster = publicPosterURL(relativePath: thumbnailFileName) {
            try? fm.removeItem(at: publicPoster)
        }
        if let metaURL = try? videoMetadataURL(videoId: videoId) {
            try? fm.removeItem(at: metaURL)
        }
        guard let dir = try? videoDir(videoId: videoId) else { return }
        if !preserveStudyState {
            try? fm.removeItem(at: dir)
            return
        }
        if let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for entry in entries where entry.lastPathComponent != "study.json" {
                try? fm.removeItem(at: entry)
            }
            let remaining = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            if remaining.isEmpty {
                try? fm.removeItem(at: dir)
            }
        }
    }

    private static func streamSHA256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 256 * 1024), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
