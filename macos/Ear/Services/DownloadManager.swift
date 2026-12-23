import Foundation
import Observation

/// Coordinates `ear parse` and `ear download` via `EarCLIRunner`, streaming live
/// progress/speed/ETA updates and refreshing `LibraryStore` upon completion.
@MainActor
@Observable
public final class DownloadManager {
    private let runner: EarCLIRunner
    private let paths: DataPaths
    private let libraryStore: LibraryStore
    private let settings: AppSettings

    public private(set) var tasks: [String: DownloadTaskItem] = [:]
    public private(set) var lastError: String?
    /// Invoked right before a completed download is removed from `tasks` (used by `DownloadMergeCoordinator`).
    public var onBeforeMergeCompletion: ((DownloadTaskItem) -> Void)?

    private var activeHandles: [String: Task<Void, Never>] = [:]
    private var cancelledIds: Set<String> = []
    private var pausedIds: Set<String> = []

    public init(
        runner: EarCLIRunner = EarCLIRunner(),
        paths: DataPaths = .current(),
        libraryStore: LibraryStore,
        settings: AppSettings
    ) {
        self.runner = runner
        self.paths = paths
        self.libraryStore = libraryStore
        self.settings = settings
    }

    public var sortedTasks: [DownloadTaskItem] {
        tasks.values.sorted { $0.createdAt > $1.createdAt }
    }

    public var activeCount: Int {
        tasks.values.filter { $0.stage == .starting || $0.stage == .downloading || $0.stage == .merging }.count
    }

    /// Runs `ear parse <target> --json` and returns the parsed video metadata.
    public func parse(
        urlOrId: String,
        onProgress: ((String, Int) -> Void)? = nil
    ) async throws -> ParsedVideoPayload {
        var result: ParsedVideoPayload?
        for try await event in runner.streamLines(arguments: ["parse", urlOrId, "--json"]) {
            guard case .stdout(let line) = event,
                  let parsed = ParseCLIEvent.parse(line: line) else { continue }
            switch parsed {
            case .progress(_, let progress, let message):
                onProgress?(message, progress)
            case .result(let payload):
                result = payload
            }
        }
        guard let result else {
            throw EarCLIError.invalidJSON("`ear parse` finished without returning a result payload.")
        }
        return result
    }

    /// Starts downloading a YouTube URL or video ID.
    public func startDownload(
        urlOrId: String,
        title: String? = nil,
        thumbnailUrl: String? = nil,
        qualityId: String? = nil,
        captionTrack: String? = nil,
        secondaryCaptionTrack: String? = nil,
        force: Bool = false
    ) {
        guard let videoId = YouTubeURLParser.extractVideoId(from: urlOrId) else {
            lastError = String(localized: "download.error.invalid_url")
            return
        }

        if activeHandles[videoId] != nil {
            return
        }

        lastError = nil
        cancelledIds.remove(videoId)
        pausedIds.remove(videoId)

        let chosenQuality = qualityId ?? settings.defaultQuality.rawValue
        let chosenSecondary = secondaryCaptionTrack ?? {
            let preferred = settings.defaultSecondarySubtitleLang
            return preferred.isEmpty ? nil : preferred
        }()
        let ext = chosenQuality == "audio" ? "m4a" : "mp4"
        let folder = settings.downloadFolder.isEmpty ? nil : settings.downloadFolder
        let outputURL = chosenQuality == "audio"
            ? paths.audioFile(videoId: videoId, ext: ext, downloadFolder: folder)
            : paths.videoFile(videoId: videoId, ext: ext, downloadFolder: folder)

        let canonicalURL = YouTubeURLParser.canonicalWatchURL(videoId: videoId)
        let initialTask = DownloadTaskItem(
            videoId: videoId,
            url: canonicalURL,
            title: title?.isEmpty == false ? title! : "YouTube (\(videoId))",
            thumbnailUrl: thumbnailUrl,
            qualityId: chosenQuality,
            captionTrack: captionTrack,
            secondaryCaptionTrack: chosenSecondary,
            targetPath: outputURL.path,
            stage: .starting,
            percent: 0
        )
        tasks[videoId] = initialTask

        var args = [
            "download",
            videoId,
            "--json",
            "--quality", chosenQuality,
            "--output", outputURL.path,
            "--library-dir", paths.libraryRoot.path,
            "--source", "desktop",
        ]
        if let captionTrack, !captionTrack.isEmpty {
            args.append(contentsOf: ["--caption-track", captionTrack])
        }
        if let chosenSecondary, !chosenSecondary.isEmpty {
            args.append(contentsOf: ["--secondary-caption-track", chosenSecondary])
        }
        if force {
            args.append("--force")
        }

        let handle = Task { [weak self] in
            guard let self else { return }
            await self.runDownloadStream(videoId: videoId, arguments: args)
        }
        activeHandles[videoId] = handle
    }

    public func pause(videoId: String) {
        guard var current = tasks[videoId],
              current.stage == .starting || current.stage == .downloading || current.stage == .merging else {
            return
        }
        pausedIds.insert(videoId)
        activeHandles[videoId]?.cancel()
        activeHandles.removeValue(forKey: videoId)
        current.stage = .paused
        current.speedBps = 0
        current.etaSeconds = nil
        tasks[videoId] = current
    }

    public func resume(videoId: String) {
        guard let existing = tasks[videoId], existing.stage == .paused else { return }
        pausedIds.remove(videoId)
        startDownload(
            urlOrId: existing.url,
            title: existing.title,
            thumbnailUrl: existing.thumbnailUrl,
            qualityId: existing.qualityId,
            captionTrack: existing.captionTrack,
            secondaryCaptionTrack: existing.secondaryCaptionTrack,
            force: false
        )
    }

    public func cancel(videoId: String) {
        cancelledIds.insert(videoId)
        pausedIds.remove(videoId)
        activeHandles[videoId]?.cancel()
        activeHandles.removeValue(forKey: videoId)
        tasks.removeValue(forKey: videoId)
        libraryStore.reload()
    }

    public func retry(videoId: String) {
        guard let existing = tasks[videoId] else { return }
        tasks.removeValue(forKey: videoId)
        startDownload(
            urlOrId: existing.url,
            title: existing.title,
            thumbnailUrl: existing.thumbnailUrl,
            qualityId: existing.qualityId,
            captionTrack: existing.captionTrack,
            secondaryCaptionTrack: existing.secondaryCaptionTrack,
            force: false
        )
    }

    public func dismiss(videoId: String) {
        if activeHandles[videoId] != nil {
            cancel(videoId: videoId)
        } else {
            tasks.removeValue(forKey: videoId)
        }
    }

    private func runDownloadStream(videoId: String, arguments: [String]) async {
        defer {
            activeHandles.removeValue(forKey: videoId)
        }

        var completed = false

        do {
            for try await event in runner.streamLines(arguments: arguments) {
                if cancelledIds.contains(videoId) || pausedIds.contains(videoId) { return }
                guard case .stdout(let line) = event,
                      let parsed = DownloadCLIEvent.parse(line: line) else { continue }

                switch parsed {
                case .progress(let stage, let percent, let downloadedBytes, let totalBytes, let speedBps, let etaSeconds):
                    guard var current = tasks[videoId] else { continue }
                    current.stage = stage
                    current.percent = percent
                    current.downloadedBytes = downloadedBytes
                    current.totalBytes = totalBytes
                    current.speedBps = speedBps
                    current.etaSeconds = etaSeconds
                    tasks[videoId] = current

                case .done(let path, let sizeBytes, _):
                    completed = true
                    if var current = tasks[videoId] {
                        current.stage = .done
                        current.percent = 100
                        if !path.isEmpty { current.targetPath = path }
                        if let sizeBytes { current.totalBytes = sizeBytes }
                        current.speedBps = 0
                        current.etaSeconds = 0
                        tasks[videoId] = current
                    }

                case .error(_, let message):
                    if var current = tasks[videoId] {
                        current.stage = .error
                        current.errorMessage = message
                        current.speedBps = 0
                        current.etaSeconds = nil
                        tasks[videoId] = current
                    }
                    lastError = message
                }
            }

            if cancelledIds.contains(videoId) || pausedIds.contains(videoId) { return }

            if completed {
                SoundEffectPlayer.shared.playDing()
                if let doneTask = tasks[videoId] {
                    ToastCenter.shared.show(L("download.done_toast", doneTask.title))
                    // Brief 260ms confirmation hold at 100% before triggering merge flight (`MERGE_DONE_HOLD_MS`).
                    try? await Task.sleep(nanoseconds: 260_000_000)
                    onBeforeMergeCompletion?(doneTask)
                }
                libraryStore.reload()
                tasks.removeValue(forKey: videoId)
            } else if var current = tasks[videoId], current.stage != .error {
                let message = "Download finished without a completion event."
                current.stage = .error
                current.errorMessage = message
                current.speedBps = 0
                current.etaSeconds = nil
                tasks[videoId] = current
                lastError = message
            }
        } catch {
            if cancelledIds.contains(videoId) || pausedIds.contains(videoId) || error is CancellationError {
                return
            }
            if let cliErr = error as? EarCLIError, cliErr == .cancelled {
                return
            }
            let message = error.localizedDescription
            lastError = message
            if var current = tasks[videoId] {
                current.stage = .error
                current.errorMessage = message
                current.speedBps = 0
                current.etaSeconds = nil
                tasks[videoId] = current
            }
            libraryStore.reload()
        }
    }
}
