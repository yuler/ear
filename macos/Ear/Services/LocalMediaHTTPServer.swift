import Darwin
import Foundation
import Network
import os
import OSLog

/// Parsed inclusive HTTP byte range (`bytes=start-end`).
public struct LocalHTTPByteRange: Equatable, Sendable {
    public let start: Int64
    public let end: Int64
    public let isPartial: Bool

    public var length: Int64 { max(0, end - start + 1) }

    public static func parse(rangeHeader: String?, fileSize: Int64) -> LocalHTTPByteRange? {
        guard fileSize > 0 else { return nil }
        guard let raw = rangeHeader?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.lowercased().hasPrefix("bytes=") else {
            return LocalHTTPByteRange(start: 0, end: fileSize - 1, isPartial: false)
        }
        let spec = raw.dropFirst(6).split(separator: ",", maxSplits: 1).first.map(String.init) ?? ""
        let parts = spec.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            return LocalHTTPByteRange(start: 0, end: fileSize - 1, isPartial: false)
        }
        let startStr = parts[0].trimmingCharacters(in: .whitespaces)
        let endStr = parts[1].trimmingCharacters(in: .whitespaces)

        if startStr.isEmpty {
            guard let suffix = Int64(endStr), suffix > 0 else { return nil }
            let start = max(0, fileSize - suffix)
            return LocalHTTPByteRange(start: start, end: fileSize - 1, isPartial: true)
        }
        guard let start = Int64(startStr), start >= 0, start < fileSize else {
            return nil
        }
        let end: Int64
        if endStr.isEmpty {
            end = fileSize - 1
        } else if let parsedEnd = Int64(endStr), parsedEnd >= start {
            end = min(parsedEnd, fileSize - 1)
        } else {
            return nil
        }
        return LocalHTTPByteRange(start: start, end: end, isPartial: true)
    }

    public static func mimeType(for fileURL: URL) -> String {
        switch fileURL.pathExtension.lowercased() {
        case "mp4", "m4v": return "video/mp4"
        case "mov": return "video/quicktime"
        case "mkv": return "video/x-matroska"
        case "webm": return "video/webm"
        case "m4a": return "audio/mp4"
        case "mp3": return "audio/mpeg"
        default: return "video/mp4"
        }
    }
}

enum LocalMediaHTTPServerError: LocalizedError {
    case noLocalLANAddress
    case invalidFile
    case listenerFailed(String)

    var errorDescription: String? {
        switch self {
        case .noLocalLANAddress: return "No local LAN IPv4 address available."
        case .invalidFile: return "Local media file could not be read."
        case .listenerFailed(let msg): return "Local HTTP server failed: \(msg)"
        }
    }
}

/// Lightweight LAN HTTP Range server for streaming local files to DLNA TVs.
final class LocalMediaHTTPServer: @unchecked Sendable {
    private static let logger = Logger(subsystem: "dev.yuler.ear", category: "dlna.http")

    private let queue = DispatchQueue(label: "dev.yuler.ear.dlna.http", qos: .userInitiated)
    private var listener: NWListener?
    private var activeConnections: [ObjectIdentifier: NWConnection] = [:]
    private var servedFileURL: URL?
    private var servedFileSize: Int64 = 0
    private var servedToken: String = ""

    func start(serving fileURL: URL) async throws -> URL {
        stop()

        guard let ip = Self.localLANIPv4Address() else {
            throw LocalMediaHTTPServerError.noLocalLANAddress
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        guard let size = (attrs?[.size] as? NSNumber)?.int64Value, size > 0 else {
            throw LocalMediaHTTPServerError.invalidFile
        }

        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)
        let ext = fileURL.pathExtension.isEmpty ? "mp4" : fileURL.pathExtension.lowercased()
        let pathComponent = "/\(token)/media.\(ext)"

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let newListener = try NWListener(using: params, on: .any)

        queue.sync {
            self.servedFileURL = fileURL
            self.servedFileSize = size
            self.servedToken = String(token)
            self.listener = newListener
        }

        let boundPort: UInt16 = try await withCheckedThrowingContinuation { continuation in
            let resumed = OSAllocatedUnfairLock(initialState: false)
            let finish: @Sendable (Result<UInt16, Error>) -> Void = { result in
                let shouldResume = resumed.withLock { alreadyResumed -> Bool in
                    guard !alreadyResumed else { return false }
                    alreadyResumed = true
                    return true
                }
                guard shouldResume else { return }
                continuation.resume(with: result)
            }
            newListener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if let port = newListener.port?.rawValue, port > 0 {
                        finish(.success(port))
                    } else {
                        finish(.failure(LocalMediaHTTPServerError.listenerFailed("Port unavailable")))
                    }
                case .failed(let err):
                    finish(.failure(LocalMediaHTTPServerError.listenerFailed(err.localizedDescription)))
                case .cancelled:
                    finish(.failure(LocalMediaHTTPServerError.listenerFailed("Cancelled")))
                default:
                    break
                }
            }
            newListener.newConnectionHandler = { [weak self] conn in
                self?.accept(conn)
            }
            newListener.start(queue: self.queue)
        }

        guard let url = URL(string: "http://\(ip):\(boundPort)\(pathComponent)") else {
            stop()
            throw LocalMediaHTTPServerError.listenerFailed("Invalid URL")
        }
        Self.logger.info("DLNA HTTP server ready at \(url.absoluteString, privacy: .public) (\(size) bytes)")
        return url
    }

    func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            for conn in activeConnections.values {
                conn.cancel()
            }
            activeConnections.removeAll()
            servedFileURL = nil
            servedFileSize = 0
            servedToken = ""
        }
    }

    private func accept(_ conn: NWConnection) {
        let key = ObjectIdentifier(conn)
        activeConnections[key] = conn
        conn.stateUpdateHandler = { [weak self] state in
            if case .cancelled = state {
                self?.activeConnections.removeValue(forKey: key)
            } else if case .failed = state {
                self?.activeConnections.removeValue(forKey: key)
            }
        }
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, err in
            guard let self, let data, err == nil,
                  let requestText = String(data: data, encoding: .utf8) else {
                conn.cancel()
                return
            }
            self.handleRequest(requestText, on: conn)
        }
    }

    private func handleRequest(_ requestText: String, on conn: NWConnection) {
        guard let fileURL = servedFileURL, servedFileSize > 0 else {
            sendSimpleError(status: "404 Not Found", on: conn)
            return
        }
        let lines = requestText.components(separatedBy: "\r\n")
        let requestLine = lines.first ?? ""
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendSimpleError(status: "400 Bad Request", on: conn)
            return
        }
        let method = String(parts[0]).uppercased()
        let path = String(parts[1])
        guard method == "GET" || method == "HEAD" else {
            sendSimpleError(status: "405 Method Not Allowed", on: conn)
            return
        }
        guard path.contains(servedToken) else {
            sendSimpleError(status: "404 Not Found", on: conn)
            return
        }

        var rangeHeader: String?
        for line in lines.dropFirst() {
            if line.lowercased().hasPrefix("range:") {
                rangeHeader = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                break
            }
        }

        guard let byteRange = LocalHTTPByteRange.parse(rangeHeader: rangeHeader, fileSize: servedFileSize) else {
            sendSimpleError(status: "416 Range Not Satisfiable", on: conn)
            return
        }

        let mime = LocalHTTPByteRange.mimeType(for: fileURL)
        let status = byteRange.isPartial ? "206 Partial Content" : "200 OK"
        var header = "HTTP/1.1 \(status)\r\n"
        header += "Content-Type: \(mime)\r\n"
        header += "Accept-Ranges: bytes\r\n"
        header += "Content-Length: \(byteRange.length)\r\n"
        header += "transferMode.dlna.org: Streaming\r\n"
        header += "contentFeatures.dlna.org: DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000\r\n"
        if byteRange.isPartial {
            header += "Content-Range: bytes \(byteRange.start)-\(byteRange.end)/\(servedFileSize)\r\n"
        }
        header += "Connection: close\r\n\r\n"

        let headerData = Data(header.utf8)
        if method == "HEAD" {
            conn.send(content: headerData, completion: .contentProcessed { _ in conn.cancel() })
            return
        }

        conn.send(content: headerData, completion: .contentProcessed { [weak self] sendErr in
            guard let self, sendErr == nil,
                  let fh = try? FileHandle(forReadingFrom: fileURL) else {
                conn.cancel()
                return
            }
            do {
                try fh.seek(toOffset: UInt64(byteRange.start))
            } catch {
                try? fh.close()
                conn.cancel()
                return
            }
            self.streamNextChunk(conn: conn, fh: fh, remaining: byteRange.length)
        })
    }

    private func streamNextChunk(conn: NWConnection, fh: FileHandle, remaining: Int64) {
        if remaining <= 0 {
            try? fh.close()
            conn.cancel()
            return
        }
        let chunkSize = Int(min(262_144, remaining))
        let data = (try? fh.read(upToCount: chunkSize)) ?? Data()
        if data.isEmpty {
            try? fh.close()
            conn.cancel()
            return
        }
        conn.send(content: data, completion: .contentProcessed { [weak self] err in
            if err != nil {
                try? fh.close()
                conn.cancel()
                return
            }
            self?.streamNextChunk(conn: conn, fh: fh, remaining: remaining - Int64(data.count))
        })
    }

    private func sendSimpleError(status: String, on conn: NWConnection) {
        let payload = Data("HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
        conn.send(content: payload, completion: .contentProcessed { _ in conn.cancel() })
    }

    /// Returns the Mac's active LAN IPv4 address (`en0` / `en1` / other active `en*`), ignoring link-local addresses.
    static func localLANIPv4Address() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var fallback: String?
        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0 && (flags & IFF_RUNNING) != 0 && (flags & IFF_LOOPBACK) == 0
            if isUp, let sa = current.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: current.pointee.ifa_name)
                var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                if inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil {
                    let ip = String(cString: buffer)
                    if ip.hasPrefix("169.254.") {
                        ptr = current.pointee.ifa_next
                        continue
                    }
                    if name == "en0" || name == "en1" {
                        return ip
                    }
                    if fallback == nil, name.hasPrefix("en") {
                        fallback = ip
                    }
                }
            }
            ptr = current.pointee.ifa_next
        }
        return fallback
    }
}
