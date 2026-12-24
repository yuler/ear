import Foundation
import Observation

/// Manages reading, resolving assets, and deleting entries in `<dataDir>/library/`.
@MainActor
@Observable
public final class LibraryStore {
    public let paths: DataPaths
    private let fileManager: FileManager

    public private(set) var entries: [LibraryEntry] = []
    public private(set) var isLoading = false
    public private(set) var lastError: String?

    @ObservationIgnored private var watchDescriptor: Int32 = -1
    @ObservationIgnored private var watchSource: DispatchSourceFileSystemObject?
    @ObservationIgnored private var debounceWorkItem: DispatchWorkItem?

    public init(paths: DataPaths = .current(), fileManager: FileManager = .default) {
        self.paths = paths
        self.fileManager = fileManager
    }

    deinit {
        debounceWorkItem?.cancel()
        watchSource?.cancel()
    }

    /// Watches `<dataDir>/library/` for external CLI writes and reloads with a 250ms debounce.
    public func startWatching() {
        guard watchSource == nil else { return }
        let root = paths.libraryRoot
        try? fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        let fd = open(root.path, O_EVTONLY)
        guard fd >= 0 else { return }
        watchDescriptor = fd

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .extend],
            queue: DispatchQueue.global(qos: .utility)
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleDebouncedReload()
            }
        }
        source.setCancelHandler { [fd] in
            close(fd)
        }
        watchSource = source
        source.resume()
    }

    public func stopWatching() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        watchSource?.cancel()
        watchSource = nil
        watchDescriptor = -1
    }

    private func scheduleDebouncedReload() {
        debounceWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.reload()
            }
        }
        debounceWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: item)
    }

    public func reload() {
        isLoading = true
        lastError = nil
        defer { isLoading = false }

        let root = paths.libraryRoot
        guard fileManager.fileExists(atPath: root.path) else {
            entries = []
            return
        }

        do {
            let names = try fileManager.contentsOfDirectory(atPath: root.path)
            let decoder = JSONDecoder()
            var loaded: [LibraryEntry] = []

            for name in names {
                guard name.hasSuffix(".json"), name != "index.json" else { continue }
                let fileURL = root.appendingPathComponent(name, isDirectory: false)
                guard let data = try? Data(contentsOf: fileURL),
                      var entry = try? decoder.decode(LibraryEntry.self, from: data) else {
                    continue
                }
                entry = resolveEntryPaths(entry)
                loaded.append(entry)
            }

            entries = loaded.sorted {
                if $0.updatedAt != $1.updatedAt {
                    return $0.updatedAt > $1.updatedAt
                }
                return $0.createdAt > $1.createdAt
            }
        } catch {
            lastError = error.localizedDescription
            entries = []
        }
    }

    public func entry(for videoId: String) -> LibraryEntry? {
        entries.first { $0.videoId == videoId }
    }

    public func containsReady(videoId: String) -> Bool {
        entries.contains { $0.videoId == videoId && $0.state == .ready }
    }

    /// Resolves the best poster URL: local `posterPath` -> local `library/<videoId>/poster.jpg` -> remote `thumbnailUrl` -> YouTube default.
    public func resolvedPosterURL(for entry: LibraryEntry) -> URL? {
        if let posterPath = entry.posterPath,
           !posterPath.isEmpty,
           fileManager.fileExists(atPath: posterPath) {
            return URL(fileURLWithPath: posterPath)
        }
        let localPoster = paths.posterFile(videoId: entry.videoId)
        if fileManager.fileExists(atPath: localPoster.path) {
            return localPoster
        }
        if let thumb = entry.thumbnailUrl, !thumb.isEmpty, let url = URL(string: thumb) {
            return url
        }
        return URL(string: YouTubeURLParser.defaultThumbnailURL(videoId: entry.videoId))
    }

    /// Resolves the local media file URL if it exists on disk.
    public func resolvedMediaURL(for entry: LibraryEntry, downloadFolder: String? = nil) -> URL? {
        if let videoPath = entry.videoPath, !videoPath.isEmpty, fileManager.fileExists(atPath: videoPath) {
            return URL(fileURLWithPath: videoPath)
        }
        if let audioPath = entry.audioPath, !audioPath.isEmpty, fileManager.fileExists(atPath: audioPath) {
            return URL(fileURLWithPath: audioPath)
        }
        let defaultVideo = paths.videoFile(videoId: entry.videoId, downloadFolder: downloadFolder)
        if fileManager.fileExists(atPath: defaultVideo.path) {
            return defaultVideo
        }
        let defaultAudio = paths.audioFile(videoId: entry.videoId, downloadFolder: downloadFolder)
        if fileManager.fileExists(atPath: defaultAudio.path) {
            return defaultAudio
        }
        return nil
    }

    public func delete(videoId: String, deleteMediaFile: Bool = false, downloadFolder: String? = nil) {
        delete(videoIds: [videoId], deleteMediaFile: deleteMediaFile, downloadFolder: downloadFolder)
    }

    public func delete(videoIds: Set<String>, deleteMediaFile: Bool = false, downloadFolder: String? = nil) {
        let validIds = videoIds.filter { !$0.isEmpty && $0 != "index" }
        guard !validIds.isEmpty else { return }

        for videoId in validIds {
            if deleteMediaFile {
                removeMediaFiles(for: videoId, downloadFolder: downloadFolder)
            }
            let metaFile = paths.entryMetaFile(videoId: videoId)
            if fileManager.fileExists(atPath: metaFile.path) {
                try? fileManager.removeItem(at: metaFile)
            }
            let dir = paths.entryDir(videoId: videoId)
            if fileManager.fileExists(atPath: dir.path) {
                try? fileManager.removeItem(at: dir)
            }
        }

        let remaining = entries.filter { !validIds.contains($0.videoId) }
        entries = remaining
        rewriteArchive(entries: remaining)
    }

    private func resolveEntryPaths(_ entry: LibraryEntry) -> LibraryEntry {
        var copy = entry
        if let path = copy.captionsPath, !fileManager.fileExists(atPath: path) {
            copy.captionsPath = nil
        }
        if let path = copy.secondaryCaptionsPath, !fileManager.fileExists(atPath: path) {
            copy.secondaryCaptionsPath = nil
        }
        if let path = copy.videoPath, !fileManager.fileExists(atPath: path) {
            copy.videoPath = nil
        }
        if let path = copy.audioPath, !fileManager.fileExists(atPath: path) {
            copy.audioPath = nil
        }
        if let path = copy.posterPath, !fileManager.fileExists(atPath: path) {
            copy.posterPath = nil
        }
        if copy.posterPath == nil {
            let localPoster = paths.posterFile(videoId: copy.videoId)
            if fileManager.fileExists(atPath: localPoster.path) {
                copy.posterPath = localPoster.path
            }
        }
        return copy
    }

    private func removeMediaFiles(for videoId: String, downloadFolder: String?) {
        let existing = entry(for: videoId)
        var targets: [String] = []
        if let v = existing?.videoPath, !v.isEmpty { targets.append(v) }
        if let a = existing?.audioPath, !a.isEmpty { targets.append(a) }
        targets.append(paths.videoFile(videoId: videoId, downloadFolder: downloadFolder).path)
        targets.append(paths.audioFile(videoId: videoId, downloadFolder: downloadFolder).path)

        let uniqueTargets = Set(targets)
        for target in uniqueTargets {
            if fileManager.fileExists(atPath: target) {
                try? fileManager.removeItem(atPath: target)
            }
            let base = (target as NSString).deletingPathExtension
            let sidecars = [
                "\(base).video.part",
                "\(base).audio.part",
                "\(base).video.part.meta",
                "\(base).audio.part.meta",
            ]
            for sidecar in sidecars where fileManager.fileExists(atPath: sidecar) {
                try? fileManager.removeItem(atPath: sidecar)
            }
        }
    }

    private func rewriteArchive(entries: [LibraryEntry]) {
        do {
            try fileManager.createDirectory(at: paths.libraryRoot, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            var lines: [String] = []
            lines.reserveCapacity(entries.count)
            for entry in entries {
                let record = ArchiveRecord(
                    videoId: entry.videoId,
                    mediaPath: entry.primaryMediaPath,
                    captionsPath: entry.captionsPath
                )
                if let data = try? encoder.encode(record),
                   let line = String(data: data, encoding: .utf8) {
                    lines.append(line)
                }
            }
            let body = lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
            try body.write(to: paths.archiveFile, atomically: true, encoding: .utf8)
        } catch {
            // Non-fatal: archive.jsonl is a dedup index rebuilt on next sync.
        }
    }
}
