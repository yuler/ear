import Foundation
import XCTest
@testable import Ear

final class GroupCryptoTests: XCTestCase {
    func testStandardHMACSHA256Vector() {
        let digest = GroupCrypto.hmacSHA256Hex(
            key: "key",
            message: "The quick brown fox jumps over the lazy dog"
        )
        XCTAssertEqual(
            digest,
            "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8"
        )
    }

    func testEmptyBodySHA256Hex() {
        XCTAssertEqual(
            GroupCrypto.sha256Hex(Data()),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
    }

    func testSignRequestCanonicalHeadersAndQueryStripping() {
        let body = Data(#"{"hello":"world"}"#.utf8)
        let nonce = "0123456789abcdef0123456789abcdef"
        let ts: Int64 = 1_735_200_000

        let headers = GroupCrypto.signRequest(
            method: "post",
            path: "/v2/group/sync?foo=bar",
            body: body,
            groupId: "grp_abc",
            deviceId: "dev_mobile_1",
            groupSecret: "super-secret-key",
            timestamp: ts,
            nonce: nonce
        )

        let expectedCanonical = "POST\n/v2/group/sync\n1735200000\n\(nonce)\ndev_mobile_1\n\(GroupCrypto.sha256Hex(body))"
        let expectedSig = GroupCrypto.hmacSHA256Hex(key: "super-secret-key", message: expectedCanonical)

        XCTAssertEqual(headers["X-Ear-Group-Id"], "grp_abc")
        XCTAssertEqual(headers["X-Ear-Device-Id"], "dev_mobile_1")
        XCTAssertEqual(headers["X-Ear-Timestamp"], "1735200000")
        XCTAssertEqual(headers["X-Ear-Nonce"], nonce)
        XCTAssertEqual(headers["X-Ear-Signature"], expectedSig)
        XCTAssertEqual(headers["X-Ear-Signature"]?.count, 64)
    }

    func testApplySignatureSetsHeadersOnURLRequest() throws {
        var req = URLRequest(url: try XCTUnwrap(URL(string: "http://192.168.1.42:32783/v2/library?since=10")))
        req.httpMethod = "GET"
        let nonce = "abcdef0123456789abcdef0123456789"
        let ts: Int64 = 1_735_200_123

        GroupCrypto.applySignature(
            to: &req,
            body: Data(),
            groupId: "grp_1",
            deviceId: "dev_1",
            groupSecret: "secret_1",
            timestamp: ts,
            nonce: nonce
        )

        let expectedCanonical = "GET\n/v2/library\n1735200123\n\(nonce)\ndev_1\ne3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        let expectedSig = GroupCrypto.hmacSHA256Hex(key: "secret_1", message: expectedCanonical)

        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Ear-Group-Id"), "grp_1")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Ear-Device-Id"), "dev_1")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Ear-Timestamp"), "1735200123")
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Ear-Nonce"), nonce)
        XCTAssertEqual(req.value(forHTTPHeaderField: "X-Ear-Signature"), expectedSig)
    }

    func testRandomNonceFormatAndUniqueness() {
        var seen: Set<String> = []
        let hexChars = CharacterSet(charactersIn: "0123456789abcdef")
        for _ in 0..<64 {
            let nonce = GroupCrypto.randomNonceHex()
            XCTAssertEqual(nonce.count, 32)
            XCTAssertTrue(nonce.unicodeScalars.allSatisfy { hexChars.contains($0) })
            seen.insert(nonce)
        }
        XCTAssertEqual(seen.count, 64)
    }
}
