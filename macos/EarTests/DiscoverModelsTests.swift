import XCTest
@testable import Ear

final class DiscoverModelsTests: XCTestCase {
    func testParseDiscoverCatalogJSONAndFilter() throws {
        let json = """
        {
          "type": "result",
          "schemaVersion": 1,
          "updatedAt": "2026-04-01",
          "fromCache": true,
          "items": [
            {
              "videoId": "abc12345678",
              "title": "Everyday English Podcast",
              "author": "BBC Learning",
              "durationMs": 360000,
              "language": "en",
              "level": "B1",
              "tags": ["podcast", "daily"],
              "description": "Conversational listening practice",
              "durationTier": 5,
              "thumbnailUrl": "https://i.ytimg.com/vi/abc12345678/hqdefault.jpg"
            },
            {
              "videoId": "xyz98765432",
              "title": "日本語ニュース",
              "author": "NHK Easy",
              "durationMs": 600000,
              "language": "ja",
              "level": "N3",
              "tags": ["news"],
              "description": "Japanese listening",
              "durationTier": 10,
              "thumbnailUrl": "https://i.ytimg.com/vi/xyz98765432/hqdefault.jpg"
            },
            {
              "videoId": "def11112222",
              "title": "TED Talk on AI",
              "author": "TED",
              "durationMs": 900000,
              "language": "en",
              "level": "C1",
              "tags": ["tech"],
              "description": "Advanced listening",
              "durationTier": 10,
              "thumbnailUrl": "https://i.ytimg.com/vi/def11112222/hqdefault.jpg"
            }
          ]
        }
        """

        let catalog = try DiscoverCatalog.parse(output: json)
        XCTAssertEqual(catalog.schemaVersion, 1)
        XCTAssertEqual(catalog.fromCache, true)
        XCTAssertEqual(catalog.items.count, 3)
        XCTAssertEqual(DiscoverCatalog.availableLanguages(in: catalog.items), ["en", "ja"])
        XCTAssertEqual(DiscoverCatalog.availableLevels(in: catalog.items, language: "en"), ["B1", "C1"])
        XCTAssertEqual(DiscoverCatalog.availableLevels(in: catalog.items, language: "ja"), ["N3"])

        let enOnly = DiscoverCatalog.filter(items: catalog.items, language: "en", level: nil)
        XCTAssertEqual(enOnly.count, 2)

        let b1Only = DiscoverCatalog.filter(items: catalog.items, language: "en", level: "B1")
        XCTAssertEqual(b1Only.map(\.videoId), ["abc12345678"])

        let searched = DiscoverCatalog.filter(items: catalog.items, language: nil, level: nil, searchQuery: "nhk")
        XCTAssertEqual(searched.map(\.videoId), ["xyz98765432"])
    }
}
