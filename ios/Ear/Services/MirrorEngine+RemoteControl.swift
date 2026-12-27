import Foundation

extension MirrorEngine {
    public var remotePlaybackStates: [RemotePlaybackState] {
        let selfId = effectiveSelfDeviceId
        return remoteController.remoteStates.filter { $0.deviceId != selfId }
    }

    public var controllableRemoteDevices: [GroupMember] {
        guard let group else { return [] }
        let revokedIds = Set(group.revocations.map(\.deviceId))
        return group.members.filter { member in
            guard member.id != group.selfDeviceId, !revokedIds.contains(member.id) else {
                return false
            }
            if member.role == .hub {
                return onlineMacIds.contains(member.id) || member.online
            }
            return onlinePeerIds.contains(member.id)
                || member.online
                || remotePlaybackStates.contains(where: { $0.deviceId == member.id })
        }
    }

    public func refreshRemoteControlConnection() {
        guard isInGroup, !pausedInBackground, let auth = activeGroupAuth() else {
            disconnectRemoteControl()
            return
        }
        guard let hub = macs.first(where: { onlineMacIds.contains($0.id) }) else {
            if remoteController.isConnected {
                remoteController.disconnect()
            }
            return
        }
        let extra = activeEndpointByMacId[hub.id].map { [$0] } ?? []
        let candidates = endpointRouter.orderedCandidates(
            forDeviceId: hub.id,
            advertisedEndpoints: hub.resolvedEndpoints,
            extraEndpoints: extra
        )
        guard !candidates.isEmpty else { return }

        remoteController.onIncomingCommand = { [weak self] command in
            self?.onRemoteCommand?(command)
        }
        remoteController.connect(
            hubId: hub.id,
            endpoints: candidates,
            auth: auth,
            deviceName: effectiveSelfDeviceName
        )
    }

    public func disconnectRemoteControl() {
        remoteController.disconnect()
    }

    @discardableResult
    public func sendRemoteCommand(
        targetDeviceId: String,
        action: RemoteAction,
        positionSec: Double? = nil,
        rate: Double? = nil,
        videoId: String? = nil
    ) -> RemoteControlCommand? {
        remoteController.selfDeviceId = effectiveSelfDeviceId
        remoteController.selfDeviceName = effectiveSelfDeviceName
        return remoteController.sendCommand(
            targetDeviceId: targetDeviceId,
            action: action,
            positionSec: positionSec,
            rate: rate,
            videoId: videoId
        )
    }

    @discardableResult
    public func pushVideoToDevice(
        videoId: String,
        positionSec: Double,
        targetDeviceId: String
    ) -> RemoteControlCommand? {
        sendRemoteCommand(
            targetDeviceId: targetDeviceId,
            action: .openVideo,
            positionSec: max(0, positionSec),
            videoId: videoId
        )
    }

    public func publishLocalRemoteState(
        videoId: String?,
        title: String?,
        isPlaying: Bool,
        positionSec: Double,
        durationSec: Double?,
        rate: Double,
        sentenceIndex: Int?,
        totalSentences: Int?,
        abLoopActive: Bool
    ) {
        guard isInGroup else { return }
        let state = RemotePlaybackState(
            deviceId: effectiveSelfDeviceId,
            deviceName: effectiveSelfDeviceName,
            role: .mobile,
            videoId: videoId,
            title: title,
            isPlaying: isPlaying,
            positionSec: max(0, positionSec),
            durationSec: durationSec,
            rate: rate,
            sentenceIndex: sentenceIndex,
            totalSentences: totalSentences,
            abLoopActive: abLoopActive,
            updatedAt: Int64(Date().timeIntervalSince1970)
        )
        remoteController.publishLocalState(state)
    }
}
