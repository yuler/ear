import XCTest
@testable import Ear

final class CaptionPlaybackTests: XCTestCase {
    func testWordCountHandlesEnglishAndCJK() {
        XCTAssertEqual(CaptionPlayback.countWords("Hello world from Ear"), 4)
        XCTAssertEqual(CaptionPlayback.countWords("你好，世界！"), 4)
    }

    func testSentencesFromCuesMapsRawCuesOneToOne() {
        let cues = [
            CaptionCue(startMs: 1000, endMs: 2000, text: "  Hello there "),
            CaptionCue(startMs: 2000, endMs: 2050, text: "   "),
            CaptionCue(startMs: 2050, endMs: 3200, text: "there my friend.")
        ]
        let sentences = CaptionPlayback.sentences(from: cues)
        XCTAssertEqual(sentences.count, 2)
        XCTAssertEqual(sentences[0].index, 0)
        XCTAssertEqual(sentences[0].text, "Hello there")
        XCTAssertEqual(sentences[0].startMs, 1000)
        XCTAssertEqual(sentences[0].endMs, 2000)
        XCTAssertEqual(sentences[1].index, 1)
        XCTAssertEqual(sentences[1].text, "there my friend.")
        XCTAssertEqual(sentences[1].startMs, 2050)
        XCTAssertEqual(sentences[1].endMs, 3200)
    }

    func testEvaluatePlaybackProgressHandlesSentencePauseAndAdvance() {
        let sentences = [
            Sentence(index: 0, startMs: 0, endMs: 2000, text: "First.", wordCount: 1, wpm: 30, difficulty: .easy),
            Sentence(index: 1, startMs: 2100, endMs: 5000, text: "Second.", wordCount: 1, wpm: 20, difficulty: .easy)
        ]

        let advance = CaptionPlayback.evaluatePlaybackProgress(
            currentTimeSec: 2.5,
            sentences: sentences,
            paused: false,
            sentencePause: false,
            clipEndMs: nil,
            activeIndex: 0
        )
        XCTAssertEqual(advance, .advance(activeIndex: 1))

        let pauseAtClipEnd = CaptionPlayback.evaluatePlaybackProgress(
            currentTimeSec: 1.98,
            sentences: sentences,
            paused: false,
            sentencePause: true,
            clipEndMs: 2000,
            activeIndex: 0
        )
        XCTAssertEqual(pauseAtClipEnd, .pause(clearClipEnd: false))
    }

    func testParseCaptionsPayloadMapsCuesDirectly() {
        let json = """
        {
          "videoId": "abc123",
          "title": "Morning Lesson",
          "track": {"languageCode": "en", "name": "English (auto-generated)", "kind": "asr", "vssId": "a.en"},
          "cues": [{"startMs": 500, "endMs": 1500, "text": "Good morning."}]
        }
        """
        let loaded = CaptionPlayback.parseCaptionsPayload(Data(json.utf8))
        XCTAssertEqual(loaded.videoId, "abc123")
        XCTAssertEqual(loaded.title, "Morning Lesson")
        XCTAssertEqual(loaded.track, CaptionTrackInfo(lang: "en", name: "English (auto-generated)", isAuto: true))
        XCTAssertEqual(loaded.cues.count, 1)
        XCTAssertEqual(loaded.sentences.count, 1)
        XCTAssertEqual(loaded.sentences[0].text, "Good morning.")
        XCTAssertEqual(loaded.sentences[0].startMs, 500)
        XCTAssertEqual(loaded.sentences[0].endMs, 1500)
    }

    func testParseCaptionsPayloadFallsBackToLegacySentencesWhenCuesMissing() {
        let json = """
        {
          "videoId": "abc123",
          "title": "Lesson",
          "track": {"name": "English", "languageCode": "en", "kind": null, "vssId": ".en"},
          "sentences": [{"id": "s_1", "startMs": 0, "endMs": 1350, "text": "Hello there."}]
        }
        """
        let loaded = CaptionPlayback.parseCaptionsPayload(Data(json.utf8))
        XCTAssertEqual(loaded.videoId, "abc123")
        XCTAssertTrue(loaded.cues.isEmpty)
        XCTAssertEqual(loaded.sentences.count, 1)
        XCTAssertEqual(loaded.sentences[0].text, "Hello there.")
        XCTAssertEqual(loaded.sentences[0].startMs, 0)
        XCTAssertEqual(loaded.sentences[0].endMs, 1350)
    }

    func testCaptionTrackInfoDecodesAlternateKeys() throws {
        let json = #"{"lang":"ja","label":"Japanese","isAuto":false}"#
        let decoded = try JSONDecoder().decode(CaptionTrackInfo.self, from: Data(json.utf8))
        XCTAssertEqual(decoded, CaptionTrackInfo(lang: "ja", name: "Japanese", isAuto: false))
    }

    func testActiveSubtitleTextReturnsCurrentSentenceAndNilInGaps() {
        let sentences = [
            Sentence(index: 0, startMs: 1000, endMs: 2500, text: "Hello world.", wordCount: 2, wpm: 120, difficulty: .easy),
            Sentence(index: 1, startMs: 4000, endMs: 6000, text: "Second line.", wordCount: 2, wpm: 120, difficulty: .easy),
        ]

        XCTAssertNil(CaptionPlayback.activeSubtitleText(in: sentences, at: 0.5))
        XCTAssertEqual(CaptionPlayback.activeSubtitleText(in: sentences, at: 1.0), "Hello world.")
        XCTAssertEqual(CaptionPlayback.activeSubtitleText(in: sentences, at: 2.0), "Hello world.")
        XCTAssertNil(CaptionPlayback.activeSubtitleText(in: sentences, at: 3.2))
        XCTAssertEqual(CaptionPlayback.activeSubtitleText(in: sentences, at: 4.5), "Second line.")
        XCTAssertNil(CaptionPlayback.activeSubtitleText(in: sentences, at: 7.0))
    }

    func testFindSentenceIndexAtTimePrefersNextSentenceAtTouchingAndOverlappingBoundaries() {
        let sentences = [
            Sentence(index: 0, startMs: 1000, endMs: 3000, text: "First.", wordCount: 1, wpm: 30, difficulty: .easy),
            Sentence(index: 1, startMs: 3000, endMs: 5500, text: "Second.", wordCount: 1, wpm: 24, difficulty: .easy),
            Sentence(index: 2, startMs: 5000, endMs: 7000, text: "Third.", wordCount: 1, wpm: 30, difficulty: .easy),
        ]

        // Touching boundary: 3000ms must resolve to sentence 1, not snap back to sentence 0.
        XCTAssertEqual(CaptionPlayback.findSentenceIndexAtTime(sentences, currentTimeSec: 3.0), 1)
        XCTAssertEqual(CaptionPlayback.activeSubtitleText(in: sentences, at: 3.0), "Second.")

        // Overlapping boundary: 5000ms..5500ms must resolve to sentence 2.
        XCTAssertEqual(CaptionPlayback.findSentenceIndexAtTime(sentences, currentTimeSec: 5.0), 2)
        XCTAssertEqual(CaptionPlayback.findSentenceIndexAtTime(sentences, currentTimeSec: 5.2), 2)
        XCTAssertEqual(CaptionPlayback.activeSubtitleText(in: sentences, at: 5.0), "Third.")

        // Just before touching boundary stays on sentence 0.
        XCTAssertEqual(CaptionPlayback.findSentenceIndexAtTime(sentences, currentTimeSec: 2.95), 0)
    }

    func testIsPlaybackAtEndHandlesNaturalEndAndScrubToEnd() {
        XCTAssertFalse(CaptionPlayback.isPlaybackAtEnd(currentTimeSec: 0, durationSec: 0, isPlaying: false))
        XCTAssertFalse(CaptionPlayback.isPlaybackAtEnd(currentTimeSec: 10, durationSec: 60, isPlaying: false))
        XCTAssertFalse(CaptionPlayback.isPlaybackAtEnd(currentTimeSec: 60, durationSec: 60, isPlaying: true))
        XCTAssertTrue(CaptionPlayback.isPlaybackAtEnd(currentTimeSec: 59.9, durationSec: 60, isPlaying: false))
        XCTAssertTrue(CaptionPlayback.isPlaybackAtEnd(currentTimeSec: 60.0, durationSec: 60, isPlaying: false))
        XCTAssertTrue(CaptionPlayback.isPlaybackAtEnd(currentTimeSec: 55.0, durationSec: 60, isPlaying: false, reachedEndNotification: true))
    }

    func testAlignSecondaryCuesMatchesDesktopTimeOverlapAlgorithm() {
        let primary = [
            CaptionCue(startMs: 0, endMs: 4000, text: "How do you explain it?"),
            CaptionCue(startMs: 4000, endMs: 8000, text: "Year after year they innovate."),
            CaptionCue(startMs: 8000, endMs: 11000, text: "Short one."),
            CaptionCue(startMs: 11000, endMs: 14000, text: "Short two."),
        ]
        let secondary = [
            CaptionCue(startMs: 0, endMs: 1800, text: "你怎么解释"),
            CaptionCue(startMs: 1800, endMs: 4100, text: "这件事？"),
            CaptionCue(startMs: 4200, endMs: 7900, text: "年复一年他们都在创新。"),
            CaptionCue(startMs: 8000, endMs: 14000, text: "跨越两句的长译文"),
        ]

        let aligned = CaptionPlayback.sentences(from: primary, secondaryCues: secondary)
        XCTAssertEqual(aligned.count, 4)
        XCTAssertEqual(aligned[0].secondaryText, "你怎么解释这件事？")
        XCTAssertEqual(aligned[1].secondaryText, "年复一年他们都在创新。")
        XCTAssertEqual(aligned[2].secondaryText, "跨越两句的长译文")
        XCTAssertEqual(aligned[3].secondaryText, "跨越两句的长译文")

        let active = CaptionPlayback.activeSubtitle(in: aligned, at: 5.0)
        XCTAssertEqual(active?.primary, "Year after year they innovate.")
        XCTAssertEqual(active?.secondary, "年复一年他们都在创新。")
    }
}
