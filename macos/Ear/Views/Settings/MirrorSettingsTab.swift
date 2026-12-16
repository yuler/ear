import AppKit
import SwiftUI

/// iOS LAN Mirror settings tab: start/stop `ear serve`, QR code, 4-digit pairing code, and paired devices.
struct MirrorSettingsTab: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var settings: AppSettings
    let mirrorService: MirrorService

    @State private var copiedURL = false

    var body: some View {
        let theme = EarTheme(colorScheme: colorScheme)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Header & Toggle
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(localized: "settings.mirror.title"))
                            .font(.headline)
                        Text(String(localized: "settings.mirror.subtitle"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { mirrorService.isRunning || mirrorService.isStarting },
                            set: { enabled in
                                settings.mirrorEnabled = enabled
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
                }

                Toggle(String(localized: "settings.mirror.autostart"), isOn: $settings.mirrorEnabled)
                    .font(.callout)

                if let error = mirrorService.errorMessage, !error.isEmpty {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(theme.danger)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.dangerSoft, in: RoundedRectangle(cornerRadius: 8))
                }

                if mirrorService.isStarting && mirrorService.snapshot == nil {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(String(localized: "settings.mirror.starting"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }

                if mirrorService.isRunning, let snap = mirrorService.snapshot {
                    Divider()

                    HStack(alignment: .top, spacing: 20) {
                        // QR Code
                        Group {
                            if let qr = mirrorService.qrImage {
                                Image(nsImage: qr)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 136, height: 136)
                                    .padding(8)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                            } else {
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(theme.well)
                                    .frame(width: 152, height: 152)
                            }
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(String(localized: "settings.mirror.pair_code"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(snap.code)
                                    .font(.system(size: 28, weight: .bold, design: .monospaced))
                                    .tracking(4)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(String(localized: "settings.mirror.lan_address"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(snap.lanAddress)
                                    .font(.callout.monospaced())
                                    .textSelection(.enabled)
                            }

                            HStack(spacing: 8) {
                                Button {
                                    mirrorService.refreshCode()
                                } label: {
                                    Label(String(localized: "settings.mirror.refresh_code"), systemImage: "arrow.clockwise")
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
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }

                    if !snap.devices.isEmpty {
                        Divider()
                        Text(String(localized: "settings.mirror.paired_devices"))
                            .font(.subheadline.weight(.semibold))

                        VStack(spacing: 8) {
                            ForEach(snap.devices) { device in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(device.name)
                                                .font(.callout.weight(.medium))
                                            Circle()
                                                .fill(device.online ? theme.ready : theme.dim)
                                                .frame(width: 7, height: 7)
                                        }
                                        Text("\(device.syncedCount) / \(device.totalCount)")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button(String(localized: "settings.mirror.remove_device"), role: .destructive) {
                                        mirrorService.removeDevice(id: device.id)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                                .padding(10)
                                .background(theme.well, in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }
}
