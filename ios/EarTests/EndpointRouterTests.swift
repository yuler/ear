import Foundation
import XCTest
@testable import Ear

private actor AttemptRecorder {
    private var tried: [DeviceEndpoint] = []
    func append(_ endpoint: DeviceEndpoint) { tried.append(endpoint) }
    func snapshot() -> [DeviceEndpoint] { tried }
    func clear() { tried.removeAll() }
}

final class EndpointRouterTests: XCTestCase {
    func testOrderedCandidatesFollowPriorityAndDeduplicate() {
        let router = EndpointRouter()
        let manual = DeviceEndpoint(kind: .manual, scheme: "https", host: "ear.example.com", port: 443)
        let tailscale = DeviceEndpoint(kind: .tailscale, scheme: "http", host: "100.64.1.9", port: 32783)
        let lan = DeviceEndpoint(kind: .lan, scheme: "http", host: "192.168.1.42", port: 32783)
        let bonjourSameIP = DeviceEndpoint(kind: .bonjour, scheme: "http", host: "192.168.1.42", port: 32783)

        router.setManualEndpoints([manual])
        router.updateBonjourEndpoints([bonjourSameIP], forDeviceId: "hub-1")

        let ordered = router.orderedCandidates(
            forDeviceId: "hub-1",
            advertisedEndpoints: [tailscale, lan]
        )

        XCTAssertEqual(ordered.map(\.kind), [.bonjour, .tailscale, .manual])
        XCTAssertEqual(ordered.first?.host, "192.168.1.42")
    }

    func testFailoverRemembersLastWorkingAndBonjourPromotesLocal() async throws {
        let router = EndpointRouter()
        let lan = DeviceEndpoint(kind: .lan, scheme: "http", host: "192.168.1.42", port: 32783)
        let tailscale = DeviceEndpoint(kind: .tailscale, scheme: "http", host: "100.64.1.9", port: 32783)
        let bonjour = DeviceEndpoint(kind: .bonjour, scheme: "http", host: "192.168.1.42", port: 32783)
        let recorder = AttemptRecorder()

        // First call: LAN times out, Tailscale succeeds.
        let first = try await router.executeWithFailover(
            forDeviceId: "hub-1",
            advertisedEndpoints: [lan, tailscale]
        ) { ep in
            await recorder.append(ep)
            if ep.kind == .lan {
                throw MirrorAPIError.timeout
            }
            return "ok-ts"
        }

        XCTAssertEqual(first.value, "ok-ts")
        XCTAssertEqual(first.endpoint, tailscale)
        XCTAssertEqual(router.lastWorkingEndpoint(forDeviceId: "hub-1"), tailscale)
        let firstTried = await recorder.snapshot()
        XCTAssertEqual(firstTried.map(\.kind), [.lan, .tailscale])

        // Second call: remembers Tailscale and hits it first without waiting for LAN timeout.
        await recorder.clear()
        let second = try await router.executeWithFailover(
            forDeviceId: "hub-1",
            advertisedEndpoints: [lan, tailscale]
        ) { ep in
            await recorder.append(ep)
            return "ok-fast"
        }
        XCTAssertEqual(second.endpoint, tailscale)
        let secondTried = await recorder.snapshot()
        XCTAssertEqual(secondTried.map(\.kind), [.tailscale])

        // Fresh Bonjour discovery clears stale Tailscale preference and promotes Bonjour.
        router.updateBonjourEndpoints([bonjour], forDeviceId: "hub-1")
        let nextCandidates = router.orderedCandidates(
            forDeviceId: "hub-1",
            advertisedEndpoints: [lan, tailscale]
        )
        XCTAssertEqual(nextCandidates.first?.kind, .bonjour)
    }

    func testNonRetryableRevokedErrorDoesNotFailover() async {
        let router = EndpointRouter()
        let lan = DeviceEndpoint(kind: .lan, scheme: "http", host: "192.168.1.42", port: 32783)
        let tailscale = DeviceEndpoint(kind: .tailscale, scheme: "http", host: "100.64.1.9", port: 32783)
        let recorder = AttemptRecorder()

        do {
            _ = try await router.executeWithFailover(
                forDeviceId: "hub-1",
                advertisedEndpoints: [lan, tailscale]
            ) { ep -> String in
                await recorder.append(ep)
                throw MirrorAPIError.revoked
            }
            XCTFail("Expected revoked error")
        } catch let error as MirrorAPIError {
            XCTAssertEqual(error, .revoked)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        let tried = await recorder.snapshot()
        XCTAssertEqual(tried.count, 1)
        XCTAssertEqual(tried.first?.kind, .lan)
    }

    func testMonotonicRevocationAndMemberMerge() {
        let revLocal = [
            RevokedDevice(deviceId: "dev-old", revokedAt: 100, revokedBy: "hub-1", version: 1),
            RevokedDevice(deviceId: "dev-2", revokedAt: 200, revokedBy: "hub-1", version: 1)
        ]
        let revRemote = [
            RevokedDevice(deviceId: "dev-2", revokedAt: 250, revokedBy: "hub-2", version: 2),
            RevokedDevice(deviceId: "dev-3", revokedAt: 300, revokedBy: "hub-2", version: 1)
        ]

        let mergedRevs = GroupStateMerge.mergeRevocations(revLocal, revRemote)
        XCTAssertEqual(mergedRevs.map(\.deviceId), ["dev-old", "dev-2", "dev-3"])
        XCTAssertEqual(mergedRevs.first(where: { $0.deviceId == "dev-2" })?.version, 2)

        let lanEp = DeviceEndpoint(kind: .lan, host: "192.168.1.10", port: 32783)
        let tsEp = DeviceEndpoint(kind: .tailscale, host: "100.64.0.10", port: 32783)

        let localMembers = [
            GroupMember(id: "hub-1", name: "Studio Mac", role: .hub, endpoints: [lanEp], joinedAt: 10, lastSeenAt: 100, online: true),
            GroupMember(id: "dev-2", name: "Revoked iPad", role: .mobile, joinedAt: 20, lastSeenAt: 150, online: true)
        ]
        let remoteMembers = [
            GroupMember(id: "hub-1", name: "Studio Mac Pro", role: .hub, endpoints: [tsEp], joinedAt: 10, lastSeenAt: 200, online: true),
            GroupMember(id: "hub-2", name: "Office Mac", role: .hub, endpoints: [tsEp], joinedAt: 30, lastSeenAt: 210, online: true)
        ]

        let mergedMembers = GroupStateMerge.mergeMembers(localMembers, remoteMembers, revocations: mergedRevs)
        XCTAssertEqual(mergedMembers.map(\.id), ["hub-1", "hub-2"])
        XCTAssertEqual(mergedMembers.first?.name, "Studio Mac Pro")
        XCTAssertEqual(mergedMembers.first?.endpoints.map(\.kind), [.lan, .tailscale])
    }

    func testBonjourTXTRecordFiltering() {
        let valid: [String: String] = [
            "v": "2",
            "gid": "grp-1",
            "did": "hub-2",
            "role": "hub",
            "name": "Office Mac"
        ]
        let parsed = GroupBonjourBrowser.parseTXTRecord(valid, activeGroupId: "grp-1", selfDeviceId: "mob-1")
        XCTAssertEqual(
            parsed,
            BonjourPeerMeta(groupId: "grp-1", deviceId: "hub-2", role: .hub, name: "Office Mac")
        )

        // Wrong group, wrong version, or self device must be ignored.
        XCTAssertNil(GroupBonjourBrowser.parseTXTRecord(valid, activeGroupId: "grp-other", selfDeviceId: "mob-1"))
        XCTAssertNil(GroupBonjourBrowser.parseTXTRecord(valid, activeGroupId: "grp-1", selfDeviceId: "hub-2"))
        var v1 = valid
        v1["v"] = "1"
        XCTAssertNil(GroupBonjourBrowser.parseTXTRecord(v1, activeGroupId: "grp-1", selfDeviceId: "mob-1"))
    }
}
