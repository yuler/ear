import SwiftUI
import UIKit

/// Unified casting sheet supporting both DLNA (UPnP AVTransport TVs) and native Apple AirPlay.
struct CastDeviceSheetView: View {
    let dlnaController: DLNACastController
    let isAirPlayActive: Bool
    let airPlayDeviceName: String?
    let isCastingActive: Bool
    let castingDeviceName: String?
    let brandColor: Color
    let copy: AppCopy

    let onSelectDLNADevice: (DLNADevice) async throws -> Void
    let onEnableAirPlay: () -> Void
    let onStopCasting: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var manualHost: String = ""
    @State private var isConnectingId: String?
    @State private var isProbingManual = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if isCastingActive {
                    Section {
                        HStack(spacing: 12) {
                            Image(systemName: dlnaController.isCasting ? "tv.fill" : "airplayvideo")
                                .font(.title3)
                                .foregroundStyle(brandColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(copy.castingTo(castingDeviceName ?? "TV"))
                                    .font(.subheadline.weight(.semibold))
                                Text(dlnaController.isCasting ? "DLNA" : "AirPlay")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                onStopCasting()
                                dismiss()
                            } label: {
                                Text(copy.stopCasting)
                                    .font(.subheadline.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section {
                    if dlnaController.localNetworkPermissionDenied {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: "wifi.exclamationmark")
                                    .foregroundStyle(.orange)
                                Text(copy.castLocalNetworkDeniedTitle)
                                    .font(.subheadline.weight(.semibold))
                            }
                            Text(copy.castLocalNetworkDeniedBody)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button(copy.openSettings) {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.vertical, 4)
                    } else if dlnaController.devices.isEmpty && !dlnaController.isScanning {
                        Text(copy.castNoDLNADevices)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    ForEach(dlnaController.devices) { device in
                        let isActive = dlnaController.isCasting && dlnaController.activeDevice?.id == device.id
                        Button {
                            connectDLNA(device)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "tv")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(isActive ? brandColor : .primary)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(device.name)
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                    Text(device.host)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if isConnectingId == device.id {
                                    ProgressView()
                                } else if isActive {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(brandColor)
                                }
                            }
                        }
                        .disabled(isConnectingId != nil)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if device.isManual {
                                Button(role: .destructive) {
                                    dlnaController.removeRememberedDevice(device)
                                } label: {
                                    Label(copy.delete, systemImage: "trash")
                                }
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        TextField(copy.castManualIPPlaceholder, text: $manualHost)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.go)
                            .onSubmit {
                                probeAndConnectManual()
                            }

                        if isProbingManual {
                            ProgressView()
                        } else {
                            Button(copy.castAddAndConnect) {
                                probeAndConnectManual()
                            }
                            .buttonStyle(.bordered)
                            .disabled(manualHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                } header: {
                    HStack {
                        Text(copy.castDLNASection)
                        Spacer()
                        if dlnaController.isScanning {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Button(copy.castRescan) {
                                dlnaController.startScan()
                            }
                            .font(.caption.weight(.semibold))
                            .textCase(nil)
                        }
                    }
                } footer: {
                    if let errorMessage {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    } else {
                        Text(copy.castDLNAFooter)
                    }
                }

                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "airplayvideo")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(isAirPlayActive ? brandColor : .primary)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(copy.castAirPlayRowTitle)
                                .font(.body)
                            if isAirPlayActive, let airPlayDeviceName {
                                Text(airPlayDeviceName)
                                    .font(.caption)
                                    .foregroundStyle(brandColor)
                            } else {
                                Text(copy.castAirPlayRowSubtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        AirPlayRoutePickerButton(
                            brandColor: brandColor,
                            active: isAirPlayActive,
                            onWillBeginPresentingRoutes: onEnableAirPlay
                        )
                        .frame(width: 36, height: 36)
                    }
                } header: {
                    Text("AirPlay")
                }
            }
            .navigationTitle(copy.castTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(copy.done) {
                        dismiss()
                    }
                }
            }
            .onAppear {
                dlnaController.startScan()
            }
            .onDisappear {
                dlnaController.stopScan()
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func connectDLNA(_ device: DLNADevice) {
        errorMessage = nil
        isConnectingId = device.id
        Task {
            do {
                try await onSelectDLNADevice(device)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
            isConnectingId = nil
        }
    }

    private func probeAndConnectManual() {
        let trimmed = manualHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isProbingManual else { return }
        errorMessage = nil
        isProbingManual = true
        Task {
            do {
                let device = try await dlnaController.addDevice(from: trimmed)
                manualHost = ""
                try await onSelectDLNADevice(device)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
            isProbingManual = false
        }
    }
}
