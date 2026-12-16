import Foundation

// MARK: - CLI Parse & Download Payloads

public struct VideoQualityOption: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let label: String
    public let mode: String
    public let height: Int?
    public let videoWidth: Int?
    public let videoHeight: Int?
    public let fps: Int?
    public let videoUrl: String?
    public let audioUrl: String?
    public let mimeType: String
    public let ext: String
    public let sizeBytes: Int64?
}

public struct CaptionTrackInfo: Identifiable, Codable, Sendable, Equatable {
    public var id: String { trackId }
    public let trackId: String
    public let languageCode: String
    public let name: String
    public let baseUrl: String
    public let kind: String?
    public let vssId: String?
    public let isAuto: Bool
    public let isTranslatable: Bool?

    public var displayLabel: String {
        let cleaned = name.replacingOccurrences(of: "(auto-generated)", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base = cleaned.isEmpty ? languageCode : cleaned
        return isAuto ? "\(base) · CC" : base
    }
}

public struct ParsedVideoPayload: Codable, Sendable, Equatable {
    public let videoId: String
    public let title: String
    public let author: String?
    public let durationMs: Int64?
    public let thumbnailUrl: String
    public let audioUrl: String?
    public let audioMimeType: String?
    public let videoUrl: String?
    public let videoMimeType: String?
    public let videoWidth: Int?
    public let videoHeight: Int?
    public let qualities: [VideoQualityOption]
    public let captionTracks: [CaptionTrackInfo]
}

public enum DownloadStage: String, Codable, Sendable, Equatable {
    case starting
    case downloading
    case paused
    case merging
    case done
    case error
}

public struct DownloadTaskItem: Identifiable, Sendable, Equatable {
    public var id: String { videoId }
    public let videoId: String
    public let url: String
    public var title: String
    public var thumbnailUrl: String
    public var qualityId: String
    public var captionTrack: String?
    public var secondaryCaptionTrack: String?
    public var targetPath: String?
    public var stage: DownloadStage
    public var percent: Double
    public var downloadedBytes: Int64
    public var totalBytes: Int64
    public var speedBps: Int64
    public var etaSeconds: Int64?
    public var errorMessage: String?
    public var createdAt: Date

    public init(
        videoId: String,
        url: String,
        title: String,
        thumbnailUrl: String? = nil,
        qualityId: String = "720p",
        captionTrack: String? = nil,
        secondaryCaptionTrack: String? = nil,
        targetPath: String? = nil,
        stage: DownloadStage = .starting,
        percent: Double = 0,
        downloadedBytes: Int64 = 0,
        totalBytes: Int64 = 0,
        speedBps: Int64 = 0,
        etaSeconds: Int64? = nil,
        errorMessage: String? = nil,
        createdAt: Date = Date()
    ) {
        self.videoId = videoId
        self.url = url
        self.title = title
        self.thumbnailUrl = thumbnailUrl ?? YouTubeURLParser.defaultThumbnailURL(videoId: videoId)
        self.qualityId = qualityId
        self.captionTrack = captionTrack
        self.secondaryCaptionTrack = secondaryCaptionTrack
        self.targetPath = targetPath
        self.stage = stage
        self.percent = percent
        self.downloadedBytes = downloadedBytes
        self.totalBytes = totalBytes
        self.speedBps = speedBps
        self.etaSeconds = etaSeconds
        self.errorMessage = errorMessage
        self.createdAt = createdAt
    }

    public var qualityLabel: String {
        qualityId == "audio" ? "Audio (M4A)" : qualityId
    }
}

// MARK: - Streaming NDJSON Event Parsers

public enum ParseCLIEvent: Sendable, Equatable {
    case progress(stage: String, progress: Int, message: String)
    case result(ParsedVideoPayload)

    public static func parse(line: String) -> ParseCLIEvent? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8) else { return nil }

        struct Envelope: Decodable {
            let type: String?
            let stage: String?
            let progress: Int?
            let message: String?
            let video: ParsedVideoPayload?
        }

        guard let env = try? JSONDecoder().decode(Envelope.self, from: data) else { return nil }
        switch env.type {
        case "progress":
            return .progress(
                stage: env.stage ?? "",
                progress: env.progress ?? 0,
                message: env.message ?? ""
            )
        case "result":
            guard let video = env.video else { return nil }
            return .result(video)
        default:
            return nil
        }
    }
}

public enum DownloadCLIEvent: Sendable, Equatable {
    case progress(
        stage: DownloadStage,
        percent: Double,
        downloadedBytes: Int64,
        totalBytes: Int64,
        speedBps: Int64,
        etaSeconds: Int64?
    )
    case done(path: String, sizeBytes: Int64?, alreadyExists: Bool)
    case error(code: String?, message: String)

    public static func parse(line: String) -> DownloadCLIEvent? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8) else { return nil }

        struct Envelope: Decodable {
            let type: String?
            let stage: String?
            let percent: Double?
            let downloadedBytes: Int64?
            let totalBytes: Int64?
            let speedBps: Int64?
            let etaSeconds: Int64?
            let path: String?
            let sizeBytes: Int64?
            let alreadyExists: Bool?
            let code: String?
            let message: String?
        }

        guard let env = try? JSONDecoder().decode(Envelope.self, from: data) else { return nil }
        switch env.type {
        case "progress":
            let stage = DownloadStage(rawValue: env.stage ?? "") ?? .downloading
            return .progress(
                stage: stage,
                percent: env.percent ?? 0,
                downloadedBytes: env.downloadedBytes ?? 0,
                totalBytes: env.totalBytes ?? 0,
                speedBps: env.speedBps ?? 0,
                etaSeconds: env.etaSeconds
            )
        case "done":
            return .done(
                path: env.path ?? "",
                sizeBytes: env.sizeBytes,
                alreadyExists: env.alreadyExists ?? false
            )
        case "error":
            return .error(code: env.code, message: env.message ?? "Download error")
        default:
            return nil
        }
    }
}

// MARK: - YouTube URL & Formatting Helpers

public enum YouTubeURLParser {
    private static let idCharset = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")

    public static func isValidVideoId(_ candidate: String) -> Bool {
        candidate.count == 11 && candidate.unicodeScalars.allSatisfy { idCharset.contains($0) }
    }

    /// True when text looks like a URL (prevents plain 11-letter words from triggering link mode).
    public static func isLinkText(_ rawText: String) -> Bool {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.contains("youtube.com/")
            || trimmed.contains("youtu.be/")
            || trimmed.hasPrefix("http://")
            || trimmed.hasPrefix("https://")
    }

    /// Extracts an 11-character YouTube video ID from a URL or bare ID.
    public static func extractVideoId(from rawText: String, requireURL: Bool = false) -> String? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if !requireURL && isValidVideoId(trimmed) {
            return trimmed
        }

        if requireURL && !isLinkText(trimmed) {
            return nil
        }

        let normalized = trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://")
            ? trimmed
            : "https://\(trimmed)"

        guard let components = URLComponents(string: normalized),
              let host = components.host?.lowercased() else {
            return nil
        }

        if host == "youtu.be" || host.hasSuffix(".youtu.be") {
            let candidate = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                .split(separator: "/").first.map(String.init) ?? ""
            return isValidVideoId(candidate) ? candidate : nil
        }

        let isYouTubeHost = host == "youtube.com"
            || host.hasSuffix(".youtube.com")
            || host == "youtube-nocookie.com"
            || host.hasSuffix(".youtube-nocookie.com")
        guard isYouTubeHost else { return nil }

        if let vParam = components.queryItems?.first(where: { $0.name == "v" })?.value,
           isValidVideoId(vParam) {
            return vParam
        }

        let segments = components.path.split(separator: "/").map(String.init)
        if segments.count >= 2, ["shorts", "embed", "live", "v"].contains(segments[0]) {
            let candidate = segments[1]
            return isValidVideoId(candidate) ? candidate : nil
        }

        return nil
    }

    public static func canonicalWatchURL(videoId: String) -> String {
        "https://www.youtube.com/watch?v=\(videoId)"
    }

    public static func defaultThumbnailURL(videoId: String) -> String {
        "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"
    }
}

public enum MediaFormatters {
    public static func formatDuration(ms: Int64) -> String {
        guard ms > 0 else { return "0:00" }
        let totalSec = Int(ms / 1000)
        let hrs = totalSec / 3600
        let mins = (totalSec % 3600) / 60
        let secs = totalSec % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%d:%02d", mins, secs)
    }

    public static func formatBytes(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "0 B" }
        let gb = Double(1024 * 1024 * 1024)
        let mb = Double(1024 * 1024)
        let kb = Double(1024)
        let value = Double(bytes)
        if value >= gb {
            return String(format: "%.2f GB", value / gb)
        }
        if value >= mb {
            let m = value / mb
            return m >= 100 ? String(format: "%.0f MB", m) : String(format: "%.1f MB", m)
        }
        return String(format: "%.0f KB", max(1, value / kb))
    }

    public static func formatSpeed(bps: Int64) -> String {
        guard bps > 0 else { return "" }
        return "\(formatBytes(bps))/s"
    }

    public static func formatETA(seconds: Int64?) -> String {
        guard let seconds, seconds > 0 else { return "" }
        if seconds >= 3600 {
            return String(format: "%dh %dm", seconds / 3600, (seconds % 3600) / 60)
        }
        if seconds >= 60 {
            return String(format: "%dm %ds", seconds / 60, seconds % 60)
        }
        return "\(seconds)s"
    }
}
