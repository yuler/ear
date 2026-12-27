import Foundation

extension MirrorService {
    /// Remote peer playback states (excluding this hub), playing devices first.
    public var remotePeerStates: [RemotePlaybackState] {
        let localId = snapshot?.serverId
        return remoteStates
            .filter { !$0.deviceId.isEmpty && $0.deviceId != localId }
            .sorted { lhs, rhs in
                if lhs.isPlaying != rhs.isPlaying { return lhs.isPlaying }
                return lhs.updatedAt > rhs.updatedAt
            }
    }

    /// Sends a real-time remote playback command to another device via `ear serve` stdin.
    @discardableResult
    public func sendRemoteCommand(
        targetDeviceId: String,
        action: RemoteAction,
        positionSec: Double? = nil,
        rate: Double? = nil,
        videoId: String? = nil
    ) -> RemoteControlCommand {
        let command = RemoteControlCommand(
            fromDeviceId: snapshot?.serverId ?? "macos-local",
            fromDeviceName: snapshot?.serverName ?? (Host.current().localizedName ?? "Mac"),
            targetDeviceId: targetDeviceId,
            action: action,
            positionSec: positionSec,
            rate: rate,
            videoId: videoId
        )
        if let line = Self.encodeSendRemoteCommand(command) {
            writeControlLine(line)
        }
        return command
    }

    /// Publishes this Mac's live playback state (or `nil` to clear) via `ear serve` stdin.
    public func publishRemoteState(_ state: RemotePlaybackState?) {
        guard let line = Self.encodePublishRemoteState(state) else { return }
        writeControlLine(line)
    }

    /// Encodes the `send_remote_command` control-stdin JSON line.
    public static func encodeSendRemoteCommand(_ command: RemoteControlCommand) -> String? {
        struct Payload: Encodable {
            let cmd = "send_remote_command"
            let command: RemoteControlCommand
        }

        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(Payload(command: command)),
              let line = String(data: data, encoding: .utf8) else {
            return nil
        }
        return line
    }

    /// Encodes the `publish_remote_state` control-stdin JSON line (`state` is explicit `null` when clearing).
    public static func encodePublishRemoteState(_ state: RemotePlaybackState?) -> String? {
        struct Payload: Encodable {
            let cmd = "publish_remote_state"
            let state: RemotePlaybackState?

            enum CodingKeys: String, CodingKey {
                case cmd
                case state
            }

            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(cmd, forKey: .cmd)
                if let state {
                    try container.encode(state, forKey: .state)
                } else {
                    try container.encodeNil(forKey: .state)
                }
            }
        }

        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(Payload(state: state)),
              let line = String(data: data, encoding: .utf8) else {
            return nil
        }
        return line
    }
}
