import Darwin
import Foundation
import OSLog

enum DLNADiscoveryEvent: Sendable {
    case location(URL)
    case localNetworkPermissionDenied
}

/// Discovers DLNA MediaRenderer description URLs on the local Wi-Fi network.
/// Combines best-effort SSDP multicast with entitlement-free unicast SSDP (`:1900`) and
/// fast non-blocking TCP port probing across the local `/24` subnet so discovery works on
/// iOS TestFlight/App Store builds without `com.apple.developer.networking.multicast`.
enum DLNADiscovery {
    private static let logger = Logger(subsystem: "dev.yuler.ear", category: "dlna.discovery")

    static func discoverLocations() -> AsyncStream<DLNADiscoveryEvent> {
        AsyncStream { continuation in
            let task = Task.detached(priority: .utility) {
                let localIP = LocalMediaHTTPServer.localWiFiIPv4Address()
                let subnetHosts = localIP.map { DLNAProtocol.subnetHostIPs(for: $0) } ?? []

                await withTaskGroup(of: Void.self) { group in
                    group.addTask {
                        await runSSDPDiscovery(
                            localIP: localIP,
                            subnetHosts: subnetHosts,
                            continuation: continuation
                        )
                    }
                    if !subnetHosts.isEmpty {
                        group.addTask {
                            await runSubnetPortSweep(
                                subnetHosts: subnetHosts,
                                continuation: continuation
                            )
                        }
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    // MARK: - SSDP (Multicast + Unicast :1900)

    private static func runSSDPDiscovery(
        localIP: String?,
        subnetHosts: [String],
        continuation: AsyncStream<DLNADiscoveryEvent>.Continuation
    ) async {
        let sock = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard sock >= 0 else { return }
        defer { Darwin.close(sock) }

        var reuse: Int32 = 1
        setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var tv = timeval(tv_sec: 0, tv_usec: 250_000)
        setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var ttl: UInt8 = 2
        setsockopt(sock, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, socklen_t(MemoryLayout<UInt8>.size))

        var bindAddr = sockaddr_in()
        bindAddr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        bindAddr.sin_family = sa_family_t(AF_INET)
        bindAddr.sin_port = 0
        bindAddr.sin_addr.s_addr = INADDR_ANY.bigEndian
        _ = withUnsafePointer(to: &bindAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(sock, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        if let localIP {
            var ifAddr = in_addr()
            if inet_pton(AF_INET, localIP, &ifAddr) == 1 {
                setsockopt(sock, IPPROTO_IP, IP_MULTICAST_IF, &ifAddr, socklen_t(MemoryLayout<in_addr>.size))
            }
        }

        // 1. Best-effort SSDP multicast (works in Simulator or when multicast entitlement is enabled).
        var multicastSent = false
        for target in DLNAProtocol.ssdpSearchTargets {
            let packet = Array(DLNAProtocol.ssdpSearchPacket(st: target).utf8)
            if sendUDP(sock: sock, payload: packet, ip: "239.255.255.250", port: 1900) > 0 {
                multicastSent = true
            }
        }
        if !multicastSent {
            logger.info("SSDP multicast unavailable (errno=\(errno)); using unicast LAN discovery.")
        }

        // 2. Unicast UDP M-SEARCH sweep across the local /24 subnet (no multicast entitlement required).
        var unicastSentCount = 0
        var permissionDeniedCount = 0
        let unicastTargets = [
            DLNAProtocol.mediaRendererDeviceType,
            DLNAProtocol.avTransportServiceType,
        ]
        for target in unicastTargets {
            if Task.isCancelled { return }
            let packet = Array(DLNAProtocol.ssdpSearchPacket(st: target).utf8)
            for host in subnetHosts {
                if Task.isCancelled { return }
                let rc = sendUDP(sock: sock, payload: packet, ip: host, port: 1900)
                if rc > 0 {
                    unicastSentCount += 1
                } else {
                    let err = errno
                    if isLocalNetworkDeniedErrno(err) {
                        permissionDeniedCount += 1
                    }
                }
            }
        }

        if !subnetHosts.isEmpty && !multicastSent && unicastSentCount == 0 && permissionDeniedCount > 0 {
            logger.warning("Local network permission appears denied during DLNA unicast sweep.")
            continuation.yield(.localNetworkPermissionDenied)
            return
        }

        var seen = Set<String>()
        var buffer = [UInt8](repeating: 0, count: 4096)
        let deadline = Date().addingTimeInterval(2.6)
        while Date() < deadline && !Task.isCancelled {
            let n = recv(sock, &buffer, buffer.count, 0)
            if n > 0, let text = String(bytes: buffer[0..<n], encoding: .utf8),
               let loc = DLNAProtocol.parseSSDPLocation(from: text) {
                if seen.insert(loc.absoluteString).inserted {
                    continuation.yield(.location(loc))
                }
            } else if n < 0 && errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR {
                break
            }
        }
    }

    // MARK: - Fast Non-Blocking TCP Port Sweep

    private static func runSubnetPortSweep(
        subnetHosts: [String],
        continuation: AsyncStream<DLNADiscoveryEvent>.Continuation
    ) async {
        let ports = DLNAProtocol.commonProbePorts
        let batchSize = 48
        let timeoutMs: Int32 = 280

        for port in ports {
            if Task.isCancelled { return }
            let paths = DLNAProtocol.probePaths(forPort: port)
            guard !paths.isEmpty else { continue }

            var offset = 0
            while offset < subnetHosts.count {
                if Task.isCancelled { return }
                let end = min(offset + batchSize, subnetHosts.count)
                let batch = Array(subnetHosts[offset..<end])
                offset = end

                let result = probeTCPPortBatch(hosts: batch, port: UInt16(port), timeoutMs: timeoutMs)
                if result.permissionDeniedAll {
                    continuation.yield(.localNetworkPermissionDenied)
                    return
                }
                for host in result.openHosts {
                    for path in paths {
                        if let url = URL(string: "http://\(host):\(port)\(path)") {
                            continuation.yield(.location(url))
                        }
                    }
                }
            }
        }
    }

    private struct TCPBatchResult {
        var openHosts: [String] = []
        var permissionDeniedAll = false
    }

    private static func probeTCPPortBatch(
        hosts: [String],
        port: UInt16,
        timeoutMs: Int32
    ) -> TCPBatchResult {
        struct PendingProbe {
            let fd: Int32
            let host: String
        }

        var pending: [PendingProbe] = []
        pending.reserveCapacity(hosts.count)
        var openHosts: [String] = []
        var deniedCount = 0
        var attemptedCount = 0

        defer {
            for item in pending {
                Darwin.close(item.fd)
            }
        }

        for host in hosts {
            let fd = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
            guard fd >= 0 else { continue }

            let flags = fcntl(fd, F_GETFL, 0)
            if flags >= 0 {
                _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
            }
            var noSigPipe: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = port.bigEndian
            guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else {
                Darwin.close(fd)
                continue
            }

            attemptedCount += 1
            let rc = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            if rc == 0 {
                openHosts.append(host)
                Darwin.close(fd)
            } else if errno == EINPROGRESS {
                pending.append(PendingProbe(fd: fd, host: host))
            } else {
                if isLocalNetworkDeniedErrno(errno) {
                    deniedCount += 1
                }
                Darwin.close(fd)
            }
        }

        if pending.isEmpty {
            return TCPBatchResult(
                openHosts: openHosts,
                permissionDeniedAll: attemptedCount > 0 && openHosts.isEmpty && deniedCount == attemptedCount
            )
        }

        var pollFds = pending.map { pollfd(fd: $0.fd, events: Int16(POLLOUT), revents: 0) }
        let deadline = Date().addingTimeInterval(Double(timeoutMs) / 1000.0)
        var resolved = [Bool](repeating: false, count: pending.count)
        var remaining = pending.count

        while remaining > 0 {
            let leftMs = Int32(max(1, Int(deadline.timeIntervalSinceNow * 1000)))
            let ready = pollFds.withUnsafeMutableBufferPointer { buf in
                Darwin.poll(buf.baseAddress, nfds_t(buf.count), leftMs)
            }
            if ready <= 0 {
                break
            }

            for i in 0..<pollFds.count where !resolved[i] && pollFds[i].revents != 0 {
                resolved[i] = true
                remaining -= 1
                pollFds[i].fd = -1

                var soError: Int32 = 0
                var len = socklen_t(MemoryLayout<Int32>.size)
                if getsockopt(pending[i].fd, SOL_SOCKET, SO_ERROR, &soError, &len) == 0 && soError == 0 {
                    openHosts.append(pending[i].host)
                } else if isLocalNetworkDeniedErrno(soError) {
                    deniedCount += 1
                }
            }

            if Date() >= deadline {
                break
            }
        }

        return TCPBatchResult(
            openHosts: openHosts,
            permissionDeniedAll: attemptedCount > 0 && openHosts.isEmpty && deniedCount == attemptedCount
        )
    }

    // MARK: - Helpers

    private static func sendUDP(sock: Int32, payload: [UInt8], ip: String, port: UInt16) -> Int {
        var dest = sockaddr_in()
        dest.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        dest.sin_family = sa_family_t(AF_INET)
        dest.sin_port = port.bigEndian
        guard inet_pton(AF_INET, ip, &dest.sin_addr) == 1 else { return -1 }

        return withUnsafePointer(to: &dest) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                sendto(sock, payload, payload.count, 0, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
    }

    static func isLocalNetworkDeniedErrno(_ err: Int32) -> Bool {
        err == EHOSTUNREACH || err == EPERM || err == EACCES
    }
}
