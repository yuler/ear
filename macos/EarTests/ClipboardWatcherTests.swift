import XCTest
@testable import Ear

@MainActor
final class ClipboardWatcherTests: XCTestCase {
    func testYouTubeURLParserExtractsValidURLsAndRejectsPlainWords() {
        XCTAssertEqual(
            YouTubeURLParser.extractVideoId(from: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s", requireURL: true),
            "dQw4w9WgXcQ"
        )
        XCTAssertEqual(
            YouTubeURLParser.extractVideoId(from: "https://youtu.be/dQw4w9WgXcQ?si=abc", requireURL: true),
            "dQw4w9WgXcQ"
        )
        XCTAssertEqual(
            YouTubeURLParser.extractVideoId(from: "https://www.youtube.com/shorts/dQw4w9WgXcQ", requireURL: true),
            "dQw4w9WgXcQ"
        )
        XCTAssertEqual(
            YouTubeURLParser.extractVideoId(from: "https://www.youtube.com/embed/dQw4w9WgXcQ", requireURL: true),
            "dQw4w9WgXcQ"
        )
        // 11-letter plain word must NOT trigger clipboard URL detection
        XCTAssertNil(YouTubeURLParser.extractVideoId(from: "environment", requireURL: true))
        // Non-YouTube URL must NOT trigger
        XCTAssertNil(YouTubeURLParser.extractVideoId(from: "https://example.com/watch?v=dQw4w9WgXcQ", requireURL: true))
    }

    func testClipboardWatcherDedupeDismissAndLibrarySkip() {
        var clipboardText: String? = "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
        var changeCount = 1

        let watcher = ClipboardWatcher(readClipboard: { (clipboardText, changeCount) })

        // Disabled -> no detection
        watcher.checkClipboard(enabled: false, existingVideoIds: [])
        XCTAssertNil(watcher.detectedVideo)

        // Enabled -> detects URL
        watcher.checkClipboard(enabled: true, existingVideoIds: [])
        XCTAssertEqual(watcher.detectedVideo?.videoId, "dQw4w9WgXcQ")

        // Dismiss -> does not re-appear even if clipboard changeCount increments with same video
        watcher.dismissCurrent()
        XCTAssertNil(watcher.detectedVideo)
        changeCount = 2
        watcher.checkClipboard(enabled: true, existingVideoIds: [])
        XCTAssertNil(watcher.detectedVideo)

        // New video already in library -> skipped
        clipboardText = "https://youtu.be/abc12345678"
        changeCount = 3
        watcher.checkClipboard(enabled: true, existingVideoIds: ["abc12345678"])
        XCTAssertNil(watcher.detectedVideo)

        // New video not in library -> detected, then marked imported
        clipboardText = "https://youtu.be/xyz98765432"
        changeCount = 4
        watcher.checkClipboard(enabled: true, existingVideoIds: ["abc12345678"])
        XCTAssertEqual(watcher.detectedVideo?.videoId, "xyz98765432")

        watcher.markImported(videoId: "xyz98765432")
        XCTAssertNil(watcher.detectedVideo)
        changeCount = 5
        watcher.checkClipboard(enabled: true, existingVideoIds: [])
        XCTAssertNil(watcher.detectedVideo)
    }
}
