import AppKit
import SwiftUI

/// LAN Sync / Ear Group settings pane aligned with Desktop `MirrorSettingsCard.tsx`.
struct MirrorSettingsTab: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var settings: AppSettings
    let mirrorService: MirrorService

    @State private var copiedURL = false
    @State private var manualEndpointDraft = ""
    @State private var showResetKeyConfirm = false

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                heroCard(theme: theme)

                if let error = mirrorService.errorMessage, !error.isEmpty {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(theme.danger)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.dangerSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                // Service power row
                settingsRow(
                    title: L("settings.mirror.service_toggle"),
                    subtitle: L("settings.mirror.service_subtitle"),
                    theme: theme
                ) {
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { mirrorService.isRunning || mirrorService.isStarting },
                            set: { enabled in
                                if enabled {
                                    mirrorService.start()
                                } else {
                                    mirrorService.stop()
                                }
                            }
                        )
                    )
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
                }

                // Autostart row
                settingsRow(
                    title: L("settings.mirror.autostart"),
                    subtitle: nil,
                    theme: theme
                ) {
                    Toggle("", isOn: $settings.mirrorEnabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .controlSize(.small)
                }

                if mirrorService.isRunning, let snap = mirrorService.snapshot {
                    endpointsSection(snap: snap, theme: theme)
                    membersSection(snap: snap, theme: theme)
                    securitySection(theme: theme)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .onAppear {
            manualEndpointDraft = mirrorService.snapshot?.manualEndpoint ?? ""
        }
        .onChange(of: mirrorService.snapshot?.manualEndpoint) { _, newValue in
            manualEndpointDraft = newValue ?? ""
        }
        .alert(
            L("settings.group.reset_key_confirm_title"),
            isPresented: $showResetKeyConfirm
        ) {
            Button(L("action.cancel"), role: .cancel) {}
            Button(L("settings.group.reset_key_confirm_action"), role: .destructive) {
                mirrorService.resetGroupKey()
            }
        } message: {
            Text(L("settings.group.reset_key_confirm_message"))
        }
    }

    private func heroCard(theme: EarTheme) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if mirrorService.isRunning, let snap = mirrorService.snapshot {
                HStack(spacing: 8) {
                    Text(snap.groupName ?? snap.serverName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.foreground)
                        .lineLimit(1)

                    if let shortId = snap.shortGroupId {
                        Text("#\(shortId)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(theme.muted)
                            .textSelection(.enabled)
                    }

                    Spacer(minLength: 4)

                    Text((snap.role ?? .hub) == .hub ? "Hub" : "Mobile")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.brand)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(theme.brandSoft, in: Capsule())

                    Text("key v\(snap.groupKeyVersion ?? 1)")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.muted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(theme.well, in: Capsule())
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                }
                .padding(.bottom, 2)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(theme.line).frame(height: 1)
                }
            }

            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(L("settings.mirror.title"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.foreground)

                        if mirrorService.isRunning, let snap = mirrorService.snapshot {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                let expiresSec = snap.codeExpiresAt > 10_000_000_000
                                    ? snap.codeExpiresAt / 1000
                                    : snap.codeExpiresAt
                                let remaining = max(0, Int(expiresSec) - Int(context.date.timeIntervalSince1970))
                                HStack(spacing: 6) {
                                    Text("\(L("settings.mirror.running")) · \(snap.code)")
                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(theme.brand)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(theme.brandSoft, in: Capsule())

                                    if remaining > 0 {
                                        Text(L("settings.mirror.code_expires", remaining))
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(theme.dim)
                                    }
                                }
                            }
                        } else if mirrorService.isStarting {
                            ProgressView().controlSize(.mini)
                        }
                    }

                    if mirrorService.snapshot?.pairLocked == true {
                        Text(L("settings.mirror.locked"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(theme.amber)
                    }

                    Text(L("settings.mirror.subtitle"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.muted)

                    if mirrorService.isRunning, let snap = mirrorService.snapshot {
                        Text(snap.lanAddress)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(theme.muted)
                            .textSelection(.enabled)

                        HStack(spacing: 6) {
                            Button {
                                mirrorService.refreshCode()
                            } label: {
                                Label(L("settings.mirror.refresh_code"), systemImage: "arrow.clockwise")
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(snap.pairUrl, forType: .string)
                                copiedURL = true
                                Task { @MainActor in
                                    try? await Task.sleep(for: .seconds(1.5))
                                    copiedURL = false
                                }
                            } label: {
                                Label(
                                    copiedURL ? L("studio.copied") : L("settings.mirror.copy_pair_url"),
                                    systemImage: copiedURL ? "checkmark" : "doc.on.doc"
                                )
                                .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.top, 2)
                    }
                }

                Spacer(minLength: 8)

                if mirrorService.isRunning, let qr = mirrorService.qrImage {
                    Image(nsImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 88, height: 88)
                        .padding(6)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(theme.line, lineWidth: 1)
                        )
                }
            }
        }
        .padding(14)
        .background(theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
    }

    private func endpointsSection(snap: MirrorServerSnapshot, theme: EarTheme) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("settings.group.endpoints"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.muted)
                .padding(.top, 2)

            ForEach(snap.effectiveEndpoints) { ep in
                HStack(spacing: 8) {
                    endpointKindPill(ep.kind, theme: theme)

                    Text(ep.urlString)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.foreground)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)

                    Spacer(minLength: 4)

                    if let label = ep.label, !label.isEmpty {
                        Text(label)
                            .font(.system(size: 10))
                            .foregroundStyle(theme.muted)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(theme.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
            }

            HStack(spacing: 6) {
                TextField(
                    L("settings.group.custom_endpoint_placeholder"),
                    text: $manualEndpointDraft
                )
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
                .onSubmit {
                    mirrorService.setManualEndpoint(manualEndpointDraft)
                }

                Button(L("settings.group.save")) {
                    mirrorService.setManualEndpoint(manualEndpointDraft)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                if let existing = snap.manualEndpoint, !existing.isEmpty {
                    Button(L("settings.group.clear")) {
                        manualEndpointDraft = ""
                        mirrorService.setManualEndpoint("")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private func endpointKindPill(_ kind: EndpointKind, theme: EarTheme) -> some View {
        let title: String
        let fg: Color
        let bg: Color
        switch kind {
        case .bonjour:
            title = "Bonjour"
            fg = theme.brand
            bg = theme.brandSoft
        case .tailscale:
            title = "Tailscale"
            fg = theme.ready
            bg = theme.readySoft
        case .manual:
            title = L("settings.group.endpoint.custom")
            fg = theme.amber
            bg = theme.amberSoft
        case .lan:
            title = "LAN"
            fg = theme.muted
            bg = theme.raised
        }
        return Text(title)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(bg, in: Capsule())
    }

    private func membersSection(snap: MirrorServerSnapshot, theme: EarTheme) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(L("settings.group.members")) (\(snap.devices.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.muted)

                Spacer()

                if let revoked = snap.revokedDeviceIds, !revoked.isEmpty {
                    Text(L("settings.group.revoked_count", revoked.count))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(theme.dim)
                }
            }
            .padding(.top, 2)

            if snap.devices.isEmpty {
                Text(L("settings.group.members_empty"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.muted)
                    .padding(.vertical, 2)
            } else {
                ForEach(snap.devices) { device in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(device.online ? theme.ready : theme.dim)
                            .frame(width: 7, height: 7)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(device.name)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(theme.foreground)

                                Text((device.role ?? .mobile) == .hub ? "Hub" : "Mobile")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle((device.role ?? .mobile) == .hub ? theme.brand : theme.muted)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(
                                        (device.role ?? .mobile) == .hub ? theme.brandSoft : theme.raised,
                                        in: Capsule()
                                    )
                            }
                            Text("\(device.syncedCount) / \(device.totalCount)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(theme.muted)
                        }

                        Spacer()

                        Button(L("settings.group.revoke_device"), role: .destructive) {
                            mirrorService.removeDevice(id: device.id)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(theme.well, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                }
            }
        }
    }

    private func securitySection(theme: EarTheme) -> some View {
        settingsRow(
            title: L("settings.group.reset_key"),
            subtitle: L("settings.group.reset_key_subtitle"),
            theme: theme
        ) {
            Button(L("settings.group.reset_key_action"), role: .destructive) {
                showResetKeyConfirm = true
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func settingsRow<Control: View>(
        title: String,
        subtitle: String?,
        theme: EarTheme,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.foreground)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.muted)
                }
            }
            Spacer(minLength: 8)
            control()
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.line).frame(height: 1)
        }
    }
}
