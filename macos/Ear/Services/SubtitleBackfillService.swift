import Foundation
import Observation

public struct StagedCaptionMeta: Codable, Equatable, Sendable {
    public let videoId: String
    public let subtitleLabel: String?
    public let subtitleIsAuto: Bool?
    public let secondarySubtitleLabel: String?
    public let secondarySubtitleIsAuto: Bool?
    public let hasCaptions: Bool
    public let hasSecondaryCaptions: Bool
    public let updatedAt: Int64
}

public enum DeviceSubtitleStatus: String, Equatable, Sendable {
    case none
    case single
    case bilingual
    case pendingSync
}

public struct BackfillVideoTarget: Hashable, Sendable {
    public let videoId: String
    public let url: String?
    public let title: String?

    public init(videoId: String, url: String? = nil, title: String? = nil) {
        self.videoId = videoId
        self.url = url
        self.title = title
    }
}

/// Manages single & batch subtitle refetching for local Library entries and paired iOS device videos.
/// Mirrors `desktop/appBackfill.ts` and `desktop/library/backfillSubtitles.ts`.
@MainActor
@Observable
public final class SubtitleBackfillService {
    private let paths: DataPaths
    private let runner: EarCLIRunner
    private let libraryStore: LibraryStore
    private let settings: AppSettings

    public private(set) var busyVideoIds: Set<String> = []
    public private(set) var errorByVideoId: [String: String] = [:]
    public private(set) var stagedMap: [String: StagedCaptionMeta] = [:]

    public init(
        paths: DataPaths = .current(),
        runner: EarCLIRunner = EarCLIRunner(),
        libraryStore: LibraryStore,
        settings: AppSettings
    ) {
        self.paths = paths
        self.runner = runner
        self.libraryStore = libraryStore
        self.settings = settings
    }

    public var isBusy: Bool { !busyVideoIds.isEmpty }

    public static func resolveStatus(
        for item: MirrorDeviceVideo,
        stagedMeta: StagedCaptionMeta?
    ) -> DeviceSubtitleStatus {
        if let stagedMeta, stagedMeta.updatedAt > item.updatedAt {
            return .pendingSync
        }
        if item.hasCaptions && item.hasSecondaryCaptions { return .bilingual }
        if item.hasCaptions { return .single }
        return .none
    }

    public static func needsSubtitles(
        for item: MirrorDeviceVideo,
        stagedMeta: StagedCaptionMeta?,
        wantBilingual: Bool
    ) -> Bool {
        let status = resolveStatus(for: item, stagedMeta: stagedMeta)
        if status == .pendingSync { return false }
        if !item.hasCaptions { return true }
        if wantBilingual && !item.hasSecondaryCaptions { return true }
        return false
    }

    public func refreshStaged() {
        let root = paths.dataDir.appendingPathComponent("mirror-captions", isDirectory: true)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else {
            stagedMap = [:]
            return
        }
        let decoder = JSONDecoder()
        var next: [String: StagedCaptionMeta] = [:]
        for name in names where !name.hasPrefix(".") {
            let metaURL = root.appendingPathComponent(name, isDirectory: true)
                .appendingPathComponent("meta.json", isDirectory: false)
            guard let data = try? Data(contentsOf: metaURL),
                  let meta = try? decoder.decode(StagedCaptionMeta.self, from: data) else {
                continue
            }
            next[name] = meta
        }
        stagedMap = next
    }

    public func refetchMany(_ targets: [BackfillVideoTarget]) async {
        var seen = Set<String>()
        let unique = targets.filter { target in
            let id = target.videoId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !seen.contains(id), !busyVideoIds.contains(id) else { return false }
            seen.insert(id)
            return true
        }
        guard !unique.isEmpty else { return }

        var okCount = 0
        var failCount = 0

        for item in unique {
            busyVideoIds.insert(item.videoId)
            errorByVideoId.removeValue(forKey: item.videoId)
            do {
                try await refetchOne(item)
                okCount += 1
            } catch {
                failCount += 1
                errorByVideoId[item.videoId] = error.localizedDescription
            }
            busyVideoIds.remove(item.videoId)
        }

        libraryStore.reload()
        refreshStaged()

        if failCount == 0 {
            ToastCenter.shared.show(L("backfill.done_toast", okCount))
        } else {
            ToastCenter.shared.show(L("backfill.partial_toast", okCount, failCount), kind: .error)
        }
    }

    private func refetchOne(_ item: BackfillVideoTarget) async throws {
        var args = [
            "download",
            item.videoId,
            "--json",
            "--captions-only",
            "--library-dir", paths.libraryRoot.path,
            "--source", "desktop",
        ]
        let secondary = settings.defaultSecondarySubtitleLang
        if !secondary.isEmpty && secondary != "off" {
            args.append(contentsOf: ["--secondary-caption-track", secondary])
        }
        for try await event in runner.streamLines(arguments: args) {
            if case .stdout(let line) = event,
               let parsed = DownloadCLIEvent.parse(line: line),
               case .error(_, let message) = parsed {
                throw EarCLIError.nonZeroExit(code: 1, stderr: message)
            }
        }
    }
}
