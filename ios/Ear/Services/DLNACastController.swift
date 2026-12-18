import Darwin
import Foundation
import Observation
import OSLog

enum DLNACastError: LocalizedError {
    case deviceNotFound
    case invalidControlURL
    case soapFailed(Int)

    var errorDescription: String? {
        switch self {
        case .deviceNotFound: return "No DLNA TV found at that address."
        case .invalidControlURL: return "Invalid DLNA control URL."
        case .soapFailed(let code): return "TV returned HTTP \(code)."
        }
    }
}

/// Manages DLNA TV discovery, remembered devices, local HTTP streaming, and AVTransport playback control.
@MainActor
@Observable
final class DLNACastController {
    private static let logger = Logger(subsystem: "dev.yuler.ear", category: "dlna.cast")
    private static let rememberedKey = "ear.dlna.rememberedDevices.v1"

    private(set) var devices: [DLNADevice] = []
    private(set) var isScanning = false
    private(set) var localNetworkPermissionDenied = false
    private(set) var activeDevice: DLNADevice?
    private(set) var isCasting = false
    private(set) var isPlayingOnDevice = false
    var lastError: String?

    @ObservationIgnored var onPositionUpdate: ((Double, Double, Bool) -> Void)?
    @ObservationIgnored var onRemoteStopped: (() -> Void)?

    @ObservationIgnored private let httpServer = LocalMediaHTTPServer()
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var rememberedDevices: [DLNADevice] = []
    @ObservationIgnored private var discoveredDevices: [DLNADevice] = []
    @ObservationIgnored private var consecutiveStoppedPolls = 0

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 6
        self.session = URLSession(configuration: config)
        self.rememberedDevices = Self.loadRememberedDevices()
        rebuildDeviceList()
    }

    // MARK: - Discovery & Remembered Devices (see DLNADiscovery.swift)

    func startScan() {
        scanTask?.cancel()
        isScanning = true
        localNetworkPermissionDenied = false
        lastError = nil

        let remembered = rememberedDevices
        let session = self.session
        scanTask = Task { [weak self] in
            guard let self else { return }

            // Re-verify remembered devices concurrently so saved TVs stay fresh.
            let refreshTask = Task { [weak self] in
                guard let self else { return }
                for device in remembered {
                    if Task.isCancelled { break }
                    if let url = URL(string: device.locationURL),
                       let refreshed = await self.fetchDeviceDescription(from: url, isManual: device.isManual) {
                        self.localNetworkPermissionDenied = false
                        self.upsertRemembered(refreshed)
                    }
                }
            }

            var seenURLs = Set<String>()
            var sawPermissionDenied = false
            self.discoveredDevices = []

            await withTaskGroup(of: Void.self) { fetchGroup in
                let stream = DLNADiscovery.discoverLocations()
                for await event in stream {
                    if Task.isCancelled { break }
                    switch event {
                    case .localNetworkPermissionDenied:
                        sawPermissionDenied = true
                        if self.discoveredDevices.isEmpty {
                            self.localNetworkPermissionDenied = true
                        }
                    case .location(let url):
                        guard seenURLs.insert(url.absoluteString).inserted else { continue }
                        fetchGroup.addTask { [weak self] in
                            guard let dev = await Self.fetchDeviceDescriptionStatic(
                                from: url,
                                isManual: false,
                                session: session
                            ) else { return }
                            await MainActor.run {
                                guard let self, !Task.isCancelled else { return }
                                if !self.discoveredDevices.contains(where: { $0.id == dev.id }) {
                                    self.discoveredDevices.append(dev)
                                    self.localNetworkPermissionDenied = false
                                    self.rebuildDeviceList()
                                }
                            }
                        }
                    }
                }
            }

            await refreshTask.value
            guard !Task.isCancelled else { return }
            if self.discoveredDevices.isEmpty && sawPermissionDenied {
                self.localNetworkPermissionDenied = true
            }
            self.rebuildDeviceList()
            self.isScanning = false
        }
    }

    func stopScan() {
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
    }

    func addDevice(from rawInput: String) async throws -> DLNADevice {
        let candidates = DLNAProtocol.candidateProbeURLs(for: rawInput)
        guard !candidates.isEmpty else { throw DLNACastError.deviceNotFound }

        let matched: DLNADevice? = await withTaskGroup(of: DLNADevice?.self) { group in
            for url in candidates {
                group.addTask { [session] in
                    await Self.fetchDeviceDescriptionStatic(from: url, isManual: true, session: session)
                }
            }
            for await result in group {
                if let device = result {
                    group.cancelAll()
                    return device
                }
            }
            return nil
        }

        guard let device = matched else {
            throw DLNACastError.deviceNotFound
        }
        upsertRemembered(device)
        return device
    }

    func removeRememberedDevice(_ device: DLNADevice) {
        rememberedDevices.removeAll { $0.id == device.id }
        Self.saveRememberedDevices(rememberedDevices)
        rebuildDeviceList()
    }

    // MARK: - Casting Lifecycle

    func cast(fileURL: URL, title: String, startPositionSec: Double, to device: DLNADevice) async throws {
        stopPolling()
        lastError = nil

        let mediaURL = try await httpServer.start(serving: fileURL)
        let mime = LocalHTTPByteRange.mimeType(for: fileURL)
        let didl = DLNAProtocol.buildDIDLLite(title: title, mediaURL: mediaURL, mimeType: mime)

        let setURIBody =
            "<InstanceID>0</InstanceID>" +
            "<CurrentURI>\(DLNAProtocol.xmlEscape(mediaURL.absoluteString))</CurrentURI>" +
            "<CurrentURIMetaData>\(DLNAProtocol.xmlEscape(didl))</CurrentURIMetaData>"

        try await sendSOAP(to: device, action: "SetAVTransportURI", bodyXML: setURIBody)
        try await sendSOAP(to: device, action: "Play", bodyXML: "<InstanceID>0</InstanceID><Speed>1</Speed>")

        activeDevice = device
        isCasting = true
        isPlayingOnDevice = true
        consecutiveStoppedPolls = 0
        upsertRemembered(device)

        if startPositionSec >= 2.0 {
            // Give the TV a brief moment to initialize playback before seeking to resume position.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(900))
                guard let self, self.isCasting, self.activeDevice?.id == device.id else { return }
                await self.seek(to: startPositionSec)
            }
        }

        startPolling(device: device)
        Self.logger.info("DLNA casting started on \(device.name, privacy: .public) -> \(mediaURL.absoluteString, privacy: .public)")
    }

    func play() async {
        guard let device = activeDevice, isCasting else { return }
        do {
            try await sendSOAP(to: device, action: "Play", bodyXML: "<InstanceID>0</InstanceID><Speed>1</Speed>")
            isPlayingOnDevice = true
        } catch {
            Self.logger.error("DLNA Play failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func pause() async {
        guard let device = activeDevice, isCasting else { return }
        do {
            try await sendSOAP(to: device, action: "Pause", bodyXML: "<InstanceID>0</InstanceID>")
            isPlayingOnDevice = false
        } catch {
            Self.logger.error("DLNA Pause failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func seek(to seconds: Double) async {
        guard let device = activeDevice, isCasting else { return }
        let target = DLNAProtocol.formatDLNATime(seconds)
        let body = "<InstanceID>0</InstanceID><Unit>REL_TIME</Unit><Target>\(target)</Target>"
        do {
            try await sendSOAP(to: device, action: "Seek", bodyXML: body)
        } catch {
            Self.logger.error("DLNA Seek failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func stop() async {
        let device = activeDevice
        stopPolling()
        isCasting = false
        isPlayingOnDevice = false
        activeDevice = nil
        if let device {
            _ = try? await sendSOAP(to: device, action: "Stop", bodyXML: "<InstanceID>0</InstanceID>")
        }
        httpServer.stop()
    }

    func stopImmediate() {
        let device = activeDevice
        stopPolling()
        isCasting = false
        isPlayingOnDevice = false
        activeDevice = nil
        httpServer.stop()
        if let device {
            let session = self.session
            Task.detached {
                _ = try? await Self.sendSOAPStatic(to: device, action: "Stop", bodyXML: "<InstanceID>0</InstanceID>", session: session)
            }
        }
    }

    // MARK: - Polling & SOAP

    private func startPolling(device: DLNADevice) {
        stopPolling()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.isCasting, self.activeDevice?.id == device.id else {
                    break
                }
                await self.pollOnce(device: device)
            }
        }
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    private func pollOnce(device: DLNADevice) async {
        async let posXML = try? sendSOAP(to: device, action: "GetPositionInfo", bodyXML: "<InstanceID>0</InstanceID>")
        async let stateXML = try? sendSOAP(to: device, action: "GetTransportInfo", bodyXML: "<InstanceID>0</InstanceID>")

        let posResult = await posXML.flatMap(DLNAProtocol.parsePositionInfo)
        let state = await stateXML.flatMap(DLNAProtocol.parseTransportState)?.uppercased()

        if let state {
            if state == "PLAYING" || state == "TRANSITIONING" {
                isPlayingOnDevice = true
                consecutiveStoppedPolls = 0
            } else if state == "PAUSED_PLAYBACK" {
                isPlayingOnDevice = false
                consecutiveStoppedPolls = 0
            } else if state == "STOPPED" || state == "NO_MEDIA_PRESENT" {
                consecutiveStoppedPolls += 1
                // Require 3 consecutive STOPPED polls (after initial load) before assuming TV exited.
                if consecutiveStoppedPolls >= 3 {
                    isPlayingOnDevice = false
                    stopPolling()
                    isCasting = false
                    activeDevice = nil
                    httpServer.stop()
                    onRemoteStopped?()
                    return
                }
            }
        }

        if let posResult {
            onPositionUpdate?(posResult.positionSec, posResult.durationSec, isPlayingOnDevice)
        }
    }

    @discardableResult
    private func sendSOAP(to device: DLNADevice, action: String, bodyXML: String) async throws -> String {
        try await Self.sendSOAPStatic(to: device, action: action, bodyXML: bodyXML, session: session)
    }

    @discardableResult
    private nonisolated static func sendSOAPStatic(
        to device: DLNADevice,
        action: String,
        bodyXML: String,
        session: URLSession
    ) async throws -> String {
        guard let url = URL(string: device.controlURL) else {
            throw DLNACastError.invalidControlURL
        }
        let envelope = DLNAProtocol.buildSOAPEnvelope(action: action, bodyXML: bodyXML)
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        req.setValue("\"\(DLNAProtocol.avTransportServiceType)#\(action)\"", forHTTPHeaderField: "SOAPACTION")
        req.httpBody = Data(envelope.utf8)

        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw DLNACastError.soapFailed(http.statusCode)
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func fetchDeviceDescription(from url: URL, isManual: Bool) async -> DLNADevice? {
        await Self.fetchDeviceDescriptionStatic(from: url, isManual: isManual, session: session)
    }

    private nonisolated static func fetchDeviceDescriptionStatic(
        from url: URL,
        isManual: Bool,
        session: URLSession
    ) async -> DLNADevice? {
        var req = URLRequest(url: url)
        req.timeoutInterval = 2.5
        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let xml = String(data: data, encoding: .utf8) else {
            return nil
        }
        return DLNAProtocol.parseDeviceDescription(xml: xml, locationURL: url, isManual: isManual)
    }

    private func upsertRemembered(_ device: DLNADevice) {
        if let idx = rememberedDevices.firstIndex(where: { $0.id == device.id }) {
            rememberedDevices[idx] = device
        } else {
            rememberedDevices.insert(device, at: 0)
        }
        Self.saveRememberedDevices(rememberedDevices)
        rebuildDeviceList()
    }

    private func rebuildDeviceList() {
        var merged: [DLNADevice] = []
        for dev in discoveredDevices + rememberedDevices {
            if !merged.contains(where: { $0.id == dev.id }) {
                merged.append(dev)
            }
        }
        devices = merged
    }

    private static func loadRememberedDevices() -> [DLNADevice] {
        guard let data = UserDefaults.standard.data(forKey: rememberedKey),
              let decoded = try? JSONDecoder().decode([DLNADevice].self, from: data) else {
            return []
        }
        return decoded
    }

    private static func saveRememberedDevices(_ list: [DLNADevice]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: rememberedKey)
        }
    }
}
