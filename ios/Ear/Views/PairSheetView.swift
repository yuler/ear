import AVFoundation
import SwiftUI

enum PairSheetMode: Identifiable, Equatable {
    case scanner
    case manual
    case deepLink(PairPayload)
    case groupDeepLink(GroupJoinPayload)

    var id: String {
        switch self {
        case .scanner: return "scanner"
        case .manual: return "manual"
        case .deepLink(let p): return "deepLink-\(p.host)-\(p.port)-\(p.code)"
        case .groupDeepLink(let p): return "groupDeepLink-\(p.groupId ?? "")-\(p.code)"
        }
    }
}

enum PairConnectionResult: Equatable {
    case group(GroupIdentity)
    case mac(PairedMac)

    var displayName: String {
        switch self {
        case .group(let g): return g.groupName
        case .mac(let m): return m.name
        }
    }
}

struct PairSheetView: View {
    @Environment(\.dismiss) private var dismiss
    let engine: MirrorEngine
    let initialMode: PairSheetMode
    let onConnected: (PairConnectionResult) -> Void

    @State private var showingScanner: Bool = true
    @State private var cameraStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var addressInput: String = ""
    @State private var codeInput: String = ""
    @State private var linkInput: String = ""
    @State private var isPairing: Bool = false
    @State private var errorMessage: String?
    @State private var connectionResult: PairConnectionResult?

    private var copy: AppCopy { AppCopy(engine.settings.language) }

    var body: some View {
        NavigationStack {
            Group {
                if let connectionResult {
                    connectedSuccessView(connectionResult)
                } else if isPairing {
                    ProgressView(copy.groupJoiningBusy)
                        .controlSize(.large)
                } else if showingScanner {
                    scannerStage
                } else {
                    manualForm
                }
            }
            .navigationTitle(showingScanner ? copy.scannerTitle : copy.groupJoinTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy.cancel) { dismiss() }
                }
                if !showingScanner && connectionResult == nil && !isPairing {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showingScanner = true
                            errorMessage = nil
                        } label: {
                            Image(systemName: "qrcode.viewfinder")
                        }
                    }
                }
            }
            .task {
                switch initialMode {
                case .scanner:
                    showingScanner = true
                    await requestCameraIfNeeded()
                case .manual:
                    showingScanner = false
                case .deepLink(let payload):
                    showingScanner = false
                    await performLegacyPair(host: payload.host, port: payload.port, code: payload.code)
                case .groupDeepLink(let payload):
                    showingScanner = false
                    await performGroupJoin(payload: payload)
                }
            }
        }
    }

    @ViewBuilder
    private var scannerStage: some View {
        if cameraStatus == .authorized {
            ZStack {
                QRScannerView { raw in
                    handleScannedQR(raw)
                }
                .ignoresSafeArea(edges: .bottom)

                VStack {
                    Spacer()
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.white.opacity(0.9), lineWidth: 2.5)
                        .frame(width: 240, height: 240)
                        .background(.clear)

                    Text(copy.scannerHint)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                        .padding(.top, 20)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.red.opacity(0.85), in: Capsule())
                            .padding(.top, 12)
                    }

                    Spacer()

                    Button {
                        showingScanner = false
                    } label: {
                        Text(copy.manualPairBtn)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.black.opacity(0.65))
                    .padding(.bottom, 28)
                }
            }
        } else if cameraStatus == .denied || cameraStatus == .restricted {
            ContentUnavailableView {
                Label(copy.cameraDeniedTitle, systemImage: "camera.fill")
            } description: {
                Text(copy.cameraDeniedBody)
            } actions: {
                VStack(spacing: 12) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        Button(copy.openSettings) {
                            UIApplication.shared.open(url)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Button(copy.manualPairBtn) {
                        showingScanner = false
                    }
                    .buttonStyle(.bordered)
                }
            }
        } else {
            ProgressView()
                .task { await requestCameraIfNeeded() }
        }
    }

    private var manualForm: some View {
        Form {
            Section {
                TextField(copy.addressPlaceholder, text: $addressInput)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                TextField(copy.codePlaceholder, text: $codeInput)
                    .keyboardType(.numberPad)
                    .onChange(of: codeInput) { _, newVal in
                        let digits = newVal.filter(\.isNumber)
                        if digits != newVal || digits.count > 4 {
                            codeInput = String(digits.prefix(4))
                        }
                    }
            }

            Section {
                TextField(copy.groupPasteLinkPlaceholder, text: $linkInput)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button {
                    submitManualPair()
                } label: {
                    Text(copy.groupJoinButton)
                        .frame(maxWidth: .infinity)
                }
                .disabled(!canSubmitManual)
            }
        }
    }

    private func connectedSuccessView(_ result: PairConnectionResult) -> some View {
        let title: String
        switch result {
        case .group: title = copy.groupJoinedSuccess
        case .mac: title = copy.pairSuccess
        }
        return ContentUnavailableView {
            Label(title, systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } description: {
            Text(result.displayName)
        }
        .task {
            try? await Task.sleep(for: .seconds(0.9))
            onConnected(result)
            dismiss()
        }
    }

    private var canSubmitManual: Bool {
        if !linkInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return !addressInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && codeInput.count == 4
    }

    private func requestCameraIfNeeded() async {
        let current = AVCaptureDevice.authorizationStatus(for: .video)
        if current == .notDetermined {
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            cameraStatus = granted ? .authorized : .denied
        } else {
            cameraStatus = current
        }
    }

    private func handleScannedQR(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("ear://group/join?") {
            switch MirrorValidation.diagnoseGroupJoinUrl(trimmed) {
            case .valid(let payload):
                errorMessage = nil
                showingScanner = false
                Task { await performGroupJoin(payload: payload) }
            case .invalid(let reason):
                errorMessage = "\(copy.pairError(.httpError(status: 0, detail: nil))) (\(reason.rawValue))"
                showingScanner = false
                linkInput = raw
            }
            return
        }

        switch MirrorValidation.diagnosePairUrl(trimmed) {
        case .valid(let payload):
            errorMessage = nil
            showingScanner = false
            Task { await performLegacyPair(host: payload.host, port: payload.port, code: payload.code) }
        case .invalid(let reason):
            errorMessage = "\(copy.pairError(.httpError(status: 0, detail: nil))) (\(reason.rawValue))"
            showingScanner = false
            linkInput = raw
        }
    }

    private func submitManualPair() {
        errorMessage = nil
        let trimmedLink = linkInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedLink.isEmpty {
            if trimmedLink.lowercased().hasPrefix("ear://group/join?") {
                switch MirrorValidation.diagnoseGroupJoinUrl(trimmedLink) {
                case .valid(let payload):
                    Task { await performGroupJoin(payload: payload) }
                case .invalid(let reason):
                    errorMessage = "\(copy.pairError(.httpError(status: 0, detail: nil))) (\(reason.rawValue))"
                }
            } else {
                switch MirrorValidation.diagnosePairUrl(trimmedLink) {
                case .valid(let payload):
                    Task { await performLegacyPair(host: payload.host, port: payload.port, code: payload.code) }
                case .invalid(let reason):
                    errorMessage = "\(copy.pairError(.httpError(status: 0, detail: nil))) (\(reason.rawValue))"
                }
            }
            return
        }

        guard let endpoint = MirrorValidation.parseManualEndpoint(addressInput),
              codeInput.count == 4 else {
            errorMessage = copy.pairError(.invalidCode(attemptsRemaining: nil))
            return
        }
        let kind: EndpointKind = endpoint.scheme == "https" ? .manual : .lan
        let ep = DeviceEndpoint(kind: kind, scheme: endpoint.scheme, host: endpoint.host, port: endpoint.port)
        let payload = GroupJoinPayload(endpoints: [ep], code: codeInput)
        Task { await performGroupJoin(payload: payload, allowLegacyFallback: true) }
    }

    private func performGroupJoin(payload: GroupJoinPayload, allowLegacyFallback: Bool = false) async {
        isPairing = true
        errorMessage = nil
        defer { isPairing = false }
        do {
            let group = try await engine.joinGroup(payload: payload)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            connectionResult = .group(group)
        } catch MirrorAPIError.httpError(let status, _) where allowLegacyFallback && status == 404 {
            if let ep = payload.primaryEndpoint {
                do {
                    let mac = try await engine.pairWith(host: ep.host, port: ep.port, code: payload.code)
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    connectionResult = .mac(mac)
                    return
                } catch let apiError as MirrorAPIError {
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    errorMessage = copy.pairError(apiError)
                    return
                } catch {
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    errorMessage = error.localizedDescription
                    return
                }
            }
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            errorMessage = copy.pairError(.httpError(status: status, detail: nil))
        } catch let apiError as MirrorAPIError {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            errorMessage = copy.pairError(apiError)
        } catch {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            errorMessage = error.localizedDescription
        }
    }

    private func performLegacyPair(host: String, port: Int, code: String) async {
        isPairing = true
        errorMessage = nil
        defer { isPairing = false }
        do {
            let mac = try await engine.pairWith(host: host, port: port, code: code)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            connectionResult = .mac(mac)
        } catch let apiError as MirrorAPIError {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            errorMessage = copy.pairError(apiError)
        } catch {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            errorMessage = error.localizedDescription
        }
    }
}
