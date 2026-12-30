import XCTest
@testable import Ear

final class RemoteControlTests: XCTestCase {
    func testRemoteEnvelopeCommandRoundTripAndFlatWireFormat() throws {
        let command = RemoteControlCommand(
            commandId: "cmd-1",
            fromDeviceId: "ios-1",
            fromDeviceName: "iPhone",
            targetDeviceId: "hub-1",
            action: .toggleABLoop,
            positionSec: 42.5,
            rate: 1.25,
            videoId: "vid-abc",
            sentAt: 1_700_000_000
        )
        let envelope = RemoteEnvelope.command(command)
        let data = try JSONEncoder().encode(envelope)
        let jsonObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )

        XCTAssertEqual(jsonObject["type"] as? String, "command")
        XCTAssertEqual(jsonObject["commandId"] as? String, "cmd-1")
        XCTAssertEqual(jsonObject["fromDeviceId"] as? String, "ios-1")
        XCTAssertEqual(jsonObject["fromDeviceName"] as? String, "iPhone")
        XCTAssertEqual(jsonObject["targetDeviceId"] as? String, "hub-1")
        XCTAssertEqual(jsonObject["action"] as? String, "toggleABLoop")
        XCTAssertEqual(jsonObject["videoId"] as? String, "vid-abc")
        XCTAssertNil(jsonObject["command"])

        let decoded = try JSONDecoder().decode(RemoteEnvelope.self, from: data)
        XCTAssertEqual(decoded, envelope)
    }

    func testRemoteEnvelopeStateSnapshotAckErrorRoundTrip() throws {
        let state = RemotePlaybackState(
            deviceId: "hub-1",
            deviceName: "Mac Studio",
            role: .hub,
            videoId: "vid-1",
            title: "Listening Lesson 1",
            isPlaying: true,
            positionSec: 120.5,
            durationSec: 360.0,
            rate: 1.25,
            sentenceIndex: 14,
            totalSentences: 80,
            abLoopActive: true,
            updatedAt: 1_700_000_123
        )

        let stateEnvelope = RemoteEnvelope.state(state)
        let stateData = try JSONEncoder().encode(stateEnvelope)
        let stateJson = try XCTUnwrap(JSONSerialization.jsonObject(with: stateData) as? [String: Any])
        XCTAssertEqual(stateJson["type"] as? String, "state")
        XCTAssertNotNil(stateJson["state"] as? [String: Any])
        let decodedState = try JSONDecoder().decode(RemoteEnvelope.self, from: stateData)
        XCTAssertEqual(decodedState, stateEnvelope)

        let snapshotEnvelope = RemoteEnvelope.stateSnapshot([state])
        let snapshotData = try JSONEncoder().encode(snapshotEnvelope)
        let snapshotJson = try XCTUnwrap(JSONSerialization.jsonObject(with: snapshotData) as? [String: Any])
        XCTAssertEqual(snapshotJson["type"] as? String, "state_snapshot")
        XCTAssertEqual((snapshotJson["states"] as? [[String: Any]])?.count, 1)
        let decodedSnapshot = try JSONDecoder().decode(RemoteEnvelope.self, from: snapshotData)
        XCTAssertEqual(decodedSnapshot, snapshotEnvelope)

        let ack = RemoteAck(
            commandId: "cmd-9",
            targetDeviceId: "hub-1",
            delivered: false,
            reason: "target_offline"
        )
        let ackEnvelope = RemoteEnvelope.ack(ack)
        let ackData = try JSONEncoder().encode(ackEnvelope)
        let ackJson = try XCTUnwrap(JSONSerialization.jsonObject(with: ackData) as? [String: Any])
        XCTAssertEqual(ackJson["type"] as? String, "ack")
        XCTAssertEqual(ackJson["commandId"] as? String, "cmd-9")
        XCTAssertEqual(ackJson["targetDeviceId"] as? String, "hub-1")
        XCTAssertEqual(ackJson["delivered"] as? Bool, false)
        XCTAssertEqual(ackJson["reason"] as? String, "target_offline")
        let decodedAck = try JSONDecoder().decode(RemoteEnvelope.self, from: ackData)
        XCTAssertEqual(decodedAck, ackEnvelope)

        let errorEnvelope = RemoteEnvelope.error("unauthorized")
        let errorData = try JSONEncoder().encode(errorEnvelope)
        let errorJson = try XCTUnwrap(JSONSerialization.jsonObject(with: errorData) as? [String: Any])
        XCTAssertEqual(errorJson["type"] as? String, "error")
        XCTAssertEqual(errorJson["message"] as? String, "unauthorized")
        let decodedError = try JSONDecoder().decode(RemoteEnvelope.self, from: errorData)
        XCTAssertEqual(decodedError, errorEnvelope)
    }

    @MainActor
    func testHandleIncomingTextUpdatesStatesAckAndFiltersCommandsForSelf() throws {
        let controller = GroupRemoteController(selfDeviceId: "ios-self", selfDeviceName: "My iPhone")
        var receivedCommands: [RemoteControlCommand] = []
        controller.onIncomingCommand = { cmd in
            receivedCommands.append(cmd)
        }

        let hubState = RemotePlaybackState(
            deviceId: "hub-1",
            deviceName: "MacBook Pro",
            role: .hub,
            videoId: "vid-1",
            title: "Episode 1",
            isPlaying: true,
            positionSec: 30,
            durationSec: 300,
            rate: 1.0,
            sentenceIndex: 3,
            totalSentences: 50,
            abLoopActive: false,
            updatedAt: 100
        )
        let snapshotText = try encodeToText(.stateSnapshot([hubState]))
        controller.handleIncomingText(snapshotText)
        XCTAssertEqual(controller.remoteStates.count, 1)
        XCTAssertEqual(controller.remoteStates.first?.deviceId, "hub-1")
        XCTAssertEqual(controller.remoteStates.first?.isPlaying, true)

        let updatedHubState = RemotePlaybackState(
            deviceId: "hub-1",
            deviceName: "MacBook Pro",
            role: .hub,
            videoId: "vid-1",
            title: "Episode 1",
            isPlaying: false,
            positionSec: 45,
            durationSec: 300,
            rate: 1.5,
            sentenceIndex: 5,
            totalSentences: 50,
            abLoopActive: true,
            updatedAt: 200
        )
        let stateText = try encodeToText(.state(updatedHubState))
        controller.handleIncomingText(stateText)
        XCTAssertEqual(controller.remoteStates.count, 1)
        XCTAssertEqual(controller.remoteStates.first?.isPlaying, false)
        XCTAssertEqual(controller.remoteStates.first?.rate, 1.5)
        XCTAssertEqual(controller.remoteStates.first?.abLoopActive, true)

        let ack = RemoteAck(commandId: "c-1", targetDeviceId: "hub-1", delivered: true, reason: nil)
        let ackText = try encodeToText(.ack(ack))
        controller.handleIncomingText(ackText)
        XCTAssertEqual(controller.lastAck, ack)

        let cmdForOther = RemoteControlCommand(
            commandId: "c-other",
            fromDeviceId: "hub-1",
            fromDeviceName: "MacBook Pro",
            targetDeviceId: "ipad-other",
            action: .pause,
            sentAt: 210
        )
        controller.handleIncomingText(try encodeToText(.command(cmdForOther)))
        XCTAssertTrue(receivedCommands.isEmpty)

        let cmdForSelf = RemoteControlCommand(
            commandId: "c-self",
            fromDeviceId: "hub-1",
            fromDeviceName: "MacBook Pro",
            targetDeviceId: "ios-self",
            action: .setRate,
            rate: 1.25,
            sentAt: 220
        )
        controller.handleIncomingText(try encodeToText(.command(cmdForSelf)))
        XCTAssertEqual(receivedCommands.count, 1)
        XCTAssertEqual(receivedCommands.first, cmdForSelf)
    }

    @MainActor
    func testBuildWebSocketRequestProducesSignedWSAndWSSRequests() throws {
        let auth = GroupAuthContext(
            groupId: "grp-test",
            deviceId: "ios-dev-1",
            groupSecret: "super-secret-key"
        )
        let timestamp: Int64 = 1_700_000_500
        let nonce = "0123456789abcdef0123456789abcdef"

        let expectedHeaders = GroupCrypto.signRequest(
            method: "GET",
            path: "/v2/remote/ws",
            body: Data(),
            groupId: auth.groupId,
            deviceId: auth.deviceId,
            groupSecret: auth.groupSecret,
            timestamp: timestamp,
            nonce: nonce
        )

        let httpEndpoint = DeviceEndpoint(kind: .lan, scheme: "http", host: "192.168.1.42", port: 8765)
        let wsRequest = try XCTUnwrap(
            GroupRemoteController.buildWebSocketRequest(
                endpoint: httpEndpoint,
                auth: auth,
                timestamp: timestamp,
                nonce: nonce
            )
        )
        XCTAssertEqual(wsRequest.url?.absoluteString, "ws://192.168.1.42:8765/v2/remote/ws")
        XCTAssertEqual(wsRequest.httpMethod, "GET")
        for (header, expectedValue) in expectedHeaders {
            XCTAssertEqual(wsRequest.value(forHTTPHeaderField: header), expectedValue)
        }

        let httpsEndpoint = DeviceEndpoint(kind: .manual, scheme: "https", host: "ear.example.com", port: 443)
        let wssRequest = try XCTUnwrap(
            GroupRemoteController.buildWebSocketRequest(
                endpoint: httpsEndpoint,
                auth: auth,
                timestamp: timestamp,
                nonce: nonce
            )
        )
        XCTAssertEqual(wssRequest.url?.absoluteString, "wss://ear.example.com:443/v2/remote/ws")
        XCTAssertEqual(wssRequest.httpMethod, "GET")
        for (header, expectedValue) in expectedHeaders {
            XCTAssertEqual(wssRequest.value(forHTTPHeaderField: header), expectedValue)
        }
    }

    private func encodeToText(_ envelope: RemoteEnvelope) throws -> String {
        let data = try JSONEncoder().encode(envelope)
        return try XCTUnwrap(String(data: data, encoding: .utf8))
    }
}
