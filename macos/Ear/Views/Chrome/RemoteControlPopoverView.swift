import SwiftUI

/// Compact popover for controlling playback on a paired remote device in real time.
struct RemoteControlPopoverView: View {
    @Environment(\.colorScheme) private var colorScheme
    let mirrorService: MirrorService
    let initialDeviceId: String?
    var currentVideo: (videoId: String, title: String, positionSec: Double?)? = nil

    @State private var selectedDeviceId: String?

    private static let ratePresets: [Double] = [0.75, 1.0, 1.25, 1.5]

    private var targets: [RemotePlaybackState] {
        var byId: [String: RemotePlaybackState] = [:]
        for state in mirrorService.remotePeerStates {
            byId[state.deviceId] = state
        }
        for session in mirrorService.snapshot?.remoteActiveSessions ?? [] where byId[session.deviceId] == nil {
            byId[session.deviceId] = RemotePlaybackState(
                deviceId: session.deviceId,
                deviceName: session.deviceName,
                role: session.role,
                videoId: session.videoId,
                title: session.title,
                isPlaying: session.isPlaying,
                positionSec: session.positionSec,
                durationSec: session.durationSec > 0 ? session.durationSec : nil,
                rate: 1.0,
                abLoopActive: false,
                updatedAt: session.updatedAt
            )
        }
        return byId.values.sorted { lhs, rhs in
            if lhs.isPlaying != rhs.isPlaying { return lhs.isPlaying }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    private var activeTarget: RemotePlaybackState? {
        let list = targets
        if let chosen = selectedDeviceId ?? initialDeviceId,
           let matched = list.first(where: { $0.deviceId == chosen }) {
            return matched
        }
        return list.first
    }

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        VStack(alignment: .leading, spacing: 12) {
            if let target = activeTarget {
                headerRow(target: target, theme: theme)
                trackInfoRow(target: target, theme: theme)
                transportRow(target: target, theme: theme)
                rateRow(target: target, theme: theme)

                if let cur = currentVideo {
                    Divider()
                    Button {
                        mirrorService.sendRemoteCommand(
                            targetDeviceId: target.deviceId,
                            action: .openVideo,
                            positionSec: cur.positionSec,
                            videoId: cur.videoId
                        )
                        ToastCenter.shared.show(L("remote.pushed_toast", target.deviceName))
                    } label: {
                        HStack(spacing: 6) {
                            EarIcon(.cast, size: 12)
                            Text(L("remote.push_current_video"))
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(theme.brand)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(theme.brandSoft)
                        )
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text(L("remote.idle"))
                    .font(.system(size: 12))
                    .foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
            }
        }
        .padding(14)
        .frame(width: 300)
        .background(theme.popover)
    }

    @ViewBuilder
    private func headerRow(target: RemotePlaybackState, theme: EarTheme) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                EarIcon(.smartphone, size: 13)
                    .foregroundStyle(theme.brand)
                Text(target.deviceName)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.foreground)
                    .lineLimit(1)
                Spacer()
                Text(Self.formatRate(target.rate))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.muted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(theme.well))
            }

            if targets.count > 1 {
                HStack(spacing: 4) {
                    ForEach(targets) { peer in
                        let selected = peer.deviceId == target.deviceId
                        Button {
                            selectedDeviceId = peer.deviceId
                        } label: {
                            Text(peer.deviceName)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(selected ? Color.white : theme.muted)
                                .lineLimit(1)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule().fill(selected ? theme.brand : theme.well)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func trackInfoRow(target: RemotePlaybackState, theme: EarTheme) -> some View {
        HStack(spacing: 8) {
            let displayTitle = (target.title?.isEmpty == false ? target.title : nil)
                ?? (target.videoId?.isEmpty == false ? target.videoId : nil)
                ?? L("remote.idle")
            Text(displayTitle)
                .font(.system(size: 12))
                .foregroundStyle(theme.foreground)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            let timeText: String = {
                if let dur = target.durationSec, dur > 0 {
                    return "\(target.formattedPosition) / \(NowPlayingPresence.formatTimestamp(dur))"
                }
                return target.formattedPosition
            }()
            Text(timeText)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(theme.muted)
        }
    }

    @ViewBuilder
    private func transportRow(target: RemotePlaybackState, theme: EarTheme) -> some View {
        HStack(spacing: 8) {
            Button {
                mirrorService.sendRemoteCommand(targetDeviceId: target.deviceId, action: .prevSentence)
            } label: {
                EarIcon(.skipBack, size: 13)
                    .foregroundStyle(theme.foreground)
                    .frame(width: 32, height: 28)
                    .background(RoundedRectangle(cornerRadius: 6).fill(theme.well))
            }
            .buttonStyle(.plain)
            .help(L("remote.prev_sentence"))

            Button {
                mirrorService.sendRemoteCommand(targetDeviceId: target.deviceId, action: .togglePlay)
            } label: {
                EarIcon(target.isPlaying ? .pause : .play, size: 14)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 28)
                    .background(RoundedRectangle(cornerRadius: 6).fill(theme.brand))
            }
            .buttonStyle(.plain)
            .help(L("remote.play_pause"))

            Button {
                mirrorService.sendRemoteCommand(targetDeviceId: target.deviceId, action: .nextSentence)
            } label: {
                EarIcon(.skipForward, size: 13)
                    .foregroundStyle(theme.foreground)
                    .frame(width: 32, height: 28)
                    .background(RoundedRectangle(cornerRadius: 6).fill(theme.well))
            }
            .buttonStyle(.plain)
            .help(L("remote.next_sentence"))

            Spacer()

            Button {
                mirrorService.sendRemoteCommand(targetDeviceId: target.deviceId, action: .toggleABLoop)
            } label: {
                HStack(spacing: 4) {
                    EarIcon(.repeat, size: 12)
                    Text(L("remote.ab_loop"))
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(target.abLoopActive ? theme.brand : theme.muted)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(target.abLoopActive ? theme.brandSoft : theme.well)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(target.abLoopActive ? theme.brand.opacity(0.45) : theme.line, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func rateRow(target: RemotePlaybackState, theme: EarTheme) -> some View {
        HStack(spacing: 6) {
            ForEach(Self.ratePresets, id: \.self) { preset in
                let active = abs(target.rate - preset) < 0.05
                Button {
                    mirrorService.sendRemoteCommand(
                        targetDeviceId: target.deviceId,
                        action: .setRate,
                        rate: preset
                    )
                } label: {
                    Text(Self.formatRate(preset))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(active ? theme.brand : theme.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(active ? theme.brandSoft : theme.well)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(active ? theme.brand.opacity(0.45) : theme.line, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private static func formatRate(_ rate: Double) -> String {
        if rate == floor(rate) {
            return "\(Int(rate))x"
        }
        return String(format: "%gx", rate)
    }
}
