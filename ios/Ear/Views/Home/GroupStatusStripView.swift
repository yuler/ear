import SwiftUI

struct GroupStatusStripView: View {
    let engine: MirrorEngine
    let group: GroupIdentity
    let theme: EarTheme
    let copy: AppCopy
    let onTap: () -> Void
    var onOpenRemote: (() -> Void)? = nil

    @State private var selectedPeerId: String?

    var body: some View {
        let routeKind = engine.activeGroupRouteKind
        let onlineCount = engine.onlineGroupMemberCount
        let totalCount = max(1, group.members.count)
        let hasOnlinePeer = !engine.onlineMacIds.isEmpty || !engine.onlinePeerIds.isEmpty
        let mobilePeers = engine.mobilePeers

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button(action: onTap) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(hasOnlinePeer ? Color.green : theme.amber)
                            .frame(width: 8, height: 8)

                        Text(group.groupName)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if let routeKind {
                            Text(copy.endpointKindBadge(routeKind))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(theme.brand)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(theme.brandSoft, in: Capsule())
                        }

                        Spacer(minLength: 4)

                        Text(copy.groupOnlineCount(online: onlineCount, total: totalCount))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()

                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                if let onOpenRemote, hasOnlinePeer || engine.remoteController.isConnected {
                    Button(action: onOpenRemote) {
                        HStack(spacing: 5) {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                                .font(.caption.weight(.semibold))
                            Text(copy.remoteControlAction)
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(theme.brand)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                        .background(theme.brandSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            if !mobilePeers.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(mobilePeers) { peer in
                            let peerOnline = engine.isMobilePeerOnline(peer.id)
                            let count = max(peer.inventory?.count ?? 0, engine.peerCatalogs[peer.id]?.count ?? 0)
                            Button {
                                selectedPeerId = peer.id
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(peerOnline ? Color.green : Color.secondary.opacity(0.4))
                                        .frame(width: 6, height: 6)
                                    Text(peer.name)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if count > 0 {
                                        Text("\(count)")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(theme.brand)
                                            .monospacedDigit()
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(theme.card, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .sheet(
            isPresented: Binding(
                get: { selectedPeerId != nil },
                set: { if !$0 { selectedPeerId = nil } }
            )
        ) {
            if let peerId = selectedPeerId {
                PeerDeviceLibraryView(
                    engine: engine,
                    peerId: peerId,
                    theme: theme,
                    copy: copy,
                    onToast: { _ in }
                )
            }
        }
    }
}
