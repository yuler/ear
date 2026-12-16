import XCTest
@testable import Ear

final class PlayerLogicTests: XCTestCase {
    private let sampleSentences: [Sentence] = [
        Sentence(index: 0, startMs: 0, endMs: 2000, text: "First sentence.", wordCount: 2, wpm: 60, difficulty: .easy),
        Sentence(index: 1, startMs: 2100, endMs: 4500, text: "Second sentence.", wordCount: 2, wpm: 50, difficulty: .easy),
        Sentence(index: 2, startMs: 4600, endMs: 7000, text: "Third sentence.", wordCount: 2, wpm: 50, difficulty: .easy),
    ]

    func testContinuousPlaybackAdvancesAndPausesAtEnd() {
        let advance = CaptionPlayback.evaluatePlaybackProgress(
            currentTimeSec: 2.5,
            sentences: sampleSentences,
            paused: false,
            sentencePause: false,
            loopSentence: false,
            clipEndMs: nil,
            activeIndex: 0
        )
        XCTAssertEqual(advance, .advance(activeIndex: 1))

        let endPause = CaptionPlayback.evaluatePlaybackProgress(
            currentTimeSec: 6.97,
            sentences: sampleSentences,
            paused: false,
            sentencePause: false,
            loopSentence: false,
            clipEndMs: nil,
            activeIndex: 2
        )
        XCTAssertEqual(endPause, .pause(clearClipEnd: true))
    }

    func testSentencePauseStopsAtClipEnd() {
        let mid = CaptionPlayback.evaluatePlaybackProgress(
            currentTimeSec: 1.5,
            sentences: sampleSentences,
            paused: false,
            sentencePause: true,
            loopSentence: false,
            clipEndMs: 2000,
            activeIndex: 0
        )
        XCTAssertEqual(mid, .none())

        let reached = CaptionPlayback.evaluatePlaybackProgress(
            currentTimeSec: 1.97,
            sentences: sampleSentences,
            paused: false,
            sentencePause: true,
            loopSentence: false,
            clipEndMs: 2000,
            activeIndex: 0
        )
        XCTAssertEqual(reached, .pause(clearClipEnd: false))
    }

    func testLoopDojoRepeatsActiveSentence() {
        let loop = CaptionPlayback.evaluatePlaybackProgress(
            currentTimeSec: 4.48,
            sentences: sampleSentences,
            paused: false,
            sentencePause: false,
            loopSentence: true,
            clipEndMs: 4500,
            activeIndex: 1
        )
        XCTAssertEqual(loop, .loop(sentenceIndex: 1))
    }

    func testDisplaySentenceTextMasking() {
        XCTAssertEqual(
            CaptionPlayback.displaySentenceText("Hi there", isMasked: true, isRevealed: false),
            "•• •••••"
        )
        XCTAssertEqual(
            CaptionPlayback.displaySentenceText("Hi there", isMasked: true, isRevealed: true),
            "Hi there"
        )
        XCTAssertEqual(
            CaptionPlayback.displaySentenceText("Hi there", isMasked: false, isRevealed: false),
            "Hi there"
        )
    }

    func testPlaybackRateSteppingAndLabels() {
        XCTAssertEqual(PlaybackRate.x1_0.label, "1.0x")
        XCTAssertEqual(PlaybackRate.x1_5.label, "1.5x")
        XCTAssertEqual(PlaybackRate.x0_5.stepped(by: -1), .x0_5)
        XCTAssertEqual(PlaybackRate.x2_0.stepped(by: 1), .x2_0)
        XCTAssertEqual(PlaybackRate.x1_0.stepped(by: 1), .x1_2)
    }

    func testSubtitleBlockerMoveAndResizeClamping() {
        let initial = SubtitleBlockerRect(x: 10, y: 80, width: 80, height: 14)

        // Move past right & bottom edges clamps within 0...100
        let movedOut = SubtitleBlockerMath.computeDeltaRect(
            mode: .move,
            initial: initial,
            dxPoints: 500,
            dyPoints: 500,
            containerWidth: 1000,
            containerHeight: 500
        )
        XCTAssertEqual(movedOut.x, 20)
        XCTAssertEqual(movedOut.y, 86)
        XCTAssertEqual(movedOut.width, 80)
        XCTAssertEqual(movedOut.height, 14)

        // Shrink east edge below minimum width clamps to minWidthPercent (6%)
        let shrunk = SubtitleBlockerMath.computeDeltaRect(
            mode: .e,
            initial: initial,
            dxPoints: -900,
            dyPoints: 0,
            containerWidth: 1000,
            containerHeight: 500
        )
        XCTAssertEqual(shrunk.width, SubtitleBlockerMath.minWidthPercent)

        // Nudge up & down
        let nudgedUp = SubtitleBlockerMath.nudge(initial, direction: .up, delta: 2)
        XCTAssertEqual(nudgedUp.y, 78)
        let nudgedDown = SubtitleBlockerMath.nudge(
            SubtitleBlockerRect(x: 10, y: 85, width: 80, height: 14),
            direction: .down,
            delta: 5
        )
        XCTAssertEqual(nudgedDown.y, 86)
    }
}
