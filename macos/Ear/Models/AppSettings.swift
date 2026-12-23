import Observation
import SwiftUI

public enum VideoQualityPreset: String, CaseIterable, Identifiable, Sendable {
    case q1080p = "1080p"
    case q720p = "720p"
    case q480p = "480p"
    case q360p = "360p"
    case audio = "audio"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .q1080p: return "1080p"
        case .q720p: return "720p"
        case .q480p: return "480p"
        case .q360p: return "360p"
        case .audio: return "Audio (M4A)"
        }
    }
}

public enum AppAppearance: String, CaseIterable, Identifiable, Sendable {
    case system
    case dark
    case light

    public var id: String { rawValue }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case zhHans = "zh-Hans"
    case en

    public var id: String { rawValue }
}

/// Persistent app preferences stored in `UserDefaults`.
@MainActor
@Observable
public final class AppSettings {
    private enum Keys {
        static let downloadFolder = "ear.downloadFolder"
        static let defaultQuality = "ear.defaultQuality"
        static let clipboardAutoDetect = "ear.clipboardAutoDetect"
        static let appearance = "ear.appearance"
        static let language = "ear.language"
        static let subtitleBlockerEnabled = "ear.subtitleBlockerEnabled"
        static let subtitleBlockerDefaultRect = "ear.subtitleBlockerDefaultRect"
        static let subtitleBlockerRectsByVideo = "ear.subtitleBlockerRectsByVideo"
        static let showBilingualSubtitles = "ear.showBilingualSubtitles"
        static let sentenceLengthPreset = "ear.sentenceLengthPreset"
        static let showSubtitlesPanel = "ear.showSubtitlesPanel"
        static let mirrorEnabled = "ear.mirrorEnabled"
        static let defaultSecondarySubtitleLang = "ear.defaultSecondarySubtitleLang"
        static let subtitleBlockerIntensity = "ear.subtitleBlockerIntensity"
        static let cliPromptDismissed = "ear.cliPromptDismissed"
        static let starredWordsPrefix = "ear.starredWords."
    }

    private let defaults: UserDefaults

    public var downloadFolder: String {
        didSet { defaults.set(downloadFolder, forKey: Keys.downloadFolder) }
    }

    public var defaultQuality: VideoQualityPreset {
        didSet { defaults.set(defaultQuality.rawValue, forKey: Keys.defaultQuality) }
    }

    public var clipboardAutoDetect: Bool {
        didSet { defaults.set(clipboardAutoDetect, forKey: Keys.clipboardAutoDetect) }
    }

    public var appearance: AppAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    public var language: AppLanguage {
        didSet {
            defaults.set(language.rawValue, forKey: Keys.language)
            Self.applyLanguage(language, defaults: defaults)
            AppLocalization.shared.update(language: language)
        }
    }

    public var subtitleBlockerIntensity: Double {
        didSet {
            let clamped = max(10, min(100, subtitleBlockerIntensity))
            if clamped != subtitleBlockerIntensity {
                subtitleBlockerIntensity = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.subtitleBlockerIntensity)
        }
    }

    public var cliPromptDismissed: Bool {
        didSet { defaults.set(cliPromptDismissed, forKey: Keys.cliPromptDismissed) }
    }

    public var subtitleBlockerEnabled: Bool {
        didSet { defaults.set(subtitleBlockerEnabled, forKey: Keys.subtitleBlockerEnabled) }
    }

    public var subtitleBlockerDefaultRect: SubtitleBlockerRect {
        didSet {
            if let data = try? JSONEncoder().encode(subtitleBlockerDefaultRect) {
                defaults.set(data, forKey: Keys.subtitleBlockerDefaultRect)
            }
        }
    }

    public var subtitleBlockerRectsByVideo: [String: SubtitleBlockerRect] {
        didSet {
            if let data = try? JSONEncoder().encode(subtitleBlockerRectsByVideo) {
                defaults.set(data, forKey: Keys.subtitleBlockerRectsByVideo)
            }
        }
    }

    public var showBilingualSubtitles: Bool {
        didSet { defaults.set(showBilingualSubtitles, forKey: Keys.showBilingualSubtitles) }
    }

    public var sentenceLengthPreset: SentenceLengthPreset {
        didSet { defaults.set(sentenceLengthPreset.rawValue, forKey: Keys.sentenceLengthPreset) }
    }

    public var showSubtitlesPanel: Bool {
        didSet { defaults.set(showSubtitlesPanel, forKey: Keys.showSubtitlesPanel) }
    }

    public var mirrorEnabled: Bool {
        didSet { defaults.set(mirrorEnabled, forKey: Keys.mirrorEnabled) }
    }

    public var defaultSecondarySubtitleLang: String {
        didSet { defaults.set(defaultSecondarySubtitleLang, forKey: Keys.defaultSecondarySubtitleLang) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.downloadFolder = defaults.string(forKey: Keys.downloadFolder) ?? ""
        self.defaultQuality = VideoQualityPreset(
            rawValue: defaults.string(forKey: Keys.defaultQuality) ?? ""
        ) ?? .q720p
        if defaults.object(forKey: Keys.clipboardAutoDetect) == nil {
            self.clipboardAutoDetect = true
        } else {
            self.clipboardAutoDetect = defaults.bool(forKey: Keys.clipboardAutoDetect)
        }
        self.appearance = AppAppearance(
            rawValue: defaults.string(forKey: Keys.appearance) ?? ""
        ) ?? .dark
        self.language = AppLanguage(
            rawValue: defaults.string(forKey: Keys.language) ?? ""
        ) ?? .system
        self.subtitleBlockerEnabled = defaults.bool(forKey: Keys.subtitleBlockerEnabled)
        if let rectData = defaults.data(forKey: Keys.subtitleBlockerDefaultRect),
           let decoded = try? JSONDecoder().decode(SubtitleBlockerRect.self, from: rectData) {
            self.subtitleBlockerDefaultRect = SubtitleBlockerMath.clamped(decoded)
        } else {
            self.subtitleBlockerDefaultRect = .defaultRect
        }
        if let mapData = defaults.data(forKey: Keys.subtitleBlockerRectsByVideo),
           let decoded = try? JSONDecoder().decode([String: SubtitleBlockerRect].self, from: mapData) {
            self.subtitleBlockerRectsByVideo = decoded
        } else {
            self.subtitleBlockerRectsByVideo = [:]
        }
        if defaults.object(forKey: Keys.showBilingualSubtitles) == nil {
            self.showBilingualSubtitles = true
        } else {
            self.showBilingualSubtitles = defaults.bool(forKey: Keys.showBilingualSubtitles)
        }
        self.sentenceLengthPreset = SentenceLengthPreset(
            rawValue: defaults.string(forKey: Keys.sentenceLengthPreset) ?? ""
        ) ?? .short
        if defaults.object(forKey: Keys.showSubtitlesPanel) == nil {
            self.showSubtitlesPanel = true
        } else {
            self.showSubtitlesPanel = defaults.bool(forKey: Keys.showSubtitlesPanel)
        }
        self.mirrorEnabled = defaults.bool(forKey: Keys.mirrorEnabled)
        self.defaultSecondarySubtitleLang = defaults.string(forKey: Keys.defaultSecondarySubtitleLang) ?? "zh-Hans"
        if defaults.object(forKey: Keys.subtitleBlockerIntensity) == nil {
            self.subtitleBlockerIntensity = 55
        } else {
            self.subtitleBlockerIntensity = max(10, min(100, defaults.double(forKey: Keys.subtitleBlockerIntensity)))
        }
        self.cliPromptDismissed = defaults.bool(forKey: Keys.cliPromptDismissed)
        Self.applyLanguage(language, defaults: defaults)
        AppLocalization.shared.update(language: language)
    }

    public func starredWords(for videoId: String) -> [Int: Set<String>] {
        guard let data = defaults.data(forKey: Keys.starredWordsPrefix + videoId),
              let decoded = try? JSONDecoder().decode([String: [String]].self, from: data) else {
            return [:]
        }
        var result: [Int: Set<String>] = [:]
        for (k, v) in decoded {
            if let idx = Int(k), !v.isEmpty {
                result[idx] = Set(v)
            }
        }
        return result
    }

    public func setStarredWords(_ map: [Int: Set<String>], for videoId: String) {
        var encodable: [String: [String]] = [:]
        for (k, v) in map where !v.isEmpty {
            encodable[String(k)] = Array(v).sorted()
        }
        if let data = try? JSONEncoder().encode(encodable) {
            defaults.set(data, forKey: Keys.starredWordsPrefix + videoId)
        }
    }

    public func blockerRect(for videoId: String) -> SubtitleBlockerRect {
        subtitleBlockerRectsByVideo[videoId] ?? subtitleBlockerDefaultRect
    }

    public func setBlockerRect(_ rect: SubtitleBlockerRect, for videoId: String) {
        let clamped = SubtitleBlockerMath.clamped(rect)
        subtitleBlockerRectsByVideo[videoId] = clamped
        subtitleBlockerDefaultRect = clamped
    }

    public func resetBlockerRect(for videoId: String) {
        subtitleBlockerRectsByVideo.removeValue(forKey: videoId)
        subtitleBlockerDefaultRect = .defaultRect
    }

    public func effectiveDownloadFolder(paths: DataPaths) -> URL {
        paths.mediaRoot(downloadFolder: downloadFolder.isEmpty ? nil : downloadFolder)
    }

    /// Persist the in-app language choice for the next launch.
    /// `String(localized:)` follows `AppleLanguages`, which macOS reads at launch.
    static func applyLanguage(_ language: AppLanguage, defaults: UserDefaults) {
        switch language {
        case .system:
            defaults.removeObject(forKey: "AppleLanguages")
        case .zhHans, .en:
            defaults.set([language.rawValue], forKey: "AppleLanguages")
        }
    }
}
