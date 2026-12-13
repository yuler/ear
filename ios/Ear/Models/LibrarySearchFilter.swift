import Foundation

public enum LibrarySearchFilter {
    /// Splits a search query into trimmed, non-empty whitespace-delimited tokens.
    public static func tokens(from query: String) -> [String] {
        query
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
    }

    /// Returns true when `query` contains at least one non-whitespace token.
    public static func hasActiveQuery(_ query: String) -> Bool {
        !tokens(from: query).isEmpty
    }

    /// Returns whether `title` matches every token in `query` (case- and diacritic-insensitive).
    public static func matches(title: String, query: String) -> Bool {
        let queryTokens = tokens(from: query)
        guard !queryTokens.isEmpty else { return true }
        return queryTokens.allSatisfy { token in
            title.range(
                of: token,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) != nil
        }
    }

    /// Filters library items (`ready` and `away` only) whose title matches every token in `query`.
    public static func filter(_ items: [MirrorItemView], query: String) -> [MirrorItemView] {
        let searchable = items.filter { $0.status == .ready || $0.status == .away }
        let queryTokens = tokens(from: query)
        guard !queryTokens.isEmpty else { return searchable }
        return searchable.filter { item in
            queryTokens.allSatisfy { token in
                item.title.range(
                    of: token,
                    options: [.caseInsensitive, .diacriticInsensitive]
                ) != nil
            }
        }
    }
}
