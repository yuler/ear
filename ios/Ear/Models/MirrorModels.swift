import SwiftUI

public enum AppAppearance: String, Codable, CaseIterable, Sendable, Identifiable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

public enum LibraryViewMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case grid
    case list

    public var id: String { rawValue }
}

public enum AppLanguage: String, Codable, CaseIterable, Sendable, Identifiable {
    case zh
    case en

    public var id: String { rawValue }
}

public enum TransportKind: String, Codable, Sendable {
    case lan
    case relay
}

public struct MirrorSettings: Codable, Equatable, Sendable {
    public var appearance: AppAppearance = .system
    public var language: AppLanguage = .zh
    public var backgroundSync: Bool = true
    public var libraryViewMode: LibraryViewMode = .grid
    /// Transcript pane (inspector + scrolling sentence list) below or beside the video.
    public var showSubtitles: Bool = true
    /// CC captions drawn over the video: in fullscreen, and inline while the transcript pane is off.
    public var showVideoCaptions: Bool = true
    /// Show secondary (native-language) subtitles below primary subtitles when available.
    public var showBilingualSubtitles: Bool = true

    public init(
        appearance: AppAppearance = .system,
        language: AppLanguage = .zh,
        backgroundSync: Bool = true,
        libraryViewMode: LibraryViewMode = .grid,
        showSubtitles: Bool = true,
        showVideoCaptions: Bool = true,
        showBilingualSubtitles: Bool = true
    ) {
        self.appearance = appearance
        self.language = language
        self.backgroundSync = backgroundSync
        self.libraryViewMode = libraryViewMode
        self.showSubtitles = showSubtitles
        self.showVideoCaptions = showVideoCaptions
        self.showBilingualSubtitles = showBilingualSubtitles
    }

    private enum CodingKeys: String, CodingKey {
        case appearance
        case language
        case backgroundSync
        case libraryViewMode
        case showSubtitles
        /// Stored under the pre-split key so existing users keep their CC preference.
        case showVideoCaptions = "showFullscreenSubtitles"
        case showBilingualSubtitles
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.appearance = try c.decodeIfPresent(AppAppearance.self, forKey: .appearance) ?? .system
        self.language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .zh
        self.backgroundSync = try c.decodeIfPresent(Bool.self, forKey: .backgroundSync) ?? true
        self.libraryViewMode = try c.decodeIfPresent(LibraryViewMode.self, forKey: .libraryViewMode) ?? .grid
        self.showSubtitles = try c.decodeIfPresent(Bool.self, forKey: .showSubtitles) ?? true
        self.showVideoCaptions = try c.decodeIfPresent(Bool.self, forKey: .showVideoCaptions) ?? true
        self.showBilingualSubtitles = try c.decodeIfPresent(Bool.self, forKey: .showBilingualSubtitles) ?? true
    }
}

public struct StudyProgressSummary: Codable, Equatable, Sendable {
    public var lastOpenedAt: Int64?
    public var lastPositionSec: Double?
    public var durationSec: Double?
    public var lastSentenceIndex: Int?
    public var totalSentences: Int?

    public init(
        lastOpenedAt: Int64? = nil,
        lastPositionSec: Double? = nil,
        durationSec: Double? = nil,
        lastSentenceIndex: Int? = nil,
        totalSentences: Int? = nil
    ) {
        self.lastOpenedAt = lastOpenedAt
        self.lastPositionSec = lastPositionSec
        self.durationSec = durationSec
        self.lastSentenceIndex = lastSentenceIndex
        self.totalSentences = totalSentences
    }

    public var watchedFraction: Double {
        if let duration = durationSec, duration > 0, let pos = lastPositionSec, pos > 0 {
            return min(1, max(0, pos / duration))
        }
        if let total = totalSentences, total > 0, let idx = lastSentenceIndex {
            return min(1, max(0, Double(idx + 1) / Double(total)))
        }
        return 0
    }

    public var isCompleted: Bool {
        if watchedFraction >= 0.95 { return true }
        if let total = totalSentences, total > 0, let idx = lastSentenceIndex, idx >= total - 1 {
            return true
        }
        return false
    }

    public var hasStarted: Bool {
        lastOpenedAt != nil || (lastPositionSec ?? 0) > 0
    }

    public var remainingSeconds: Double? {
        guard let duration = durationSec, duration > 0 else { return nil }
        let pos = max(0, lastPositionSec ?? 0)
        return max(0, duration - pos)
    }
}

public struct PairedMac: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var shortName: String
    public var transport: TransportKind
    public var host: String
    public var port: Int
    public var deviceId: String
    public var pairedAt: Int64
    public var lastSyncedAt: Int64?

    public init(
        id: String,
        name: String,
        shortName: String,
        transport: TransportKind = .lan,
        host: String,
        port: Int,
        deviceId: String,
        pairedAt: Int64,
        lastSyncedAt: Int64? = nil
    ) {
        self.id = id
        self.name = name
        self.shortName = shortName
        self.transport = transport
        self.host = host
        self.port = port
        self.deviceId = deviceId
        self.pairedAt = pairedAt
        self.lastSyncedAt = lastSyncedAt
    }
}

public struct RemoteCatalogItem: Codable, Equatable, Identifiable, Sendable {
    public let videoId: String
    public let title: String
    public let thumbnailUrl: String
    public let url: String?
    public let site: String?
    public let durationMs: Int?
    public let videoWidth: Int?
    public let videoHeight: Int?
    public let sizeBytes: Int64
    public let contentSha256: String?
    public let quality: String?
    public let subtitleLabel: String?
    public let subtitleIsAuto: Bool?
    public let secondarySubtitleLabel: String?
    public let secondarySubtitleIsAuto: Bool?
    public let mediaExt: String
    public let mimeType: String
    public let hasCaptions: Bool
    public let hasSecondaryCaptions: Bool
    public let captionsSha256: String?
    public let secondaryCaptionsSha256: String?
    public let hasPoster: Bool
    public let createdAt: Int64?
    public let updatedAt: Int64

    public var id: String { videoId }

    public init(
        videoId: String,
        title: String,
        thumbnailUrl: String = "",
        url: String? = nil,
        site: String? = nil,
        durationMs: Int? = nil,
        videoWidth: Int? = nil,
        videoHeight: Int? = nil,
        sizeBytes: Int64,
        contentSha256: String? = nil,
        quality: String? = nil,
        subtitleLabel: String? = nil,
        subtitleIsAuto: Bool? = nil,
        secondarySubtitleLabel: String? = nil,
        secondarySubtitleIsAuto: Bool? = nil,
        mediaExt: String = "mp4",
        mimeType: String = "video/mp4",
        hasCaptions: Bool = false,
        hasSecondaryCaptions: Bool = false,
        captionsSha256: String? = nil,
        secondaryCaptionsSha256: String? = nil,
        hasPoster: Bool = false,
        createdAt: Int64? = nil,
        updatedAt: Int64 = 0
    ) {
        self.videoId = videoId
        self.title = title
        self.thumbnailUrl = thumbnailUrl
        self.url = url
        self.site = site
        self.durationMs = durationMs
        self.videoWidth = videoWidth
        self.videoHeight = videoHeight
        self.sizeBytes = sizeBytes
        self.contentSha256 = contentSha256
        self.quality = quality
        self.subtitleLabel = subtitleLabel
        self.subtitleIsAuto = subtitleIsAuto
        self.secondarySubtitleLabel = secondarySubtitleLabel
        self.secondarySubtitleIsAuto = secondarySubtitleIsAuto
        self.mediaExt = mediaExt
        self.mimeType = mimeType
        self.hasCaptions = hasCaptions
        self.hasSecondaryCaptions = hasSecondaryCaptions
        self.captionsSha256 = captionsSha256
        self.secondaryCaptionsSha256 = secondaryCaptionsSha256
        self.hasPoster = hasPoster
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case videoId, title, thumbnailUrl, url, site, durationMs
        case videoWidth, videoHeight, sizeBytes, contentSha256, quality
        case subtitleLabel, subtitleIsAuto, secondarySubtitleLabel, secondarySubtitleIsAuto
        case mediaExt, mimeType, hasCaptions, hasSecondaryCaptions
        case captionsSha256, secondaryCaptionsSha256, hasPoster, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.videoId = try c.decode(String.self, forKey: .videoId)
        self.title = try c.decode(String.self, forKey: .title)
        self.thumbnailUrl = try c.decodeIfPresent(String.self, forKey: .thumbnailUrl) ?? ""
        self.url = try c.decodeIfPresent(String.self, forKey: .url)
        self.site = try c.decodeIfPresent(String.self, forKey: .site)
        self.durationMs = try c.decodeIfPresent(Int.self, forKey: .durationMs)
        self.videoWidth = try c.decodeIfPresent(Int.self, forKey: .videoWidth)
        self.videoHeight = try c.decodeIfPresent(Int.self, forKey: .videoHeight)
        self.sizeBytes = try c.decode(Int64.self, forKey: .sizeBytes)
        self.contentSha256 = try c.decodeIfPresent(String.self, forKey: .contentSha256)
        self.quality = try c.decodeIfPresent(String.self, forKey: .quality)
        self.subtitleLabel = try c.decodeIfPresent(String.self, forKey: .subtitleLabel)
        self.subtitleIsAuto = try c.decodeIfPresent(Bool.self, forKey: .subtitleIsAuto)
        self.secondarySubtitleLabel = try c.decodeIfPresent(String.self, forKey: .secondarySubtitleLabel)
        self.secondarySubtitleIsAuto = try c.decodeIfPresent(Bool.self, forKey: .secondarySubtitleIsAuto)
        self.mediaExt = try c.decodeIfPresent(String.self, forKey: .mediaExt) ?? "mp4"
        self.mimeType = try c.decodeIfPresent(String.self, forKey: .mimeType) ?? "video/mp4"
        self.hasCaptions = try c.decodeIfPresent(Bool.self, forKey: .hasCaptions) ?? false
        self.hasSecondaryCaptions = try c.decodeIfPresent(Bool.self, forKey: .hasSecondaryCaptions) ?? false
        self.captionsSha256 = try c.decodeIfPresent(String.self, forKey: .captionsSha256)
        self.secondaryCaptionsSha256 = try c.decodeIfPresent(String.self, forKey: .secondaryCaptionsSha256)
        self.hasPoster = try c.decodeIfPresent(Bool.self, forKey: .hasPoster) ?? false
        self.createdAt = try c.decodeIfPresent(Int64.self, forKey: .createdAt)
        self.updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

public struct RemoteCaptionUpdate: Codable, Equatable, Sendable {
    public let videoId: String
    public let subtitleLabel: String?
    public let subtitleIsAuto: Bool?
    public let secondarySubtitleLabel: String?
    public let secondarySubtitleIsAuto: Bool?
    public let hasCaptions: Bool
    public let hasSecondaryCaptions: Bool
    public let captionsSha256: String?
    public let secondaryCaptionsSha256: String?
    public let updatedAt: Int64

    public init(
        videoId: String,
        subtitleLabel: String? = nil,
        subtitleIsAuto: Bool? = nil,
        secondarySubtitleLabel: String? = nil,
        secondarySubtitleIsAuto: Bool? = nil,
        hasCaptions: Bool = false,
        hasSecondaryCaptions: Bool = false,
        captionsSha256: String? = nil,
        secondaryCaptionsSha256: String? = nil,
        updatedAt: Int64 = 0
    ) {
        self.videoId = videoId
        self.subtitleLabel = subtitleLabel
        self.subtitleIsAuto = subtitleIsAuto
        self.secondarySubtitleLabel = secondarySubtitleLabel
        self.secondarySubtitleIsAuto = secondarySubtitleIsAuto
        self.hasCaptions = hasCaptions
        self.hasSecondaryCaptions = hasSecondaryCaptions
        self.captionsSha256 = captionsSha256
        self.secondaryCaptionsSha256 = secondaryCaptionsSha256
        self.updatedAt = updatedAt
    }
}

public struct DeviceInventoryItem: Codable, Equatable, Sendable {
    public let videoId: String
    public let title: String
    public let thumbnailUrl: String
    public let url: String?
    public let durationMs: Int?
    public let hasCaptions: Bool
    public let hasSecondaryCaptions: Bool
    public let subtitleLabel: String?
    public let subtitleIsAuto: Bool?
    public let secondarySubtitleLabel: String?
    public let secondarySubtitleIsAuto: Bool?
    public let captionsSha256: String?
    public let secondaryCaptionsSha256: String?
    public let updatedAt: Int64

    public init(
        videoId: String,
        title: String,
        thumbnailUrl: String = "",
        url: String? = nil,
        durationMs: Int? = nil,
        hasCaptions: Bool = false,
        hasSecondaryCaptions: Bool = false,
        subtitleLabel: String? = nil,
        subtitleIsAuto: Bool? = nil,
        secondarySubtitleLabel: String? = nil,
        secondarySubtitleIsAuto: Bool? = nil,
        captionsSha256: String? = nil,
        secondaryCaptionsSha256: String? = nil,
        updatedAt: Int64 = 0
    ) {
        self.videoId = videoId
        self.title = title
        self.thumbnailUrl = thumbnailUrl
        self.url = url
        self.durationMs = durationMs
        self.hasCaptions = hasCaptions
        self.hasSecondaryCaptions = hasSecondaryCaptions
        self.subtitleLabel = subtitleLabel
        self.subtitleIsAuto = subtitleIsAuto
        self.secondarySubtitleLabel = secondarySubtitleLabel
        self.secondarySubtitleIsAuto = secondarySubtitleIsAuto
        self.captionsSha256 = captionsSha256
        self.secondaryCaptionsSha256 = secondaryCaptionsSha256
        self.updatedAt = updatedAt
    }
}

public enum LocalRecordState: String, Codable, Sendable {
    case partial
    case ready
    case removed
}

public struct LocalItemRecord: Codable, Equatable, Sendable {
    public let videoId: String
    public var state: LocalRecordState
    public var title: String
    public var thumbnailUrl: String
    public var url: String?
    public var site: String?
    public var durationMs: Int?
    public var videoWidth: Int?
    public var videoHeight: Int?
    public var quality: String?
    public var subtitleLabel: String?
    public var subtitleIsAuto: Bool?
    public var secondarySubtitleLabel: String?
    public var secondarySubtitleIsAuto: Bool?
    public var sizeBytes: Int64
    public var contentSha256: String?
    public var downloadedBytes: Int64
    public var mediaExt: String
    public var mimeType: String
    public var hasCaptions: Bool
    public var hasSecondaryCaptions: Bool?
    public var captionsSha256: String?
    public var secondaryCaptionsSha256: String?
    public var localFileName: String?
    public var captionsFileName: String?
    public var secondaryCaptionsFileName: String?
    public var thumbnailFileName: String?
    public var sourceMacId: String?
    public var sourceShortName: String?
    public var createdAt: Int64?
    public var updatedAt: Int64

    public init(
        videoId: String,
        state: LocalRecordState,
        title: String,
        thumbnailUrl: String = "",
        url: String? = nil,
        site: String? = nil,
        durationMs: Int? = nil,
        videoWidth: Int? = nil,
        videoHeight: Int? = nil,
        quality: String? = nil,
        subtitleLabel: String? = nil,
        subtitleIsAuto: Bool? = nil,
        secondarySubtitleLabel: String? = nil,
        secondarySubtitleIsAuto: Bool? = nil,
        sizeBytes: Int64,
        contentSha256: String? = nil,
        downloadedBytes: Int64 = 0,
        mediaExt: String = "mp4",
        mimeType: String = "video/mp4",
        hasCaptions: Bool = false,
        hasSecondaryCaptions: Bool? = nil,
        captionsSha256: String? = nil,
        secondaryCaptionsSha256: String? = nil,
        localFileName: String? = nil,
        captionsFileName: String? = nil,
        secondaryCaptionsFileName: String? = nil,
        thumbnailFileName: String? = nil,
        sourceMacId: String? = nil,
        sourceShortName: String? = nil,
        createdAt: Int64? = nil,
        updatedAt: Int64 = 0
    ) {
        self.videoId = videoId
        self.state = state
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
        self.mediaExt = mediaExt
        self.mimeType = mimeType
        self.hasCaptions = hasCaptions
        self.hasSecondaryCaptions = hasSecondaryCaptions
        self.captionsSha256 = captionsSha256
        self.secondaryCaptionsSha256 = secondaryCaptionsSha256
        self.localFileName = localFileName
        self.captionsFileName = captionsFileName
        self.secondaryCaptionsFileName = secondaryCaptionsFileName
        self.thumbnailFileName = thumbnailFileName
        self.sourceMacId = sourceMacId
        self.sourceShortName = sourceShortName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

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

public struct PersistedMobileData: Codable, Equatable, Sendable {
    public var settings: MirrorSettings = MirrorSettings()
    public var macs: [PairedMac] = []
    public var localItems: [String: LocalItemRecord] = [:]
    public var catalogs: [String: [RemoteCatalogItem]] = [:]
    public var studyProgress: [String: StudyProgressSummary] = [:]

    public init(
        settings: MirrorSettings = MirrorSettings(),
        macs: [PairedMac] = [],
        localItems: [String: LocalItemRecord] = [:],
        catalogs: [String: [RemoteCatalogItem]] = [:],
        studyProgress: [String: StudyProgressSummary] = [:]
    ) {
        self.settings = settings
        self.macs = macs
        self.localItems = localItems
        self.catalogs = catalogs
        self.studyProgress = studyProgress
    }
}
