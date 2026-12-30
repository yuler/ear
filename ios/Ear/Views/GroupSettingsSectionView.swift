import SwiftUI

struct GroupSettingsSectionView: View {
    @Bindable var engine: MirrorEngine
    let group: GroupIdentity
    let theme: EarTheme
    let copy: AppCopy
    let onPairNew: () -> Void
    let onToast: (String) -> Void

    @State private var customEndpointInput = ""
    @State private var customEndpointError: String?
    @State private var revokeTarget: GroupMember?
    @State private var leaveConfirmPresented = false
    @State private var inviteSheetPresented = false
    @State private var selectedPeerId: String?

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(group.groupName)
                        .font(.headline)
                    Spacer(minLength: 8)
                    Text(copy.groupOnlineCount(online: engine.onlineGroupMemberCount, total: max(1, group.members.count)))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.ready)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(theme.readySoft, in: Capsule())
                        .monospacedDigit()
                }
                Text("\(copy.groupIdLabel): \(group.groupId)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospaced()
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.vertical, 2)

            ForEach(group.members) { member in
                memberRow(member)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    TextField(copy.groupCustomEndpointPlaceholder, text: $customEndpointInput)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.subheadline)
                    Button(copy.groupAddEndpoint) {
                        addCustomEndpoint()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(customEndpointInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let customEndpointError {
                    Text(customEndpointError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            ForEach(group.manualEndpoints, id: \.routeKey) { endpoint in
                HStack(spacing: 8) {
                    badgePill(copy.endpointKindBadge(.manual), color: theme.brand, background: theme.brandSoft)
                    Text(endpoint.routeKey)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospaced()
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    Button(role: .destructive) {
                        engine.removeManualEndpoint(endpoint)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                inviteSheetPresented = true
            } label: {
                Label(copy.groupInviteAction, systemImage: "qrcode")
                    .foregroundStyle(theme.brand)
            }

            Button {
                onPairNew()
            } label: {
                Label(copy.groupJoinNew, systemImage: "qrcode.viewfinder")
                    .foregroundStyle(theme.brand)
            }

            Button(role: .destructive) {
                leaveConfirmPresented = true
            } label: {
                Label(copy.groupLeaveAction, systemImage: "rectangle.portrait.and.arrow.right")
            }
        } header: {
            Text(copy.groupSection)
        } footer: {
            Text(copy.groupMembersFooter)
        }
        .alert(
            copy.groupRevokeAlertTitle,
            isPresented: Binding(
                get: { revokeTarget != nil },
                set: { if !$0 { revokeTarget = nil } }
            ),
            presenting: revokeTarget
        ) { target in
            Button(copy.cancel, role: .cancel) {}
            Button(copy.groupRevokeAction, role: .destructive) {
                Task {
                    do {
                        try await engine.revokeDevice(deviceId: target.id)
                        onToast(copy.toastDeviceRevoked(target.name))
                    } catch {
                        onToast(error.localizedDescription)
                    }
                }
            }
        } message: { target in
            Text(copy.groupRevokeAlertMessage(target.name))
        }
        .alert(copy.groupLeaveAlertTitle, isPresented: $leaveConfirmPresented) {
            Button(copy.cancel, role: .cancel) {}
            Button(copy.groupLeaveAction, role: .destructive) {
                engine.leaveGroup(notifyRevoked: false)
            }
        } message: {
            Text(copy.groupLeaveAlertMessage(group.groupName))
        }
        .sheet(isPresented: $inviteSheetPresented) {
            GroupInviteSheetView(
                engine: engine,
                group: group,
                theme: theme,
                copy: copy
            )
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
                    onToast: onToast
                )
            }
        }
    }

    private func memberRow(_ member: GroupMember) -> some View {
        let isSelf = member.id == group.selfDeviceId
        let isMobilePeer = member.role == .mobile && !isSelf
        let isOnline = isSelf || (member.role == .hub ? engine.onlineMacIds.contains(member.id) : engine.isMobilePeerOnline(member.id))
        let activeEp = engine.activeEndpointByMacId[member.id] ?? member.endpoints.first
        let counts = member.role == .hub ? engine.macSyncCounts(for: member.id) : nil
        let peerCount = isMobilePeer ? max(member.inventory?.count ?? 0, engine.peerCatalogs[member.id]?.count ?? 0) : 0

        return HStack(spacing: 10) {
            Circle()
                .fill(isOnline ? Color.green : Color.secondary.opacity(0.4))
                .frame(width: 8, height: 8)

            Group {
                if isMobilePeer {
                    Button {
                        selectedPeerId = member.id
                    } label: {
                        memberInfoColumn(
                            member: member,
                            isSelf: isSelf,
                            isOnline: isOnline,
                            activeEp: activeEp,
                            counts: counts,
                            peerVideoCount: peerCount
                        )
                    }
                    .buttonStyle(.plain)
                } else {
                    memberInfoColumn(
                        member: member,
                        isSelf: isSelf,
                        isOnline: isOnline,
                        activeEp: activeEp,
                        counts: counts,
                        peerVideoCount: nil
                    )
                }
            }

            Spacer(minLength: 8)

            if isMobilePeer {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }

            if !isSelf {
                Button(copy.groupRevokeAction, role: .destructive) {
                    revokeTarget = member
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .controlSize(.small)
            }
        }
    }

    private func memberInfoColumn(
        member: GroupMember,
        isSelf: Bool,
        isOnline: Bool,
        activeEp: DeviceEndpoint?,
        counts: (done: Int, total: Int)?,
        peerVideoCount: Int?
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(member.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                badgePill(
                    copy.groupRoleBadge(member.role),
                    color: member.role == .hub ? theme.brand : theme.ready,
                    background: member.role == .hub ? theme.brandSoft : theme.readySoft
                )
                if isSelf {
                    Text(copy.groupThisDevice)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 6) {
                if let activeEp {
                    badgePill(
                        copy.endpointKindBadge(activeEp.kind),
                        color: .secondary,
                        background: theme.well
                    )
                }
                if let counts {
                    Text("\(isOnline ? copy.onlineBadge : copy.offlineBadge) · \(counts.done)/\(counts.total)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else if let peerVideoCount {
                    Text("\(isOnline ? copy.onlineBadge : copy.offlineBadge) · \(copy.peerLibrarySnapshotCount(peerVideoCount))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else {
                    Text(isOnline ? copy.onlineBadge : copy.offlineBadge)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(Rectangle())
    }

    private func badgePill(_ text: String, color: Color, background: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(background, in: Capsule())
    }

    private func addCustomEndpoint() {
        customEndpointError = nil
        guard let ep = MirrorValidation.parseManualEndpoint(customEndpointInput) else {
            customEndpointError = copy.groupCustomEndpointInvalid
            return
        }
        engine.addManualEndpoint(ep)
        customEndpointInput = ""
    }
}
