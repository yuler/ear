import XCTest
@testable import Ear

final class LibrarySearchFilterTests: XCTestCase {
    private func makeItem(id: String, title: String, status: MirrorItemStatus) -> MirrorItemView {
        MirrorItemView(
            videoId: id,
            title: title,
            thumbnailUrl: "",
            url: nil,
            site: "youtube",
            durationMs: 120_000,
            videoWidth: 1920,
            videoHeight: 1080,
            quality: "1080p",
            subtitleLabel: nil,
            subtitleIsAuto: nil,
            sizeBytes: 10_000,
            contentSha256: nil,
            downloadedBytes: status == .ready ? 10_000 : 0,
            progress: status == .ready ? 1 : 0,
            status: status,
            priority: false,
            hasCaptions: true,
            mediaExt: "mp4",
            mimeType: "video/mp4",
            localFileName: nil,
            captionsFileName: nil,
            thumbnailFileName: nil,
            sources: [],
            fallbackSourceShortName: nil,
            createdAt: nil,
            updatedAt: 0
        )
    }

    func testEmptyOrWhitespaceQueryReturnsAllSearchableItems() {
        let items = [
            makeItem(id: "1", title: "Swift Concurrency", status: .ready),
            makeItem(id: "2", title: "Offline Away Video", status: .away),
            makeItem(id: "3", title: "Currently Syncing", status: .syncing),
            makeItem(id: "4", title: "Queued Item", status: .queued),
            makeItem(id: "5", title: "Removed Item", status: .removed),
        ]

        XCTAssertFalse(LibrarySearchFilter.hasActiveQuery(""))
        XCTAssertFalse(LibrarySearchFilter.hasActiveQuery("   \n\t  "))
        XCTAssertEqual(LibrarySearchFilter.filter(items, query: "").map(\.videoId), ["1", "2"])
        XCTAssertEqual(LibrarySearchFilter.filter(items, query: "   ").map(\.videoId), ["1", "2"])
    }

    func testCaseAndDiacriticInsensitiveMatching() {
        let items = [
            makeItem(id: "1", title: "Café Conversations in Paris", status: .ready),
            makeItem(id: "2", title: "SwiftUI Tips", status: .ready),
        ]

        XCTAssertEqual(LibrarySearchFilter.filter(items, query: "cafe").map(\.videoId), ["1"])
        XCTAssertEqual(LibrarySearchFilter.filter(items, query: "PARIS").map(\.videoId), ["1"])
        XCTAssertEqual(LibrarySearchFilter.filter(items, query: "swiftui").map(\.videoId), ["2"])
    }

    func testMultiWordAndMatchingIsOrderIndependent() {
        let items = [
            makeItem(id: "1", title: "Swift 6 Concurrency Deep Dive", status: .ready),
            makeItem(id: "2", title: "Swift Basics", status: .ready),
            makeItem(id: "3", title: "Concurrency in Rust", status: .away),
        ]

        XCTAssertEqual(
            LibrarySearchFilter.filter(items, query: "concurrency swift").map(\.videoId),
            ["1"]
        )
        XCTAssertEqual(
            LibrarySearchFilter.filter(items, query: "  swift   deep ").map(\.videoId),
            ["1"]
        )
    }

    func testExcludesSyncingQueuedAndRemovedStatuses() {
        let items = [
            makeItem(id: "ready", title: "Podcast Episode 1", status: .ready),
            makeItem(id: "away", title: "Podcast Episode 2", status: .away),
            makeItem(id: "syncing", title: "Podcast Episode 3", status: .syncing),
            makeItem(id: "queued", title: "Podcast Episode 4", status: .queued),
            makeItem(id: "removed", title: "Podcast Episode 5", status: .removed),
        ]

        XCTAssertEqual(
            LibrarySearchFilter.filter(items, query: "podcast").map(\.videoId),
            ["ready", "away"]
        )
    }

    func testChineseTitleMatching() {
        let items = [
            makeItem(id: "zh1", title: "英语精听：TED 演讲第一期", status: .ready),
            makeItem(id: "zh2", title: "日语新闻听力训练", status: .ready),
        ]

        XCTAssertEqual(
            LibrarySearchFilter.filter(items, query: "精听 ted").map(\.videoId),
            ["zh1"]
        )
        XCTAssertTrue(LibrarySearchFilter.filter(items, query: "不存在").isEmpty)
    }
}
