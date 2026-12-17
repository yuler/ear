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
        didSet { defaults.set(language.rawValue, forKey: Keys.language) }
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
    }

    public func effectiveDownloadFolder(paths: DataPaths) -> URL {
        paths.mediaRoot(downloadFolder: downloadFolder.isEmpty ? nil : downloadFolder)
    }
}
