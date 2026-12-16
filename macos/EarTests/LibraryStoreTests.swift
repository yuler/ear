import XCTest
@testable import Ear

@MainActor
final class LibraryStoreTests: XCTestCase {
    private var tempRoot: URL!
    private var paths: DataPaths!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ear-library-tests-\(UUID().uuidString)", isDirectory: true)
        let dataDir = tempRoot.appendingPathComponent("data", isDirectory: true)
        let downloadsDir = tempRoot.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: dataDir.appendingPathComponent("library", isDirectory: true), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: downloadsDir, withIntermediateDirectories: true)
        paths = DataPaths(dataDir: dataDir, defaultDownloadFolder: downloadsDir)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    func testTolerantDecodingOfLegacyAndFullEntries() throws {
        // Minimal legacy JSON missing optional fields
        let minimalJSON = """
        {
          "videoId": "dQw4w9WgXcQ",
          "title": "Legacy Video"
        }
        """
        let minimalURL = paths.entryMetaFile(videoId: "dQw4w9WgXcQ")
        try minimalJSON.write(to: minimalURL, atomically: true, encoding: .utf8)

        // Full desktop/CLI JSON with local poster + media
        let mediaURL = paths.videoFile(videoId: "abc12345678")
        try Data("mp4".utf8).write(to: mediaURL)
        let entryDir = paths.entryDir(videoId: "abc12345678")
        try FileManager.default.createDirectory(at: entryDir, withIntermediateDirectories: true)
        let posterURL = paths.posterFile(videoId: "abc12345678")
        try Data("jpg".utf8).write(to: posterURL)
        let captionsURL = paths.captionsFile(videoId: "abc12345678")
        try Data("[]".utf8).write(to: captionsURL)

        let fullJSON = """
        {
          "videoId": "abc12345678",
          "url": "https://www.youtube.com/watch?v=abc12345678",
          "title": "Full Video",
          "site": "YouTube",
          "state": "ready",
          "captionsPath": "\(captionsURL.path)",
          "videoPath": "\(mediaURL.path)",
          "durationMs": 125000,
          "quality": "720p",
          "subtitleLabel": "English",
          "subtitleIsAuto": false,
          "sizeBytes": 10485760,
          "createdAt": 1700000000000,
          "updatedAt": 1700000500000
        }
        """
        try fullJSON.write(to: paths.entryMetaFile(videoId: "abc12345678"), atomically: true, encoding: .utf8)

        // index.json must be ignored
        try "{}".write(to: paths.libraryRoot.appendingPathComponent("index.json"), atomically: true, encoding: .utf8)

        let store = LibraryStore(paths: paths)
        store.reload()

        XCTAssertEqual(store.entries.count, 2)
        let full = try XCTUnwrap(store.entry(for: "abc12345678"))
        XCTAssertEqual(full.state, .ready)
        XCTAssertEqual(full.formattedDuration, "2:05")
        XCTAssertEqual(full.formattedSize, "10.0 MB")
        XCTAssertEqual(store.resolvedPosterURL(for: full)?.path, posterURL.path)
        XCTAssertEqual(store.resolvedMediaURL(for: full)?.path, mediaURL.path)

        let legacy = try XCTUnwrap(store.entry(for: "dQw4w9WgXcQ"))
        XCTAssertEqual(legacy.title, "Legacy Video")
        XCTAssertEqual(legacy.url, "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
        XCTAssertEqual(legacy.state, .pending)
    }

    func testDeleteSingleAndBatchUpdatesArchiveAndMedia() throws {
        let vid1 = "vid11111111"
        let vid2 = "vid22222222"
        let vid3 = "vid33333333"

        for vid in [vid1, vid2, vid3] {
            let media = paths.videoFile(videoId: vid)
            try Data("video".utf8).write(to: media)
            let dir = paths.entryDir(videoId: vid)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let json = """
            {
              "videoId": "\(vid)",
              "title": "Video \(vid)",
              "state": "ready",
              "videoPath": "\(media.path)",
              "createdAt": 1000,
              "updatedAt": 1000
            }
            """
            try json.write(to: paths.entryMetaFile(videoId: vid), atomically: true, encoding: .utf8)
        }

        // Add a .video.part sidecar for vid1 to verify cleanup
        let partFile = paths.defaultDownloadFolder.appendingPathComponent("\(vid1).video.part")
        try Data("partial".utf8).write(to: partFile)

        let store = LibraryStore(paths: paths)
        store.reload()
        XCTAssertEqual(store.entries.count, 3)

        // Delete vid1 WITH media file
        store.delete(videoId: vid1, deleteMediaFile: true)
        XCTAssertEqual(store.entries.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.entryMetaFile(videoId: vid1).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.entryDir(videoId: vid1).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.videoFile(videoId: vid1).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: partFile.path))

        // Batch delete vid2 WITHOUT deleting media file
        store.delete(videoIds: [vid2], deleteMediaFile: false)
        XCTAssertEqual(store.entries.map(\.videoId), [vid3])
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths.videoFile(videoId: vid2).path))

        // Verify archive.jsonl has only vid3
        let archiveText = try String(contentsOf: paths.archiveFile, encoding: .utf8)
        let lines = archiveText.split(separator: "\n")
        XCTAssertEqual(lines.count, 1)
        let record = try JSONDecoder().decode(ArchiveRecord.self, from: Data(lines[0].utf8))
        XCTAssertEqual(record.videoId, vid3)
    }
}
