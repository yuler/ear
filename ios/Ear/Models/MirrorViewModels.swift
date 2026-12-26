import Foundation

public enum MirrorItemStatus: String, Equatable, Sendable {
    case ready
    case syncing
    case queued
    case away
    case removed
}

public struct MirrorSourceRef: Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let shortName: String
    public let online: Bool

    public init(id: String, name: String, shortName: String, online: Bool) {
        self.id = id
        self.name = name
        self.shortName = shortName
        self.online = online
    }
}

public struct MirrorItemView: Equatable, Identifiable, Sendable {
    public let videoId: String
    public let title: String
    public let thumbnailUrl: String
    public let url: String?
    public let site: String?
    public let durationMs: Int?
    public let videoWidth: Int?
    public let videoHeight: Int?
    public let quality: String?
    public let subtitleLabel: String?
    public let subtitleIsAuto: Bool?
    public let secondarySubtitleLabel: String?
    public let secondarySubtitleIsAuto: Bool?
    public let sizeBytes: Int64
    public let contentSha256: String?
    public let downloadedBytes: Int64
    public let progress: Double
    public let status: MirrorItemStatus
    public let priority: Bool
    public let hasCaptions: Bool
    public let hasSecondaryCaptions: Bool
    public let mediaExt: String
    public let mimeType: String
    public let localFileName: String?
    public let captionsFileName: String?
    public let secondaryCaptionsFileName: String?
    public let thumbnailFileName: String?
    public let sources: [MirrorSourceRef]
    public let fallbackSourceShortName: String?
    public let createdAt: Int64?
    public let updatedAt: Int64

    public init(
        videoId: String,
        title: String,
        thumbnailUrl: String,
        url: String?,
        site: String?,
        durationMs: Int?,
        videoWidth: Int?,
        videoHeight: Int?,
        quality: String?,
        subtitleLabel: String?,
        subtitleIsAuto: Bool?,
        secondarySubtitleLabel: String? = nil,
        secondarySubtitleIsAuto: Bool? = nil,
        sizeBytes: Int64,
        contentSha256: String?,
        downloadedBytes: Int64,
        progress: Double,
        status: MirrorItemStatus,
        priority: Bool,
        hasCaptions: Bool,
        hasSecondaryCaptions: Bool = false,
        mediaExt: String,
        mimeType: String,
        localFileName: String?,
        captionsFileName: String?,
        secondaryCaptionsFileName: String? = nil,
        thumbnailFileName: String?,
        sources: [MirrorSourceRef],
        fallbackSourceShortName: String?,
        createdAt: Int64?,
        updatedAt: Int64
    ) {
        self.videoId = videoId
        self.title = title
        self.thumbnailUrl = thumbnailUrl
        self.url = url
        self.site = site
        self.durationMs = durationMs
        self.videoWidth = videoWidth
        self.videoHeight = videoHeight
        self.quality = quality
        self.subtitleLabel = subtitleLabel
        self.subtitleIsAuto = subtitleIsAuto
        self.secondarySubtitleLabel = secondarySubtitleLabel
        self.secondarySubtitleIsAuto = secondarySubtitleIsAuto
        self.sizeBytes = sizeBytes
        self.contentSha256 = contentSha256
        self.downloadedBytes = downloadedBytes
        self.progress = progress
        self.status = status
        self.priority = priority
        self.hasCaptions = hasCaptions
        self.hasSecondaryCaptions = hasSecondaryCaptions
        self.mediaExt = mediaExt
        self.mimeType = mimeType
        self.localFileName = localFileName
        self.captionsFileName = captionsFileName
        self.secondaryCaptionsFileName = secondaryCaptionsFileName
        self.thumbnailFileName = thumbnailFileName
        self.sources = sources
        self.fallbackSourceShortName = fallbackSourceShortName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var id: String { videoId }

    public var isAudioOnly: Bool {
        if mimeType.hasPrefix("audio/") { return true }
        return ["m4a", "mp3", "opus", "ogg"].contains(mediaExt.lowercased())
    }

    public var mediaAspect: Double? {
        guard let w = videoWidth, let h = videoHeight, w > 0, h > 0 else { return nil }
        return Double(w) / Double(h)
    }
}

public struct SyncStats: Equatable, Sendable {
    public let ready: Int
    public let syncing: Int
    public let queued: Int
    public let away: Int
    public let removed: Int
    public let reachableWanted: Int
    public let overallProgress: Double
    public let complete: Bool
}

public struct OfflineStorageSummary: Equatable, Sendable {
    public let readyCount: Int
    public let totalBytes: Int64
}

public struct PairPayload: Equatable, Sendable {
    public let transport: TransportKind
    public let host: String
    public let port: Int
    public let code: String
    public let name: String?

    public init(transport: TransportKind = .lan, host: String, port: Int, code: String, name: String? = nil) {
        self.transport = transport
        self.host = host
        self.port = port
        self.code = code
        self.name = name
    }
}
