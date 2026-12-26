import Foundation

public final class EndpointRouter: @unchecked Sendable {
    private let lock = NSLock()
    private var bonjourEndpoints: [String: [DeviceEndpoint]] = [:]
    private var manualEndpoints: [DeviceEndpoint] = []
    private var lastWorking: [String: DeviceEndpoint] = [:]

    public init() {}

    public func updateBonjourEndpoints(_ endpoints: [DeviceEndpoint], forDeviceId deviceId: String) {
        lock.lock()
        defer { lock.unlock() }
        if endpoints.isEmpty {
            bonjourEndpoints.removeValue(forKey: deviceId)
        } else {
            bonjourEndpoints[deviceId] = endpoints
            if let current = lastWorking[deviceId],
               current.kind == .tailscale || current.kind == .manual {
                // Prefer freshly discovered local Bonjour route over slower WAN routes.
                lastWorking.removeValue(forKey: deviceId)
            }
        }
    }

    public func removeBonjourEndpoints(forDeviceId deviceId: String) {
        lock.lock()
        defer { lock.unlock() }
        bonjourEndpoints.removeValue(forKey: deviceId)
    }

    public func clearBonjourEndpoints() {
        lock.lock()
        defer { lock.unlock() }
        bonjourEndpoints.removeAll()
    }

    public func setManualEndpoints(_ endpoints: [DeviceEndpoint]) {
        lock.lock()
        defer { lock.unlock() }
        manualEndpoints = endpoints
    }

    public func lastWorkingEndpoint(forDeviceId deviceId: String) -> DeviceEndpoint? {
        lock.lock()
        defer { lock.unlock() }
        return lastWorking[deviceId]
    }

    public func recordSuccess(_ endpoint: DeviceEndpoint, forDeviceId deviceId: String) {
        lock.lock()
        defer { lock.unlock() }
        lastWorking[deviceId] = endpoint
    }

    public func recordFailure(_ endpoint: DeviceEndpoint, forDeviceId deviceId: String) {
        lock.lock()
        defer { lock.unlock() }
        if lastWorking[deviceId]?.routeKey == endpoint.routeKey {
            lastWorking.removeValue(forKey: deviceId)
        }
    }

    public func reset(forDeviceId deviceId: String) {
        lock.lock()
        defer { lock.unlock() }
        bonjourEndpoints.removeValue(forKey: deviceId)
        lastWorking.removeValue(forKey: deviceId)
    }

    public func orderedCandidates(
        forDeviceId deviceId: String,
        advertisedEndpoints: [DeviceEndpoint],
        extraEndpoints: [DeviceEndpoint] = []
    ) -> [DeviceEndpoint] {
        lock.lock()
        let bonjour = bonjourEndpoints[deviceId] ?? []
        let manual = manualEndpoints
        let preferred = lastWorking[deviceId]
        lock.unlock()

        var bestByKey: [String: (endpoint: DeviceEndpoint, order: Int)] = [:]
        let combined = bonjour + advertisedEndpoints + extraEndpoints + manual
        for (idx, ep) in combined.enumerated() {
            let key = ep.routeKey
            if let existing = bestByKey[key] {
                if ep.priorityRank < existing.endpoint.priorityRank {
                    bestByKey[key] = (ep, existing.order)
                }
            } else {
                bestByKey[key] = (ep, idx)
            }
        }

        var sorted = bestByKey.values
            .sorted { lhs, rhs in
                if lhs.endpoint.priorityRank != rhs.endpoint.priorityRank {
                    return lhs.endpoint.priorityRank < rhs.endpoint.priorityRank
                }
                return lhs.order < rhs.order
            }
            .map(\.endpoint)

        if let preferred,
           let idx = sorted.firstIndex(where: { $0.routeKey == preferred.routeKey }) {
            let promoted = sorted.remove(at: idx)
            sorted.insert(promoted, at: 0)
        }

        return sorted
    }

    public func executeWithFailover<T: Sendable>(
        forDeviceId deviceId: String,
        advertisedEndpoints: [DeviceEndpoint],
        extraEndpoints: [DeviceEndpoint] = [],
        operation: @Sendable (DeviceEndpoint) async throws -> T
    ) async throws -> (value: T, endpoint: DeviceEndpoint) {
        let candidates = orderedCandidates(
            forDeviceId: deviceId,
            advertisedEndpoints: advertisedEndpoints,
            extraEndpoints: extraEndpoints
        )
        guard !candidates.isEmpty else {
            throw MirrorAPIError.unreachable("No endpoints available for \(deviceId)")
        }

        var lastError: Error?
        for endpoint in candidates {
            try Task.checkCancellation()
            do {
                let value = try await operation(endpoint)
                recordSuccess(endpoint, forDeviceId: deviceId)
                return (value, endpoint)
            } catch is CancellationError {
                throw CancellationError()
            } catch let apiError as MirrorAPIError where !Self.isRetryableError(apiError) {
                throw apiError
            } catch {
                recordFailure(endpoint, forDeviceId: deviceId)
                lastError = error
            }
        }

        throw lastError ?? MirrorAPIError.unreachable("All endpoints failed for \(deviceId)")
    }

    public func executeAcrossEndpoints<T: Sendable>(
        _ endpoints: [DeviceEndpoint],
        operation: @Sendable (DeviceEndpoint) async throws -> T
    ) async throws -> (value: T, endpoint: DeviceEndpoint) {
        let deduped = GroupStateMerge.mergeEndpoints(endpoints, [])
        guard !deduped.isEmpty else {
            throw MirrorAPIError.unreachable("No endpoints provided")
        }

        var lastError: Error?
        for endpoint in deduped {
            try Task.checkCancellation()
            do {
                let value = try await operation(endpoint)
                return (value, endpoint)
            } catch is CancellationError {
                throw CancellationError()
            } catch let apiError as MirrorAPIError where !Self.isRetryableError(apiError) {
                throw apiError
            } catch {
                lastError = error
            }
        }

        throw lastError ?? MirrorAPIError.unreachable("All endpoints failed")
    }

    private static func isRetryableError(_ error: MirrorAPIError) -> Bool {
        switch error {
        case .timeout, .unreachable:
            return true
        case .invalidCode, .codeExpired, .pairLocked, .unpaired, .revoked,
             .representationChanged, .invalidRangeResponse, .httpError:
            return false
        }
    }
}
