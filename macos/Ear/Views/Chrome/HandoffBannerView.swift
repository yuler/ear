import SwiftUI

/// Compact top banner shown when another paired device in the group is actively studying a video.
struct HandoffBannerView: View {
    @Environment(\.colorScheme) private var colorScheme
    let mirrorService: MirrorService
    let hasLocalEntry: (String) -> Bool
    let onContinue: (NowPlayingPresence) -> Void
    var currentVideo: (videoId: String, title: String, positionSec: Double?)? = nil

    @State private var dismissedKeys: Set<String> = []
    @State private var showRemotePopover = false

    private var sessions: [NowPlayingPresence] {
        mirrorService.snapshot?.remoteActiveSessions ?? []
    }

    private var visibleSession: NowPlayingPresence? {
        if let active = sessions.first(where: { !dismissedKeys.contains(Self.dismissKey(for: $0)) }) {
            return active
        }
        if let peer = mirrorService.remotePeerStates.first(where: { state in
            let vid = state.videoId ?? ""
            return !vid.isEmpty && !dismissedKeys.contains("\(state.deviceId):\(vid)")
        }) {
            return NowPlayingPresence(
                deviceId: peer.deviceId,
                deviceName: peer.deviceName,
                role: peer.role,
                videoId: peer.videoId ?? "",
                title: peer.title ?? "",
                positionSec: peer.positionSec,
                durationSec: peer.durationSec ?? 0,
                isPlaying: peer.isPlaying,
                updatedAt: peer.updatedAt
            )
        }
        return nil
    }

    private var hasRemoteTargets: Bool {
        !mirrorService.remotePeerStates.isEmpty || !sessions.isEmpty
    }

    private static func dismissKey(for session: NowPlayingPresence) -> String {
        "\(session.deviceId):\(session.videoId)"
    }

    var body: some View {
        if let session = visibleSession {
            let theme = EarTheme(colorScheme: colorScheme)
            let available = hasLocalEntry(session.videoId)
            let statusText = session.isPlaying
                ? L("handoff.playing_on", session.deviceName)
                : L("handoff.paused_on", session.deviceName)

            HStack(spacing: 10) {
                EarIcon(.smartphone, size: 14)
                    .foregroundStyle(theme.brand)

                Text(statusText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.brand)
                    .lineLimit(1)

                Text("·")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.muted)

                Text(session.title.isEmpty ? session.videoId : session.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.foreground)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(session.formattedPosition)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(theme.muted)

                Spacer(minLength: 8)

                if hasRemoteTargets {
                    Button {
                        showRemotePopover.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            EarIcon(.sliders, size: 11)
                            Text(L("remote.control"))
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(showRemotePopover ? Color.white : theme.brand)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule(style: .continuous)
                                .fill(showRemotePopover ? theme.brand : theme.surface)
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(theme.brand.opacity(0.35), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showRemotePopover, arrowEdge: .bottom) {
                        RemoteControlPopoverView(
                            mirrorService: mirrorService,
                            initialDeviceId: session.deviceId,
                            currentVideo: currentVideo
                        )
                    }
                }

                Button {
                    onContinue(session)
                } label: {
                    Text(L("handoff.continue_here"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(available ? Color.white : theme.muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule(style: .continuous)
                                .fill(available ? theme.brand : theme.well)
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(available ? Color.clear : theme.line, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    dismissedKeys.insert(Self.dismissKey(for: session))
                } label: {
                    EarIcon(.x, size: 12)
                        .foregroundStyle(theme.muted)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(L("action.dismiss"))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background(theme.brandSoft.opacity(0.85))
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.brand.opacity(0.28)).frame(height: 1)
            }
        }
    }
}

/// Compact dismissible bar inside `VideoDetailView` when progress was restored from another device.
struct SyncedProgressBannerView: View {
    @Environment(\.colorScheme) private var colorScheme
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)
        HStack(spacing: 8) {
            EarIcon(.smartphone, size: 12)
                .foregroundStyle(theme.brand)

            Text(message)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.foreground)
                .lineLimit(1)

            Spacer(minLength: 4)

            Button(action: onDismiss) {
                EarIcon(.x, size: 11)
                    .foregroundStyle(theme.muted)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help(L("action.dismiss"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(theme.brandSoft.opacity(0.85))
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.brand.opacity(0.25)).frame(height: 1)
        }
    }
}
