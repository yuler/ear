import XCTest
@testable import Ear

final class DownloadEventParsingTests: XCTestCase {
    func testParsesDownloadProgressEvents() {
        let starting = #"{"v":1,"type":"progress","stage":"starting","percent":2.0,"downloadedBytes":0,"totalBytes":0,"speedBps":0,"etaSeconds":null}"#
        XCTAssertEqual(
            DownloadCLIEvent.parse(line: starting),
            .progress(stage: .starting, percent: 2.0, downloadedBytes: 0, totalBytes: 0, speedBps: 0, etaSeconds: nil)
        )

        let downloading = #"{"v":1,"type":"progress","stage":"downloading","percent":45.5,"downloadedBytes":4550000,"totalBytes":10000000,"speedBps":1200000,"etaSeconds":5}"#
        XCTAssertEqual(
            DownloadCLIEvent.parse(line: downloading),
            .progress(stage: .downloading, percent: 45.5, downloadedBytes: 4550000, totalBytes: 10000000, speedBps: 1200000, etaSeconds: 5)
        )

        let merging = #"{"v":1,"type":"progress","stage":"merging","percent":99.0,"downloadedBytes":10000000,"totalBytes":10000000,"speedBps":0,"etaSeconds":1}"#
        XCTAssertEqual(
            DownloadCLIEvent.parse(line: merging),
            .progress(stage: .merging, percent: 99.0, downloadedBytes: 10000000, totalBytes: 10000000, speedBps: 0, etaSeconds: 1)
        )
    }

    func testParsesDownloadDoneAndErrorEvents() {
        let done = #"{"v":1,"type":"done","percent":100.0,"path":"/Users/tester/Downloads/dQw4w9WgXcQ.mp4","sizeBytes":20480000,"videoWidth":1280,"videoHeight":720}"#
        XCTAssertEqual(
            DownloadCLIEvent.parse(line: done),
            .done(path: "/Users/tester/Downloads/dQw4w9WgXcQ.mp4", sizeBytes: 20480000, alreadyExists: false)
        )

        let alreadyExists = #"{"v":1,"type":"done","alreadyExists":true,"percent":100.0,"path":"/Users/tester/Downloads/dQw4w9WgXcQ.mp4","sizeBytes":20480000}"#
        XCTAssertEqual(
            DownloadCLIEvent.parse(line: alreadyExists),
            .done(path: "/Users/tester/Downloads/dQw4w9WgXcQ.mp4", sizeBytes: 20480000, alreadyExists: true)
        )

        let err = #"{"v":1,"type":"error","code":"already_in_progress","message":"Already downloading"}"#
        XCTAssertEqual(
            DownloadCLIEvent.parse(line: err),
            .error(code: "already_in_progress", message: "Already downloading")
        )

        // Non-JSON log lines are ignored cleanly
        XCTAssertNil(DownloadCLIEvent.parse(line: "ffmpeg version 7.0"))
        XCTAssertNil(DownloadCLIEvent.parse(line: ""))
    }

    func testParsesParseProgressAndResultEvents() {
        let progressLine = #"{"v":1,"type":"progress","stage":"tracks","progress":84,"message":"Inspecting tracks..."}"#
        XCTAssertEqual(
            ParseCLIEvent.parse(line: progressLine),
            .progress(stage: "tracks", progress: 84, message: "Inspecting tracks...")
        )

        let resultLine = """
        {"v":1,"type":"result","progress":100,"video":{"videoId":"dQw4w9WgXcQ","title":"Test Video","author":"Channel","durationMs":212000,"thumbnailUrl":"https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg","audioUrl":null,"audioMimeType":null,"videoUrl":null,"videoMimeType":null,"qualities":[{"id":"720p","label":"720p","mode":"video","height":720,"videoWidth":1280,"videoHeight":720,"fps":30,"videoUrl":null,"audioUrl":null,"mimeType":"video/mp4","ext":"mp4","sizeBytes":12345678}],"captionTracks":[{"trackId":"en","languageCode":"en","name":"English","baseUrl":"https://example.com/tt","kind":null,"vssId":".en","isAuto":false,"isTranslatable":true}]}}
        """

        guard case .result(let payload) = ParseCLIEvent.parse(line: resultLine) else {
            return XCTFail("Expected .result event")
        }
        XCTAssertEqual(payload.videoId, "dQw4w9WgXcQ")
        XCTAssertEqual(payload.title, "Test Video")
        XCTAssertEqual(payload.qualities.count, 1)
        XCTAssertEqual(payload.qualities.first?.id, "720p")
        XCTAssertEqual(payload.captionTracks.count, 1)
        XCTAssertEqual(payload.captionTracks.first?.displayLabel, "English")
    }
}
