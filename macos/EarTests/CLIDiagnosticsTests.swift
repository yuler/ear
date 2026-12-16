import XCTest
@testable import Ear

final class CLIDiagnosticsTests: XCTestCase {
    @MainActor
    func testParseDoctorJSONExtractsFFmpegStatus() {
        let output = """
        {"v":1,"type":"doctor","platform":"macos","arch":"aarch64","allOk":true,"dependencies":{"ffmpeg":{"name":"ffmpeg","required":false,"ok":true,"path":"/opt/homebrew/bin/ffmpeg","version":"ffmpeg version 7.1","details":"Available for audio/video muxing and extraction","installCommand":null}}}
        """

        let ffmpeg = CLIDiagnosticsService.parseDoctorFFmpeg(from: output)
        XCTAssertNotNil(ffmpeg)
        XCTAssertEqual(ffmpeg?.ok, true)
        XCTAssertEqual(ffmpeg?.path, "/opt/homebrew/bin/ffmpeg")
        XCTAssertEqual(ffmpeg?.version, "ffmpeg version 7.1")
    }

    @MainActor
    func testParseDoctorJSONMissingFFmpeg() {
        let output = """
        {"v":1,"type":"doctor","platform":"macos","arch":"aarch64","allOk":false,"dependencies":{"ffmpeg":{"name":"ffmpeg","required":false,"ok":false,"path":null,"version":null,"details":"Required for muxing","installCommand":"brew install ffmpeg"}}}
        """

        let ffmpeg = CLIDiagnosticsService.parseDoctorFFmpeg(from: output)
        XCTAssertEqual(ffmpeg?.ok, false)
        XCTAssertEqual(ffmpeg?.installCommand, "brew install ffmpeg")
    }

    @MainActor
    func testParseVersionOutput() {
        XCTAssertEqual(CLIDiagnosticsService.parseVersionOutput("ear 0.9.4\n"), "ear 0.9.4")
        XCTAssertNil(CLIDiagnosticsService.parseVersionOutput("   \n"))
    }
}
