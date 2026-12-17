import Foundation

public struct DiscoverItem: Identifiable, Codable, Equatable, Sendable {
    public var id: String { videoId }

    public let videoId: String
    public let title: String
    public let author: String?
    public let durationMs: Int64
    public let language: String
    public let level: String
    public let tags: [String]
    public let description: String?
    public let durationTier: Int?
    public let thumbnailUrl: String

    public init(
        videoId: String,
        title: String,
        author: String? = nil,
        durationMs: Int64,
        language: String,
        level: String,
        tags: [String] = [],
        description: String? = nil,
        durationTier: Int? = nil,
        thumbnailUrl: String? = nil
    ) {
        self.videoId = videoId
        self.title = title
        self.author = author
        self.durationMs = durationMs
        self.language = language
        self.level = level
        self.tags = tags
        self.description = description
        self.durationTier = durationTier
        self.thumbnailUrl = thumbnailUrl ?? YouTubeURLParser.defaultThumbnailURL(videoId: videoId)
    }

    public var youtubeURL: String {
        YouTubeURLParser.canonicalWatchURL(videoId: videoId)
    }

    public var formattedDuration: String {
        MediaFormatters.formatDuration(ms: durationMs)
    }
}

public struct DiscoverCatalogResponse: Codable, Equatable, Sendable {
    public let type: String?
    public let schemaVersion: Int
    public let updatedAt: String
    public let fromCache: Bool
    public let items: [DiscoverItem]

    public init(
        type: String? = "result",
        schemaVersion: Int = 1,
        updatedAt: String = "",
        fromCache: Bool = false,
        items: [DiscoverItem] = []
    ) {
        self.type = type
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.fromCache = fromCache
        self.items = items
    }
}

/// Pure helpers for parsing and filtering `ear discover --json` catalogs.
public enum DiscoverCatalog {
    public static let cefrLevels = ["A1", "A2", "B1", "B2", "C1"]
    public static let jlptLevels = ["N5", "N4", "N3", "N2", "N1"]

    /// Parses the JSON/NDJSON stdout emitted by `ear discover --json`.
    public static func parse(output: String) throws -> DiscoverCatalogResponse {
        let decoder = JSONDecoder()
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if let data = trimmed.data(using: .utf8),
           let direct = try? decoder.decode(DiscoverCatalogResponse.self, from: data) {
            return direct
        }
        // Fallback: scan NDJSON lines for the `"type": "result"` payload.
        for line in output.split(whereSeparator: \.isNewline).reversed() {
            let candidate = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
            guard candidate.hasPrefix("{"), let data = candidate.data(using: .utf8) else { continue }
            if let decoded = try? decoder.decode(DiscoverCatalogResponse.self, from: data) {
                return decoded
            }
        }
        throw EarCLIError.invalidJSON("No valid discover catalog payload found in output.")
    }

    /// Returns ordered unique language codes present in `items`.
    public static func availableLanguages(in items: [DiscoverItem]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in items where !item.language.isEmpty {
            if seen.insert(item.language).inserted {
                result.append(item.language)
            }
        }
        return result
    }

    /// Returns ordered level filters for the given language (CEFR for `en`, JLPT for `ja`).
    public static func availableLevels(in items: [DiscoverItem], language: String?) -> [String] {
        let scoped = language.map { lang in items.filter { $0.language == lang } } ?? items
        let present = Set(scoped.map(\.level))
        let canonicalOrder: [String]
        switch language {
        case "en":
            canonicalOrder = cefrLevels
        case "ja":
            canonicalOrder = jlptLevels
        default:
            canonicalOrder = cefrLevels + jlptLevels
        }
        let ordered = canonicalOrder.filter { present.contains($0) }
        let extras = present.subtracting(ordered).sorted()
        return ordered + extras
    }

    public static func filter(
        items: [DiscoverItem],
        language: String?,
        level: String?,
        searchQuery: String = ""
    ) -> [DiscoverItem] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            if let language, !language.isEmpty, item.language != language {
                return false
            }
            if let level, !level.isEmpty, item.level != level {
                return false
            }
            if !query.isEmpty {
                let haystacks = [
                    item.title,
                    item.author ?? "",
                    item.description ?? "",
                    item.level,
                    item.tags.joined(separator: " "),
                ]
                if !haystacks.contains(where: { $0.lowercased().contains(query) }) {
                    return false
                }
            }
            return true
        }
    }

    public static func languageLabel(for code: String) -> String {
        switch code {
        case "en": return "English"
        case "ja": return "日本語"
        default: return code.uppercased()
        }
    }
}
