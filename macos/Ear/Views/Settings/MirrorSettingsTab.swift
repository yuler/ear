import AppKit
import SwiftUI

/// LAN Sync (Ear Mirror) settings pane aligned with `09-desktop` 04b.
struct MirrorSettingsTab: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var settings: AppSettings
    let mirrorService: MirrorService

    @State private var copiedURL = false

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Hero Mirror status + QR card
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text(String(localized: "settings.mirror.title"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(theme.foreground)

                            if mirrorService.isRunning, let snap = mirrorService.snapshot {
                                TimelineView(.periodic(from: .now, by: 1)) { context in
                                    let remaining = max(0, Int(snap.codeExpiresAt / 1000) - Int(context.date.timeIntervalSince1970))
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

                        Text(String(localized: "settings.mirror.subtitle"))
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
                                    Label(String(localized: "settings.mirror.refresh_code"), systemImage: "arrow.clockwise")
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
                                        copiedURL
                                            ? String(localized: "studio.copied")
                                            : String(localized: "settings.mirror.copy_pair_url"),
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
                .padding(14)
                .background(theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))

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
                    title: String(localized: "settings.mirror.service_toggle"),
                    subtitle: String(localized: "settings.mirror.service_subtitle"),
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
                    title: String(localized: "settings.mirror.autostart"),
                    subtitle: nil,
                    theme: theme
                ) {
                    Toggle("", isOn: $settings.mirrorEnabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .controlSize(.small)
                }

                // Paired devices list
                if let snap = mirrorService.snapshot, !snap.devices.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(String(localized: "settings.mirror.paired_devices"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(theme.muted)
                            .padding(.top, 4)

                        ForEach(snap.devices) { device in
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(device.online ? theme.ready : theme.dim)
                                    .frame(width: 7, height: 7)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(device.name)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(theme.foreground)
                                    Text("\(device.syncedCount) / \(device.totalCount)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(theme.muted)
                                }

                                Spacer()

                                Button(String(localized: "settings.mirror.remove_device"), role: .destructive) {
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
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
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
