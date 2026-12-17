import XCTest
@testable import Ear

final class CaptionSegmentationTests: XCTestCase {
    func testParseCaptionsPayloadDecodesDesktopSchema() {
        let json = """
        {
          "videoId": "abc12345678",
          "title": "Sample Lesson",
          "track": {
            "languageCode": "en",
            "name": "English",
            "kind": "asr"
          },
          "cues": [
            { "startMs": 0, "endMs": 2000, "text": "Hello world." },
            { "startMs": 2100, "endMs": 4500, "text": "   " },
            { "startMs": 4600, "endMs": 7000, "text": "Welcome to Ear." }
          ]
        }
        """.data(using: .utf8)!

        let loaded = CaptionPlayback.parseCaptionsPayload(json)
        XCTAssertEqual(loaded.videoId, "abc12345678")
        XCTAssertEqual(loaded.title, "Sample Lesson")
        XCTAssertEqual(loaded.track?.lang, "en")
        XCTAssertEqual(loaded.track?.name, "English")
        XCTAssertEqual(loaded.track?.isAuto, true)
        XCTAssertEqual(loaded.cues.count, 2)
        XCTAssertEqual(loaded.sentences.count, 2)
        XCTAssertEqual(loaded.sentences[0].text, "Hello world.")
        XCTAssertEqual(loaded.sentences[1].text, "Welcome to Ear.")
    }

    func testShortMediumLongSegmentationPresets() {
        let cues = [
            CaptionCue(startMs: 0, endMs: 1500, text: "Today we are"),
            CaptionCue(startMs: 1600, endMs: 3000, text: "building a native app."),
            CaptionCue(startMs: 3200, endMs: 4800, text: "It runs smoothly"),
            CaptionCue(startMs: 5000, endMs: 6500, text: "on Apple Silicon."),
        ]

        let short = CaptionPlayback.sentences(from: cues, preset: .short)
        XCTAssertEqual(short.count, 4)

        let medium = CaptionPlayback.sentences(from: cues, preset: .medium)
        XCTAssertEqual(medium.count, 2)
        XCTAssertEqual(medium[0].text, "Today we are building a native app.")
        XCTAssertEqual(medium[0].startMs, 0)
        XCTAssertEqual(medium[0].endMs, 3000)
        XCTAssertEqual(medium[1].text, "It runs smoothly on Apple Silicon.")

        let long = CaptionPlayback.sentences(from: cues, preset: .long)
        XCTAssertEqual(long.count, 1)
        XCTAssertEqual(long[0].startMs, 0)
        XCTAssertEqual(long[0].endMs, 6500)
    }

    func testBilingualSecondaryAlignmentByTimeOverlap() {
        let primary = [
            CaptionCue(startMs: 0, endMs: 2000, text: "Good morning"),
            CaptionCue(startMs: 2100, endMs: 4200, text: "How are you?"),
        ]
        let secondary = [
            CaptionCue(startMs: 100, endMs: 1900, text: "早上好"),
            CaptionCue(startMs: 2200, endMs: 4100, text: "你好吗？"),
        ]

        let sentences = CaptionPlayback.sentences(from: primary, secondaryCues: secondary, preset: .short)
        XCTAssertEqual(sentences.count, 2)
        XCTAssertEqual(sentences[0].secondaryText, "早上好")
        XCTAssertEqual(sentences[1].secondaryText, "你好吗？")
    }

    func testLoadLocalCaptionsFromDataPaths() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("ear-caption-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let paths = DataPaths(dataDir: tmp, defaultDownloadFolder: tmp)
        let videoId = "dQw4w9WgXcQ"
        try FileManager.default.createDirectory(
            at: paths.entryDir(videoId: videoId),
            withIntermediateDirectories: true
        )

        let primaryJSON = """
        {
          "videoId": "\(videoId)",
          "track": { "lang": "en", "name": "English", "isAuto": false },
          "cues": [
            { "startMs": 0, "endMs": 2000, "text": "Never gonna give you up." }
          ]
        }
        """
        let secondaryJSON = """
        {
          "videoId": "\(videoId)",
          "track": { "lang": "zh-Hans", "name": "中文", "isAuto": false },
          "cues": [
            { "startMs": 0, "endMs": 2000, "text": "永远不会放弃你。" }
          ]
        }
        """
        try primaryJSON.write(to: paths.captionsFile(videoId: videoId), atomically: true, encoding: .utf8)
        try secondaryJSON.write(to: paths.secondaryCaptionsFile(videoId: videoId), atomically: true, encoding: .utf8)

        let entry = LibraryEntry(videoId: videoId, title: "Test Video")
        let loaded = CaptionPlayback.loadLocalCaptions(for: entry, paths: paths)
        XCTAssertEqual(loaded.sentences.count, 1)
        XCTAssertEqual(loaded.sentences[0].text, "Never gonna give you up.")
        XCTAssertEqual(loaded.sentences[0].secondaryText, "永远不会放弃你。")
        XCTAssertEqual(loaded.secondaryTrack?.lang, "zh-Hans")
    }

    func testActiveSentenceAndSubtitleLookup() {
        let cues = [
            CaptionCue(startMs: 1000, endMs: 3000, text: "First"),
            CaptionCue(startMs: 3000, endMs: 5000, text: "Second"),
            CaptionCue(startMs: 7000, endMs: 9000, text: "Third"),
        ]
        let sentences = CaptionPlayback.sentences(from: cues)

        // Touching boundary prefers newly started sentence
        XCTAssertEqual(CaptionPlayback.findSentenceIndexAtTime(sentences, currentTimeSec: 3.0), 1)
        // Gap between 5s and 7s returns preceding sentence index for list highlight
        XCTAssertEqual(CaptionPlayback.findSentenceIndexAtTime(sentences, currentTimeSec: 6.0), 1)
        // Active subtitle overlay returns nil during silence gap
        XCTAssertNil(CaptionPlayback.activeSubtitle(in: sentences, at: 6.0))
        XCTAssertEqual(CaptionPlayback.activeSubtitle(in: sentences, at: 7.5)?.primary, "Third")
    }

    func testCJKWordCountAndDifficulty() {
        XCTAssertTrue(CaptionPlayback.isCJK("你好世界"))
        XCTAssertEqual(CaptionPlayback.countWords("你好，世界！"), 4)
        XCTAssertEqual(CaptionPlayback.countWords("one two three"), 3)
        XCTAssertEqual(CaptionPlayback.difficulty(fromWpm: 120), .easy)
        XCTAssertEqual(CaptionPlayback.difficulty(fromWpm: 160), .optimal)
        XCTAssertEqual(CaptionPlayback.difficulty(fromWpm: 210), .hard)
    }
}
