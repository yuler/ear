import AVKit
import SwiftUI

/// Native macOS AirPlay route picker with delegate callback to re-enable external playback.
struct MacAirPlayRoutePickerView: NSViewRepresentable {
    let player: AVPlayer
    var onWillBeginPresentingRoutes: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(onWillBeginPresentingRoutes: onWillBeginPresentingRoutes)
    }

    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.player = player
        picker.isRoutePickerButtonBordered = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateNSView(_ nsView: AVRoutePickerView, context: Context) {
        context.coordinator.onWillBeginPresentingRoutes = onWillBeginPresentingRoutes
        if nsView.player !== player {
            nsView.player = player
        }
    }

    final class Coordinator: NSObject, AVRoutePickerViewDelegate {
        var onWillBeginPresentingRoutes: (() -> Void)?

        init(onWillBeginPresentingRoutes: (() -> Void)?) {
            self.onWillBeginPresentingRoutes = onWillBeginPresentingRoutes
        }

        func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
            onWillBeginPresentingRoutes?()
        }
    }
}

/// Unified macOS casting popover supporting both DLNA smart TVs and native Apple AirPlay.
struct CastPopoverView: View {
    let controller: PlayerController
    let brandColor: Color
    let onDismiss: () -> Void

    @State private var manualHost = ""
    @State private var connectingId: String?
    @State private var isProbingManual = false
    @State private var errorMessage: String?

    var body: some View {
        let dlna = controller.dlnaController

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(String(localized: "cast.title"))
                    .font(.headline)
                Spacer()
                if dlna.isScanning {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Button {
                        dlna.startScan()
                    } label: {
                        Label(String(localized: "cast.rescan"), systemImage: "arrow.clockwise")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.borderless)
                }
            }

            if controller.isCastingActive {
                HStack(spacing: 10) {
                    Image(systemName: dlna.isCasting ? "tv.fill" : "airplayvideo")
                        .foregroundStyle(brandColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(String(format: String(localized: "cast.casting_to"), controller.castingDeviceName ?? "TV"))
                            .font(.callout.weight(.semibold))
                            .lineLimit(1)
                        Text(dlna.isCasting ? "DLNA" : "AirPlay")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(role: .destructive) {
                        controller.stopCasting()
                        onDismiss()
                    } label: {
                        Text(String(localized: "cast.stop"))
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(8)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "cast.dlna_section"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                if dlna.devices.isEmpty && !dlna.isScanning {
                    Text(String(localized: "cast.no_dlna_devices"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                } else {
                    ForEach(dlna.devices) { device in
                        let isActive = dlna.isCasting && dlna.activeDevice?.id == device.id
                        HStack(spacing: 8) {
                            Button {
                                connect(device)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "tv")
                                        .foregroundStyle(isActive ? brandColor : .primary)
                                        .frame(width: 18)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(device.name)
                                            .font(.callout)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(device.host)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if connectingId == device.id {
                                        ProgressView().controlSize(.small)
                                    } else if isActive {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(brandColor)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(connectingId != nil)

                            if device.isManual {
                                Button {
                                    dlna.removeRememberedDevice(device)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 6)
                        .background(
                            isActive ? brandColor.opacity(0.10) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                    }
                }

                HStack(spacing: 6) {
                    TextField(String(localized: "cast.manual_ip_placeholder"), text: $manualHost)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .onSubmit {
                            probeManual()
                        }

                    if isProbingManual {
                        ProgressView().controlSize(.small)
                    } else {
                        Button(String(localized: "cast.connect")) {
                            probeManual()
                        }
                        .controlSize(.small)
                        .disabled(manualHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(.top, 2)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption2)
                        .foregroundStyle(.red)
                }
            }

            Divider()

            HStack(spacing: 8) {
                Image(systemName: "airplayvideo")
                    .foregroundStyle(controller.isExternalPlaybackActive ? brandColor : .primary)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "cast.airplay_title"))
                        .font(.callout)
                    Text(String(localized: "cast.airplay_subtitle"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                MacAirPlayRoutePickerView(
                    player: controller.player,
                    onWillBeginPresentingRoutes: {
                        controller.enableAirPlayExternalPlayback()
                    }
                )
                .frame(width: 26, height: 24)
            }
        }
        .padding(14)
        .frame(width: 320)
        .onAppear {
            dlna.startScan()
        }
        .onDisappear {
            dlna.stopScan()
        }
    }

    private func connect(_ device: DLNADevice) {
        errorMessage = nil
        connectingId = device.id
        Task {
            do {
                try await controller.castToDLNA(device)
                onDismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            connectingId = nil
        }
    }

    private func probeManual() {
        let trimmed = manualHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isProbingManual else { return }
        errorMessage = nil
        isProbingManual = true
        Task {
            do {
                let device = try await controller.dlnaController.addDevice(from: trimmed)
                manualHost = ""
                try await controller.castToDLNA(device)
                onDismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isProbingManual = false
        }
    }
}
