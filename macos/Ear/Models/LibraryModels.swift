import Foundation

// CLI parse/download payloads, NDJSON event parsers, YouTubeURLParser, and MediaFormatters
// live in the sibling file `macos/Ear/Models/DownloadModels.swift`.

public enum LibraryEntryState: String, Codable, Sendable, Equatable {
    case pending
    case downloading
    case paused
    case ready
    case error

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self))?.lowercased() ?? ""
        self = LibraryEntryState(rawValue: raw) ?? .pending
    }
}

/// One library record stored at `<dataDir>/library/<videoId>.json`.
/// Tolerantly decodes existing Desktop / CLI JSON files so user libraries load seamlessly.
public struct LibraryEntry: Identifiable, Codable, Sendable, Equatable {
    public var id: String { videoId }

    public let videoId: String
    public var url: String
    public var title: String
    public var thumbnailUrl: String?
    public var posterPath: String?
    public var site: String
    public var state: LibraryEntryState
    public var captionsPath: String?
    public var secondaryCaptionsPath: String?
    public var videoPath: String?
    public var audioPath: String?
    public var videoUrl: String?
    public var audioUrl: String?
    public var audioMimeType: String?
    public var durationMs: Int64?
    public var videoWidth: Int?
    public var videoHeight: Int?
    public var quality: String?
    public var subtitleLabel: String?
    public var subtitleIsAuto: Bool?
    public var secondarySubtitleLabel: String?
    public var secondarySubtitleIsAuto: Bool?
    public var sizeBytes: Int64?
    public var downloadedBytes: Int64?
    public var percent: Double?
    public var speedBps: Int64?
    public var etaSeconds: Int64?
    public var note: String?
    public var source: String?
    public var createdAt: Int64
    public var updatedAt: Int64

    public init(
        videoId: String,
        url: String? = nil,
        title: String? = nil,
        thumbnailUrl: String? = nil,
        posterPath: String? = nil,
        site: String = "YouTube",
        state: LibraryEntryState = .ready,
        captionsPath: String? = nil,
        secondaryCaptionsPath: String? = nil,
        videoPath: String? = nil,
        audioPath: String? = nil,
        videoUrl: String? = nil,
        audioUrl: String? = nil,
        audioMimeType: String? = nil,
        durationMs: Int64? = nil,
        videoWidth: Int? = nil,
        videoHeight: Int? = nil,
        quality: String? = nil,
        subtitleLabel: String? = nil,
        subtitleIsAuto: Bool? = nil,
        secondarySubtitleLabel: String? = nil,
        secondarySubtitleIsAuto: Bool? = nil,
        sizeBytes: Int64? = nil,
        downloadedBytes: Int64? = nil,
        percent: Double? = nil,
        speedBps: Int64? = nil,
        etaSeconds: Int64? = nil,
        note: String? = nil,
        source: String? = nil,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.videoId = videoId
        self.url = url ?? YouTubeURLParser.canonicalWatchURL(videoId: videoId)
        self.title = title ?? videoId
        self.thumbnailUrl = thumbnailUrl ?? YouTubeURLParser.defaultThumbnailURL(videoId: videoId)
        self.posterPath = posterPath
        self.site = site
        self.state = state
        self.captionsPath = captionsPath
        self.secondaryCaptionsPath = secondaryCaptionsPath
        self.videoPath = videoPath
        self.audioPath = audioPath
        self.videoUrl = videoUrl
        self.audioUrl = audioUrl
        self.audioMimeType = audioMimeType
        self.durationMs = durationMs
        self.videoWidth = videoWidth
        self.videoHeight = videoHeight
        self.quality = quality
        self.subtitleLabel = subtitleLabel
        self.subtitleIsAuto = subtitleIsAuto
        self.secondarySubtitleLabel = secondarySubtitleLabel
        self.secondarySubtitleIsAuto = secondarySubtitleIsAuto
        self.sizeBytes = sizeBytes
        self.downloadedBytes = downloadedBytes
        self.percent = percent
        self.speedBps = speedBps
        self.etaSeconds = etaSeconds
        self.note = note
        self.source = source
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case videoId, url, title, thumbnailUrl, posterPath, site, state
        case captionsPath, secondaryCaptionsPath, videoPath, audioPath
        case videoUrl, audioUrl, audioMimeType, durationMs, videoWidth, videoHeight
        case quality, subtitleLabel, subtitleIsAuto
        case secondarySubtitleLabel, secondarySubtitleIsAuto
        case sizeBytes, downloadedBytes, percent, speedBps, etaSeconds
        case note, source, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let videoId = try c.decode(String.self, forKey: .videoId)
        self.videoId = videoId

        let decodedUrl = try c.decodeIfPresent(String.self, forKey: .url)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.url = (decodedUrl?.isEmpty == false ? decodedUrl! : YouTubeURLParser.canonicalWatchURL(videoId: videoId))

        let decodedTitle = try c.decodeIfPresent(String.self, forKey: .title)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = (decodedTitle?.isEmpty == false ? decodedTitle! : videoId)

        let decodedThumb = try c.decodeIfPresent(String.self, forKey: .thumbnailUrl)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.thumbnailUrl = (decodedThumb?.isEmpty == false ? decodedThumb! : YouTubeURLParser.defaultThumbnailURL(videoId: videoId))

        self.posterPath = try c.decodeIfPresent(String.self, forKey: .posterPath)
        self.site = (try c.decodeIfPresent(String.self, forKey: .site)) ?? "YouTube"
        self.captionsPath = try c.decodeIfPresent(String.self, forKey: .captionsPath)
        self.secondaryCaptionsPath = try c.decodeIfPresent(String.self, forKey: .secondaryCaptionsPath)

        if let rawState = try c.decodeIfPresent(String.self, forKey: .state),
           let parsedState = LibraryEntryState(rawValue: rawState.lowercased()) {
            self.state = parsedState
        } else {
            self.state = self.captionsPath != nil ? .ready : .pending
        }

        self.videoPath = try c.decodeIfPresent(String.self, forKey: .videoPath)
        self.audioPath = try c.decodeIfPresent(String.self, forKey: .audioPath)
        self.videoUrl = try c.decodeIfPresent(String.self, forKey: .videoUrl)
        self.audioUrl = try c.decodeIfPresent(String.self, forKey: .audioUrl)
        self.audioMimeType = try c.decodeIfPresent(String.self, forKey: .audioMimeType)
        self.durationMs = Self.decodeInt64Flexibly(from: c, forKey: .durationMs)
        self.videoWidth = try c.decodeIfPresent(Int.self, forKey: .videoWidth)
        self.videoHeight = try c.decodeIfPresent(Int.self, forKey: .videoHeight)
        self.quality = try c.decodeIfPresent(String.self, forKey: .quality)
        self.subtitleLabel = try c.decodeIfPresent(String.self, forKey: .subtitleLabel)
        self.subtitleIsAuto = try c.decodeIfPresent(Bool.self, forKey: .subtitleIsAuto)
        self.secondarySubtitleLabel = try c.decodeIfPresent(String.self, forKey: .secondarySubtitleLabel)
        self.secondarySubtitleIsAuto = try c.decodeIfPresent(Bool.self, forKey: .secondarySubtitleIsAuto)
        self.sizeBytes = Self.decodeInt64Flexibly(from: c, forKey: .sizeBytes)
        self.downloadedBytes = Self.decodeInt64Flexibly(from: c, forKey: .downloadedBytes)
        self.percent = try c.decodeIfPresent(Double.self, forKey: .percent)
        self.speedBps = Self.decodeInt64Flexibly(from: c, forKey: .speedBps)
        self.etaSeconds = Self.decodeInt64Flexibly(from: c, forKey: .etaSeconds)
        self.note = try c.decodeIfPresent(String.self, forKey: .note)
        self.source = try c.decodeIfPresent(String.self, forKey: .source)

        let now = Int64(Date().timeIntervalSince1970 * 1000)
        self.createdAt = Self.decodeInt64Flexibly(from: c, forKey: .createdAt) ?? now
        self.updatedAt = Self.decodeInt64Flexibly(from: c, forKey: .updatedAt) ?? self.createdAt
    }

    private static func decodeInt64Flexibly(
        from container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) -> Int64? {
        if let val = try? container.decodeIfPresent(Int64.self, forKey: key) {
            return val
        }
        if let dbl = try? container.decodeIfPresent(Double.self, forKey: key), dbl.isFinite {
            return Int64(dbl)
        }
        return nil
    }

    public var primaryMediaPath: String? {
        if let v = videoPath, !v.isEmpty { return v }
        if let a = audioPath, !a.isEmpty { return a }
        return nil
    }

    public var formattedDuration: String? {
        guard let durationMs, durationMs > 0 else { return nil }
        return MediaFormatters.formatDuration(ms: durationMs)
    }

    public var formattedSize: String? {
        guard let sizeBytes, sizeBytes > 0 else { return nil }
        return MediaFormatters.formatBytes(sizeBytes)
    }
}

/// One line in `library/archive.jsonl`.
public struct ArchiveRecord: Codable, Sendable, Equatable {
    public let k: [String]
    public let p: String?
    public let captions: String?

    public init(videoId: String, mediaPath: String?, captionsPath: String?) {
        self.k = ["youtube", videoId]
        self.p = mediaPath
        self.captions = captionsPath
    }

    public var videoId: String? {
        k.count >= 2 ? k[1] : nil
    }
}
