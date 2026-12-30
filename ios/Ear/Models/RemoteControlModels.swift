import Foundation

public enum RemoteAction: String, Codable, Equatable, Hashable, Sendable {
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

public struct RemoteControlCommand: Codable, Equatable, Sendable {
    public let commandId: String
    public let fromDeviceId: String
    public let fromDeviceName: String
    public let targetDeviceId: String
    public let action: RemoteAction
    public let positionSec: Double?
    public let rate: Double?
    public let videoId: String?
    public let sentAt: Int64

    public init(
        commandId: String = UUID().uuidString,
        fromDeviceId: String,
        fromDeviceName: String,
        targetDeviceId: String,
        action: RemoteAction,
        positionSec: Double? = nil,
        rate: Double? = nil,
        videoId: String? = nil,
        sentAt: Int64 = Int64(Date().timeIntervalSince1970)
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

public struct RemotePlaybackState: Codable, Equatable, Identifiable, Sendable {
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

    public var id: String { deviceId }

    public init(
        deviceId: String,
        deviceName: String,
        role: DeviceRole,
        videoId: String? = nil,
        title: String? = nil,
        isPlaying: Bool = false,
        positionSec: Double = 0,
        durationSec: Double? = nil,
        rate: Double = 1.0,
        sentenceIndex: Int? = nil,
        totalSentences: Int? = nil,
        abLoopActive: Bool = false,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970)
    ) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.role = role
        self.videoId = videoId
        self.title = title
        self.isPlaying = isPlaying
        self.positionSec = positionSec
        self.durationSec = durationSec
        self.rate = rate
        self.sentenceIndex = sentenceIndex
        self.totalSentences = totalSentences
        self.abLoopActive = abLoopActive
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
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

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.deviceId = try c.decode(String.self, forKey: .deviceId)
        self.deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName) ?? deviceId
        self.role = try c.decodeIfPresent(DeviceRole.self, forKey: .role) ?? .hub
        self.videoId = try c.decodeIfPresent(String.self, forKey: .videoId)
        self.title = try c.decodeIfPresent(String.self, forKey: .title)
        self.isPlaying = try c.decodeIfPresent(Bool.self, forKey: .isPlaying) ?? false
        self.positionSec = try c.decodeIfPresent(Double.self, forKey: .positionSec) ?? 0
        self.durationSec = try c.decodeIfPresent(Double.self, forKey: .durationSec)
        self.rate = try c.decodeIfPresent(Double.self, forKey: .rate) ?? 1.0
        self.sentenceIndex = try c.decodeIfPresent(Int.self, forKey: .sentenceIndex)
        self.totalSentences = try c.decodeIfPresent(Int.self, forKey: .totalSentences)
        self.abLoopActive = try c.decodeIfPresent(Bool.self, forKey: .abLoopActive) ?? false
        self.updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

public struct RemoteAck: Codable, Equatable, Sendable {
    public let commandId: String
    public let targetDeviceId: String
    public let delivered: Bool
    public let reason: String?

    public init(
        commandId: String,
        targetDeviceId: String,
        delivered: Bool,
        reason: String? = nil
    ) {
        self.commandId = commandId
        self.targetDeviceId = targetDeviceId
        self.delivered = delivered
        self.reason = reason
    }
}

public enum RemoteEnvelope: Equatable, Sendable {
    case command(RemoteControlCommand)
    case state(RemotePlaybackState)
    case stateSnapshot([RemotePlaybackState])
    case ack(RemoteAck)
    case error(String)
}

extension RemoteEnvelope: Codable {
    private enum CodingKeys: String, CodingKey {
        case type
        case commandId
        case fromDeviceId
        case fromDeviceName
        case targetDeviceId
        case action
        case positionSec
        case rate
        case videoId
        case sentAt
        case state
        case states
        case delivered
        case reason
        case message
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "command":
            let cmd = try RemoteControlCommand(from: decoder)
            self = .command(cmd)
        case "state":
            let state = try c.decode(RemotePlaybackState.self, forKey: .state)
            self = .state(state)
        case "state_snapshot":
            let states = try c.decode([RemotePlaybackState].self, forKey: .states)
            self = .stateSnapshot(states)
        case "ack":
            let ack = RemoteAck(
                commandId: try c.decode(String.self, forKey: .commandId),
                targetDeviceId: try c.decode(String.self, forKey: .targetDeviceId),
                delivered: try c.decode(Bool.self, forKey: .delivered),
                reason: try c.decodeIfPresent(String.self, forKey: .reason)
            )
            self = .ack(ack)
        case "error":
            let message = try c.decode(String.self, forKey: .message)
            self = .error(message)
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: c,
                debugDescription: "Unknown RemoteEnvelope type: \(type)"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .command(let cmd):
            try c.encode("command", forKey: .type)
            try c.encode(cmd.commandId, forKey: .commandId)
            try c.encode(cmd.fromDeviceId, forKey: .fromDeviceId)
            try c.encode(cmd.fromDeviceName, forKey: .fromDeviceName)
            try c.encode(cmd.targetDeviceId, forKey: .targetDeviceId)
            try c.encode(cmd.action, forKey: .action)
            try c.encodeIfPresent(cmd.positionSec, forKey: .positionSec)
            try c.encodeIfPresent(cmd.rate, forKey: .rate)
            try c.encodeIfPresent(cmd.videoId, forKey: .videoId)
            try c.encode(cmd.sentAt, forKey: .sentAt)
        case .state(let state):
            try c.encode("state", forKey: .type)
            try c.encode(state, forKey: .state)
        case .stateSnapshot(let states):
            try c.encode("state_snapshot", forKey: .type)
            try c.encode(states, forKey: .states)
        case .ack(let ack):
            try c.encode("ack", forKey: .type)
            try c.encode(ack.commandId, forKey: .commandId)
            try c.encode(ack.targetDeviceId, forKey: .targetDeviceId)
            try c.encode(ack.delivered, forKey: .delivered)
            try c.encodeIfPresent(ack.reason, forKey: .reason)
        case .error(let message):
            try c.encode("error", forKey: .type)
            try c.encode(message, forKey: .message)
        }
    }
}
