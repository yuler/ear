import Foundation
import Observation
import UIKit

@MainActor
@Observable
public final class GroupRemoteController {
    public private(set) var isConnected: Bool = false
    public private(set) var connectedHubId: String?
    public private(set) var remoteStates: [RemotePlaybackState] = []
    public private(set) var lastAck: RemoteAck?
    public private(set) var lastError: String?

    public var selfDeviceId: String
    public var selfDeviceName: String
    public var onIncomingCommand: ((RemoteControlCommand) -> Void)?

    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private var webSocketTask: URLSessionWebSocketTask?
    @ObservationIgnored private var receiveTask: Task<Void, Never>?
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?
    @ObservationIgnored private var pingTask: Task<Void, Never>?
    @ObservationIgnored private var connectionGeneration: Int = 0
    @ObservationIgnored private var shouldMaintainConnection: Bool = false
    @ObservationIgnored private var candidateEndpoints: [DeviceEndpoint] = []
    @ObservationIgnored private var candidateIndex: Int = 0
    @ObservationIgnored private var activeAuth: GroupAuthContext?
    @ObservationIgnored private var activeHubId: String?
    @ObservationIgnored private var reconnectAttempt: Int = 0
    @ObservationIgnored private var lastPublishedState: RemotePlaybackState?

    private static let backoffSeconds: [UInt64] = [1, 2, 4, 8, 15]

    public init(
        selfDeviceId: String = "",
        selfDeviceName: String = UIDevice.current.name,
        session: URLSession? = nil
    ) {
        self.selfDeviceId = selfDeviceId
        self.selfDeviceName = selfDeviceName
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.waitsForConnectivity = false
            config.timeoutIntervalForRequest = 15
            self.session = URLSession(configuration: config)
        }
    }

    public static func buildWebSocketRequest(
        endpoint: DeviceEndpoint,
        auth: GroupAuthContext,
        timestamp: Int64? = nil,
        nonce: String? = nil
    ) -> URLRequest? {
        guard endpoint.baseURL != nil else { return nil }
        let wsScheme = endpoint.scheme.lowercased() == "https" ? "wss" : "ws"
        guard let url = URL(string: "\(wsScheme)://\(endpoint.host):\(endpoint.port)/v2/remote/ws") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        GroupCrypto.applySignature(
            to: &request,
            body: Data(),
            groupId: auth.groupId,
            deviceId: auth.deviceId,
            groupSecret: auth.groupSecret,
            timestamp: timestamp,
            nonce: nonce
        )
        return request
    }

    public func connect(
        endpoint: DeviceEndpoint,
        auth: GroupAuthContext,
        hubId: String? = nil,
        deviceName: String? = nil
    ) {
        connect(
            hubId: hubId ?? endpoint.routeKey,
            endpoints: [endpoint],
            auth: auth,
            deviceName: deviceName
        )
    }

    public func connect(
        hubId: String,
        endpoints: [DeviceEndpoint],
        auth: GroupAuthContext,
        deviceName: String? = nil
    ) {
        let validEndpoints = endpoints.filter { $0.baseURL != nil }
        guard !validEndpoints.isEmpty else {
            disconnect()
            return
        }
        self.selfDeviceId = auth.deviceId
        if let deviceName, !deviceName.isEmpty {
            self.selfDeviceName = deviceName
        }

        let sameTarget = shouldMaintainConnection
            && activeHubId == hubId
            && activeAuth == auth
            && candidateEndpoints.map(\.routeKey) == validEndpoints.map(\.routeKey)
        if sameTarget && (isConnected || webSocketTask != nil) {
            return
        }

        teardownSocketOnly()
        shouldMaintainConnection = true
        activeHubId = hubId
        activeAuth = auth
        candidateEndpoints = validEndpoints
        candidateIndex = 0
        reconnectAttempt = 0
        openCurrentCandidate()
    }

    public func disconnect() {
        shouldMaintainConnection = false
        activeAuth = nil
        activeHubId = nil
        candidateEndpoints = []
        candidateIndex = 0
        reconnectAttempt = 0
        teardownSocketOnly()
        isConnected = false
        connectedHubId = nil
        remoteStates = []
    }

    @discardableResult
    public func sendCommand(
        targetDeviceId: String,
        action: RemoteAction,
        positionSec: Double? = nil,
        rate: Double? = nil,
        videoId: String? = nil
    ) -> RemoteControlCommand? {
        let cmd = RemoteControlCommand(
            commandId: UUID().uuidString,
            fromDeviceId: selfDeviceId,
            fromDeviceName: selfDeviceName,
            targetDeviceId: targetDeviceId,
            action: action,
            positionSec: positionSec,
            rate: rate,
            videoId: videoId,
            sentAt: Int64(Date().timeIntervalSince1970)
        )
        sendEnvelope(.command(cmd))
        return cmd
    }

    public func publishLocalState(_ state: RemotePlaybackState) {
        lastPublishedState = state
        guard isConnected, webSocketTask != nil else { return }
        sendEnvelope(.state(state))
    }

    public func handleIncomingText(_ text: String) {
        guard let data = text.data(using: .utf8),
              let envelope = try? JSONDecoder().decode(RemoteEnvelope.self, from: data) else {
            return
        }
        switch envelope {
        case .stateSnapshot(let states):
            var deduped: [String: RemotePlaybackState] = [:]
            for state in states {
                deduped[state.deviceId] = state
            }
            remoteStates = deduped.values.sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt > rhs.updatedAt
                }
                return lhs.deviceId < rhs.deviceId
            }
        case .state(let state):
            var list = remoteStates.filter { $0.deviceId != state.deviceId }
            list.append(state)
            remoteStates = list.sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt > rhs.updatedAt
                }
                return lhs.deviceId < rhs.deviceId
            }
        case .ack(let ack):
            lastAck = ack
        case .command(let cmd):
            if !selfDeviceId.isEmpty && cmd.targetDeviceId == selfDeviceId {
                onIncomingCommand?(cmd)
            }
        case .error(let message):
            lastError = message
        }
    }

    // MARK: - Internal Socket Management

    private func openCurrentCandidate() {
        guard shouldMaintainConnection,
              let auth = activeAuth,
              !candidateEndpoints.isEmpty else {
            return
        }
        let endpoint = candidateEndpoints[candidateIndex % candidateEndpoints.count]
        guard let request = Self.buildWebSocketRequest(endpoint: endpoint, auth: auth) else {
            scheduleReconnect()
            return
        }

        connectionGeneration += 1
        let gen = connectionGeneration

        let task = session.webSocketTask(with: request)
        webSocketTask = task
        task.resume()

        startPingLoop(for: task, generation: gen)
        startReceiveLoop(for: task, generation: gen)
    }

    private func startReceiveLoop(for task: URLSessionWebSocketTask, generation: Int) {
        receiveTask?.cancel()
        receiveTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    let message = try await task.receive()
                    guard let self, self.connectionGeneration == generation else { return }
                    if !self.isConnected {
                        self.isConnected = true
                        self.connectedHubId = self.activeHubId
                        self.reconnectAttempt = 0
                        if let cachedState = self.lastPublishedState {
                            self.sendEnvelope(.state(cachedState))
                        }
                    }
                    switch message {
                    case .string(let text):
                        self.handleIncomingText(text)
                    case .data(let data):
                        if let text = String(data: data, encoding: .utf8) {
                            self.handleIncomingText(text)
                        }
                    @unknown default:
                        break
                    }
                } catch {
                    guard let self, self.connectionGeneration == generation else { return }
                    self.isConnected = false
                    self.connectedHubId = nil
                    self.webSocketTask = nil
                    self.pingTask?.cancel()
                    self.pingTask = nil
                    self.scheduleReconnect()
                    return
                }
            }
        }
    }

    private func startPingLoop(for task: URLSessionWebSocketTask, generation: Int) {
        pingTask?.cancel()
        pingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard let self, !Task.isCancelled, self.connectionGeneration == generation else { return }
                task.sendPing { [weak self] error in
                    Task { @MainActor [weak self] in
                        guard let self, self.connectionGeneration == generation else { return }
                        if error == nil && !self.isConnected {
                            self.isConnected = true
                            self.connectedHubId = self.activeHubId
                            self.reconnectAttempt = 0
                            if let cachedState = self.lastPublishedState {
                                self.sendEnvelope(.state(cachedState))
                            }
                        }
                    }
                }
            }
        }
    }

    private func scheduleReconnect() {
        guard shouldMaintainConnection else { return }
        reconnectTask?.cancel()
        if !candidateEndpoints.isEmpty {
            candidateIndex = (candidateIndex + 1) % candidateEndpoints.count
        }
        let delaySec = Self.backoffSeconds[min(reconnectAttempt, Self.backoffSeconds.count - 1)]
        reconnectAttempt += 1
        let gen = connectionGeneration
        reconnectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delaySec))
            guard let self, !Task.isCancelled, self.shouldMaintainConnection, self.connectionGeneration == gen else {
                return
            }
            self.openCurrentCandidate()
        }
    }

    private func sendEnvelope(_ envelope: RemoteEnvelope) {
        guard let task = webSocketTask,
              let data = try? JSONEncoder().encode(envelope),
              let text = String(data: data, encoding: .utf8) else {
            return
        }
        task.send(.string(text)) { _ in }
    }

    private func teardownSocketOnly() {
        connectionGeneration += 1
        reconnectTask?.cancel()
        reconnectTask = nil
        pingTask?.cancel()
        pingTask = nil
        receiveTask?.cancel()
        receiveTask = nil
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
    }
}
