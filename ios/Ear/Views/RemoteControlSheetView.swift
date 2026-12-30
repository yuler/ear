import SwiftUI
import UIKit

struct RemoteControlSheetView: View {
    let engine: MirrorEngine
    let playerSession: PlayerSession
    let initialDeviceId: String?
    let theme: EarTheme
    let copy: AppCopy
    let onToast: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedDeviceId: String?

    private static let speedPresets: [Double] = [0.75, 1.0, 1.25, 1.5]

    private struct RemoteDeviceOption: Identifiable, Equatable {
        let id: String
        let name: String
        let role: DeviceRole
        let state: RemotePlaybackState?
    }

    private var deviceOptions: [RemoteDeviceOption] {
        var byId: [String: RemoteDeviceOption] = [:]
        for member in engine.controllableRemoteDevices {
            byId[member.id] = RemoteDeviceOption(
                id: member.id,
                name: member.name,
                role: member.role,
                state: nil
            )
        }
        for state in engine.remotePlaybackStates {
            byId[state.deviceId] = RemoteDeviceOption(
                id: state.deviceId,
                name: state.deviceName.isEmpty ? (byId[state.deviceId]?.name ?? state.deviceId) : state.deviceName,
                role: state.role,
                state: state
            )
        }
        return byId.values.sorted { lhs, rhs in
            let lPlaying = lhs.state?.isPlaying == true ? 0 : (lhs.state?.videoId != nil ? 1 : 2)
            let rPlaying = rhs.state?.isPlaying == true ? 0 : (rhs.state?.videoId != nil ? 1 : 2)
            if lPlaying != rPlaying { return lPlaying < rPlaying }
            if lhs.role != rhs.role { return lhs.role == .hub }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private var activeDevice: RemoteDeviceOption? {
        if let selectedDeviceId,
           let matched = deviceOptions.first(where: { $0.id == selectedDeviceId }) {
            return matched
        }
        return deviceOptions.first
    }

    var body: some View {
        NavigationStack {
            Group {
                if deviceOptions.isEmpty {
                    ContentUnavailableView(
                        copy.remoteNoDevices,
                        systemImage: "antenna.radiowaves.left.and.right"
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(theme.groupedGround)
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            deviceSwitcherSection
                            if let device = activeDevice {
                                nowPlayingCard(for: device)
                                transportControlsCard(for: device)
                                if let localVideoId = playerSession.videoId {
                                    pushLocalVideoCard(videoId: localVideoId, to: device)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                    }
                    .background(theme.groupedGround)
                }
            }
            .navigationTitle(copy.remoteControlTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    connectionPill
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(copy.done) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                engine.refreshRemoteControlConnection()
                if selectedDeviceId == nil {
                    selectedDeviceId = initialDeviceId ?? deviceOptions.first?.id
                }
            }
        }
    }

    private var connectionPill: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(engine.remoteController.isConnected ? Color.green : theme.amber)
                .frame(width: 7, height: 7)
            Text(
                engine.remoteController.isConnected
                    ? copy.remoteStatusConnected
                    : copy.remoteStatusReconnecting
            )
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
        }
    }

    private var deviceSwitcherSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(copy.remoteDevicesSection)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 2)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(deviceOptions) { device in
                        let isSelected = device.id == activeDevice?.id
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            selectedDeviceId = device.id
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: deviceSymbol(role: device.role, name: device.name))
                                    .font(.caption.weight(.semibold))
                                Text(device.name)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Circle()
                                    .fill(statusDotColor(for: device.state))
                                    .frame(width: 7, height: 7)
                            }
                            .foregroundStyle(isSelected ? .white : .primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                isSelected ? theme.brand : theme.card,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().stroke(
                                    isSelected ? Color.clear : theme.line,
                                    lineWidth: 0.75
                                )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func nowPlayingCard(for device: RemoteDeviceOption) -> some View {
        let state = device.state
        let hasMedia = state?.videoId != nil
        return VStack(alignment: .leading, spacing: 12) {
            if let state, hasMedia {
                HStack(spacing: 6) {
                    Text(state.isPlaying ? copy.remotePlayingBadge : copy.remotePausedBadge)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(state.isPlaying ? theme.brand : theme.amber)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            state.isPlaying ? theme.brandSoft : theme.amberSoft,
                            in: Capsule()
                        )

                    Text(formatRate(state.rate))
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(theme.well, in: Capsule())

                    if state.abLoopActive {
                        Label(copy.remoteABLoop, systemImage: "repeat")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(theme.brand)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(theme.brandSoft, in: Capsule())
                    }

                    Spacer(minLength: 4)

                    if let idx = state.sentenceIndex, let total = state.totalSentences, total > 0 {
                        Text("\(idx + 1) / \(total)")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                Text((state.title?.isEmpty == false ? state.title : state.videoId) ?? "")
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                VStack(spacing: 6) {
                    if let duration = state.durationSec, duration > 0 {
                        let fraction = min(1, max(0, state.positionSec / duration))
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(theme.well)
                                    .frame(height: 5)
                                Capsule()
                                    .fill(theme.brand)
                                    .frame(width: max(5, geo.size.width * fraction), height: 5)
                            }
                        }
                        .frame(height: 5)
                    }

                    HStack {
                        Text(StudyStateMerge.formatPlaybackPosition(state.positionSec))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let duration = state.durationSec, duration > 0 {
                            Text(StudyStateMerge.formatPlaybackPosition(duration))
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            } else {
                HStack(spacing: 12) {
                    Image(systemName: deviceSymbol(role: device.role, name: device.name))
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(width: 40, height: 40)
                        .background(theme.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text(copy.remoteIdleOnDevice(device.name))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(16)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func transportControlsCard(for device: RemoteDeviceOption) -> some View {
        let state = device.state
        let isPlaying = state?.isPlaying == true
        let currentRate = state?.rate ?? 1.0
        let abLoopActive = state?.abLoopActive == true

        return VStack(spacing: 16) {
            HStack(spacing: 28) {
                Button {
                    triggerHaptic(.light)
                    engine.sendRemoteCommand(targetDeviceId: device.id, action: .prevSentence)
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 52, height: 52)
                        .background(theme.well, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copy.remotePrevSentence)

                Button {
                    triggerHaptic(.medium)
                    engine.sendRemoteCommand(targetDeviceId: device.id, action: .togglePlay)
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 68, height: 68)
                        .background(theme.brand, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copy.remotePlayPause)

                Button {
                    triggerHaptic(.light)
                    engine.sendRemoteCommand(targetDeviceId: device.id, action: .nextSentence)
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 52, height: 52)
                        .background(theme.well, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copy.remoteNextSentence)
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 8) {
                ForEach(Self.speedPresets, id: \.self) { speed in
                    let selected = abs(currentRate - speed) < 0.03
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        engine.sendRemoteCommand(
                            targetDeviceId: device.id,
                            action: .setRate,
                            rate: speed
                        )
                    } label: {
                        Text(formatRate(speed))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(selected ? .white : .primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                selected ? theme.brand : theme.well,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                engine.sendRemoteCommand(targetDeviceId: device.id, action: .toggleABLoop)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "repeat")
                        .font(.subheadline.weight(.semibold))
                    Text(copy.remoteABLoop)
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(abLoopActive ? .white : .primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    abLoopActive ? theme.brand : theme.well,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func pushLocalVideoCard(videoId: String, to device: RemoteDeviceOption) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(playerSession.activeTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(StudyStateMerge.formatPlaybackPosition(playerSession.currentTimeSec))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                triggerHaptic(.medium)
                let pos = max(0, playerSession.currentTimeSec)
                engine.pushVideoToDevice(
                    videoId: videoId,
                    positionSec: pos,
                    targetDeviceId: device.id
                )
                if playerSession.isPlaying {
                    playerSession.pausePlayback()
                }
                onToast(copy.remotePushedToast(device.name))
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "paperplane.fill")
                        .font(.caption.weight(.semibold))
                    Text(copy.remotePushToDevice(device.name))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.brand, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func deviceSymbol(role: DeviceRole, name: String) -> String {
        let lower = name.lowercased()
        if role == .hub {
            if lower.contains("imac") || lower.contains("studio") || lower.contains("mini") {
                return "desktopcomputer"
            }
            return "laptopcomputer"
        }
        if lower.contains("ipad") { return "ipad" }
        return "iphone"
    }

    private func statusDotColor(for state: RemotePlaybackState?) -> Color {
        guard let state else { return Color.secondary.opacity(0.45) }
        if state.isPlaying { return Color.green }
        if state.videoId != nil { return theme.amber }
        return Color.secondary.opacity(0.45)
    }

    private func formatRate(_ rate: Double) -> String {
        if rate == floor(rate) {
            return "\(Int(rate))x"
        }
        let rounded = (rate * 100).rounded() / 100
        if rounded * 10 == floor(rounded * 10) {
            return String(format: "%.1fx", rounded)
        }
        return String(format: "%.2fx", rounded)
    }

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}
