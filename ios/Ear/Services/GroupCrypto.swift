import CryptoKit
import Foundation
import Security

public enum GroupCrypto {
    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func hmacSHA256Hex(key: String, message: String) -> String {
        let symmetricKey = SymmetricKey(data: Data(key.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: symmetricKey)
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    public static func randomNonceHex() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            var rng = SystemRandomNumberGenerator()
            for idx in bytes.indices {
                bytes[idx] = UInt8.random(in: 0...255, using: &rng)
            }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    public static func canonicalString(
        method: String,
        path: String,
        timestamp: Int64,
        nonce: String,
        deviceId: String,
        body: Data
    ) -> String {
        let pathWithoutQuery = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? "/"
        let cleanPath = pathWithoutQuery.isEmpty ? "/" : pathWithoutQuery
        let bodyHash = sha256Hex(body)
        return "\(method.uppercased())\n\(cleanPath)\n\(timestamp)\n\(nonce)\n\(deviceId)\n\(bodyHash)"
    }

    public static func signRequest(
        method: String,
        path: String,
        body: Data = Data(),
        groupId: String,
        deviceId: String,
        groupSecret: String,
        timestamp: Int64 = Int64(Date().timeIntervalSince1970),
        nonce: String? = nil
    ) -> [String: String] {
        let resolvedNonce = nonce ?? randomNonceHex()
        let canonical = canonicalString(
            method: method,
            path: path,
            timestamp: timestamp,
            nonce: resolvedNonce,
            deviceId: deviceId,
            body: body
        )
        let signature = hmacSHA256Hex(key: groupSecret, message: canonical)
        return [
            "X-Ear-Group-Id": groupId,
            "X-Ear-Device-Id": deviceId,
            "X-Ear-Timestamp": String(timestamp),
            "X-Ear-Nonce": resolvedNonce,
            "X-Ear-Signature": signature
        ]
    }

    public static func applySignature(
        to request: inout URLRequest,
        body: Data = Data(),
        groupId: String,
        deviceId: String,
        groupSecret: String,
        timestamp: Int64? = nil,
        nonce: String? = nil
    ) {
        let method = request.httpMethod ?? "GET"
        let path: String
        if let url = request.url,
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        } else {
            path = request.url?.path ?? "/"
        }
        let headers = signRequest(
            method: method,
            path: path,
            body: body,
            groupId: groupId,
            deviceId: deviceId,
            groupSecret: groupSecret,
            timestamp: timestamp ?? Int64(Date().timeIntervalSince1970),
            nonce: nonce
        )
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
    }
}
