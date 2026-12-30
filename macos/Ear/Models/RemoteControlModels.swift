import Foundation

/// Wire-compatible remote playback action shared across `ear serve`, Desktop, macOS, and iOS.
public enum RemoteAction: String, Codable, Equatable, Sendable, CaseIterable {
    case play
    case pause
    case togglePlay
    case seek
    case nextSentence
    case prevSentence
    case setRate
    case toggleABLoop = "toggleABLoop"
    case openVideo
}

/// Real-time playback control command routed between paired group devices.
public struct RemoteControlCommand: Codable, Equatable, Sendable, Identifiable {
    public var id: String { commandId }
    public let commandId: String
    public let fromDeviceId: String
    public let fromDeviceName: String
    public let targetDeviceId: String
    public let action: RemoteAction
    public let positionSec: Double?
    public let rate: Double?
    public let videoId: String?
    public let sentAt: Int64

    enum CodingKeys: String, CodingKey {
        case commandId
        case fromDeviceId
        case fromDeviceName
        case targetDeviceId
        case action
        case positionSec
        case rate
        case videoId
        case sentAt
    }

    public init(
        commandId: String = UUID().uuidString,
        fromDeviceId: String,
        fromDeviceName: String,
        targetDeviceId: String,
        action: RemoteAction,
        positionSec: Double? = nil,
        rate: Double? = nil,
        videoId: String? = nil,
        sentAt: Int64 = SyncedStudyState.nowEpochSec()
    ) {
        self.commandId = commandId
        self.fromDeviceId = fromDeviceId
        self.fromDeviceName = fromDeviceName
        self.targetDeviceId = targetDeviceId
        self.action = action
        self.positionSec = positionSec
        self.rate = rate
        self.videoId = videoId
        self.sentAt = sentAt
    }
}

/// Live playback state snapshot published by a group device for remote control UIs.
public struct RemotePlaybackState: Codable, Equatable, Sendable, Identifiable {
    public var id: String { deviceId }
    public let deviceId: String
    public let deviceName: String
    public let role: DeviceRole
    public let videoId: String?
    public let title: String?
    public let isPlaying: Bool
    public let positionSec: Double
    public let durationSec: Double?
    public let rate: Double
    public let sentenceIndex: Int?
    public let totalSentences: Int?
    public let abLoopActive: Bool
    public let updatedAt: Int64

    enum CodingKeys: String, CodingKey {
        case deviceId
        case deviceName
        case role
        case videoId
        case title
        case isPlaying
        case positionSec
        case durationSec
        case rate
        case sentenceIndex
        case totalSentences
        case abLoopActive
        case updatedAt
    }

    public init(
        deviceId: String,
        deviceName: String,
        role: DeviceRole,
        videoId: String? = nil,
        title: String? = nil,
        isPlaying: Bool,
        positionSec: Double,
        durationSec: Double? = nil,
        rate: Double = 1.0,
        sentenceIndex: Int? = nil,
        totalSentences: Int? = nil,
        abLoopActive: Bool = false,
        updatedAt: Int64 = SyncedStudyState.nowEpochSec()
    ) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.role = role
        self.videoId = videoId
        self.title = title
        self.isPlaying = isPlaying
        self.positionSec = max(0, positionSec)
        self.durationSec = durationSec.map { max(0, $0) }
        self.rate = rate > 0 ? rate : 1.0
        self.sentenceIndex = sentenceIndex
        self.totalSentences = totalSentences
        self.abLoopActive = abLoopActive
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            deviceId: try c.decodeIfPresent(String.self, forKey: .deviceId) ?? "",
            deviceName: try c.decodeIfPresent(String.self, forKey: .deviceName) ?? "",
            role: try c.decodeIfPresent(DeviceRole.self, forKey: .role) ?? .mobile,
            videoId: try c.decodeIfPresent(String.self, forKey: .videoId),
            title: try c.decodeIfPresent(String.self, forKey: .title),
            isPlaying: try c.decodeIfPresent(Bool.self, forKey: .isPlaying) ?? false,
            positionSec: try c.decodeIfPresent(Double.self, forKey: .positionSec) ?? 0,
            durationSec: try c.decodeIfPresent(Double.self, forKey: .durationSec),
            rate: try c.decodeIfPresent(Double.self, forKey: .rate) ?? 1.0,
            sentenceIndex: try c.decodeIfPresent(Int.self, forKey: .sentenceIndex),
            totalSentences: try c.decodeIfPresent(Int.self, forKey: .totalSentences),
            abLoopActive: try c.decodeIfPresent(Bool.self, forKey: .abLoopActive) ?? false,
            updatedAt: try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
        )
    }

    public var formattedPosition: String {
        NowPlayingPresence.formatTimestamp(positionSec)
    }
}
