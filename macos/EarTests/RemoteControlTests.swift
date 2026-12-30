import Foundation
import XCTest
@testable import Ear

final class RemoteControlTests: XCTestCase {
    func testRemoteActionRawValuesMatchWireContract() throws {
        XCTAssertEqual(RemoteAction.play.rawValue, "play")
        XCTAssertEqual(RemoteAction.pause.rawValue, "pause")
        XCTAssertEqual(RemoteAction.togglePlay.rawValue, "togglePlay")
        XCTAssertEqual(RemoteAction.seek.rawValue, "seek")
        XCTAssertEqual(RemoteAction.nextSentence.rawValue, "nextSentence")
        XCTAssertEqual(RemoteAction.prevSentence.rawValue, "prevSentence")
        XCTAssertEqual(RemoteAction.setRate.rawValue, "setRate")
        XCTAssertEqual(RemoteAction.toggleABLoop.rawValue, "toggleABLoop")
        XCTAssertEqual(RemoteAction.openVideo.rawValue, "openVideo")

        let data = try JSONEncoder().encode(RemoteAction.toggleABLoop)
        XCTAssertEqual(String(data: data, encoding: .utf8), #""toggleABLoop""#)
    }

    func testRemoteControlCommandAndStateJSONRoundTrip() throws {
        let cmd = RemoteControlCommand(
            commandId: "cmd-99",
            fromDeviceId: "hub-1",
            fromDeviceName: "Home Mac",
            targetDeviceId: "ios-1",
            action: .toggleABLoop,
            positionSec: 42.5,
            rate: 1.25,
            videoId: "dQw4w9WgXcQ",
            sentAt: 1735240500
        )
        let cmdData = try JSONEncoder().encode(cmd)
        let decodedCmd = try JSONDecoder().decode(RemoteControlCommand.self, from: cmdData)
        XCTAssertEqual(decodedCmd, cmd)

        let state = RemotePlaybackState(
            deviceId: "ios-1",
            deviceName: "Yule's iPhone",
            role: .mobile,
            videoId: "dQw4w9WgXcQ",
            title: "Listening Lesson",
            isPlaying: true,
            positionSec: 88.2,
            durationSec: 320.0,
            rate: 1.25,
            sentenceIndex: 4,
            totalSentences: 30,
            abLoopActive: true,
            updatedAt: 1735240510
        )
        let stateData = try JSONEncoder().encode(state)
        let decodedState = try JSONDecoder().decode(RemotePlaybackState.self, from: stateData)
        XCTAssertEqual(decodedState, state)
        XCTAssertEqual(decodedState.formattedPosition, "1:28")
    }

    @MainActor
    func testParseServeEventLineRemoteCommandAndStates() {
        let cmdLine = """
        {"v":1,"type":"remote_command","command":{"commandId":"cmd-1","fromDeviceId":"ios-1","fromDeviceName":"iPhone","targetDeviceId":"hub-1","action":"toggleABLoop","sentAt":1735240600}}
        """
        let cmdEvent = MirrorService.parseServeEventLine(cmdLine)
        guard case .remoteCommand(let cmd) = cmdEvent else {
            return XCTFail("Expected .remoteCommand event")
        }
        XCTAssertEqual(cmd.commandId, "cmd-1")
        XCTAssertEqual(cmd.action, .toggleABLoop)
        XCTAssertEqual(cmd.targetDeviceId, "hub-1")

        let statesLine = """
        {"v":1,"type":"remote_states","states":[{"deviceId":"ios-1","deviceName":"iPhone","role":"mobile","videoId":"vid1","title":"Demo","isPlaying":true,"positionSec":61.0,"durationSec":180.0,"rate":1.5,"sentenceIndex":3,"totalSentences":15,"abLoopActive":true,"updatedAt":1735240605}]}
        """
        let statesEvent = MirrorService.parseServeEventLine(statesLine)
        guard case .remoteStates(let states) = statesEvent else {
            return XCTFail("Expected .remoteStates event")
        }
        XCTAssertEqual(states.count, 1)
        XCTAssertEqual(states[0].deviceId, "ios-1")
        XCTAssertEqual(states[0].rate, 1.5)
        XCTAssertTrue(states[0].abLoopActive)
    }

    @MainActor
    func testEncodeSendRemoteCommandAndPublishRemoteState() throws {
        let cmd = RemoteControlCommand(
            commandId: "cmd-send-1",
            fromDeviceId: "hub-1",
            fromDeviceName: "Mac",
            targetDeviceId: "ios-1",
            action: .setRate,
            rate: 1.25,
            sentAt: 1735240700
        )
        let cmdLine = try XCTUnwrap(MirrorService.encodeSendRemoteCommand(cmd))
        let cmdObj = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(cmdLine.utf8)) as? [String: Any]
        )
        XCTAssertEqual(cmdObj["cmd"] as? String, "send_remote_command")
        let inner = try XCTUnwrap(cmdObj["command"] as? [String: Any])
        XCTAssertEqual(inner["action"] as? String, "setRate")
        XCTAssertEqual(inner["rate"] as? Double, 1.25)

        let state = RemotePlaybackState(
            deviceId: "hub-1",
            deviceName: "Mac",
            role: .hub,
            videoId: "vid-1",
            title: "Lesson",
            isPlaying: false,
            positionSec: 12.0,
            durationSec: 100.0,
            rate: 1.0,
            sentenceIndex: 1,
            totalSentences: 10,
            abLoopActive: true,
            updatedAt: 1735240710
        )
        let stateLine = try XCTUnwrap(MirrorService.encodePublishRemoteState(state))
        let stateObj = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(stateLine.utf8)) as? [String: Any]
        )
        XCTAssertEqual(stateObj["cmd"] as? String, "publish_remote_state")
        let stateInner = try XCTUnwrap(stateObj["state"] as? [String: Any])
        XCTAssertEqual(stateInner["abLoopActive"] as? Bool, true)

        let clearLine = try XCTUnwrap(MirrorService.encodePublishRemoteState(nil))
        let clearObj = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(clearLine.utf8)) as? [String: Any]
        )
        XCTAssertEqual(clearObj["cmd"] as? String, "publish_remote_state")
        XCTAssertTrue(clearObj["state"] is NSNull)
    }

    @MainActor
    func testPlayerControllerApplyRemoteCommandAndMakeState() {
        let controller = PlayerController()
        controller.applyRemoteCommand(
            RemoteControlCommand(
                fromDeviceId: "ios-1",
                fromDeviceName: "iPhone",
                targetDeviceId: "hub-1",
                action: .setRate,
                rate: 3.5
            )
        )
        XCTAssertEqual(controller.rate, .x2_0)

        controller.applyRemoteCommand(
            RemoteControlCommand(
                fromDeviceId: "ios-1",
                fromDeviceName: "iPhone",
                targetDeviceId: "hub-1",
                action: .setRate,
                rate: 0.1
            )
        )
        XCTAssertEqual(controller.rate, .x0_5)

        XCTAssertFalse(controller.loopSentence)
        controller.applyRemoteCommand(
            RemoteControlCommand(
                fromDeviceId: "ios-1",
                fromDeviceName: "iPhone",
                targetDeviceId: "hub-1",
                action: .toggleABLoop
            )
        )
        XCTAssertTrue(controller.loopSentence)

        let snap = controller.makeRemotePlaybackState(deviceId: "hub-1", deviceName: "Mac")
        XCTAssertEqual(snap.deviceId, "hub-1")
        XCTAssertEqual(snap.role, .hub)
        XCTAssertEqual(snap.rate, 0.5)
        XCTAssertTrue(snap.abLoopActive)
    }
}
