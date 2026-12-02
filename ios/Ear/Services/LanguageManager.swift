import Foundation

/// Resolves `Localizable` strings using the in-app language override from Settings.
/// Looks up `*.lproj/Localizable.strings` (not system locale alone), so Settings → Language
/// switches copy immediately even when the OS language differs.
public enum LanguageManager {
    public static func string(_ key: String, language: AppLanguage) -> String {
        localizationBundle(for: language)
            .localizedString(forKey: key, value: key, table: "Localizable")
    }

    public static func format(_ key: String, language: AppLanguage, _ arguments: CVarArg...) -> String {
        let template = string(key, language: language)
        return String(format: template, locale: language.locale, arguments: arguments)
    }

    /// `String(localized:bundle:locale:)` still follows the preferred language of
    /// `Bundle.main`, so an in-app override is ignored on an English simulator.
    /// Look up the compiled language `.lproj` instead.
    private static func localizationBundle(for language: AppLanguage) -> Bundle {
        let name = language.localizationCode
        let lprojURL = Bundle.main.bundleURL.appendingPathComponent("\(name).lproj", isDirectory: true)
        if FileManager.default.fileExists(atPath: lprojURL.path),
           let bundle = Bundle(url: lprojURL) {
            return bundle
        }
        if let path = Bundle.main.path(forResource: name, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        return .main
    }
}

extension AppLanguage {
    public var localizationCode: String {
        switch self {
        case .zh: "zh-Hans"
        case .en: "en"
        }
    }

    public var locale: Locale {
        Locale(identifier: localizationCode)
    }

    public var displayName: String {
        switch self {
        case .zh: LanguageManager.string("language_name_zh", language: self)
        case .en: LanguageManager.string("language_name_en", language: self)
        }
    }
}
