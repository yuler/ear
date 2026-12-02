import Foundation

/// Resolves String Catalog (`Localizable.xcstrings`) entries using the in-app
/// language override from Settings, not only the system locale.
public enum LanguageManager {
    public static func string(_ key: String, language: AppLanguage) -> String {
        String(
            localized: String.LocalizationValue(stringLiteral: key),
            bundle: .main,
            locale: language.locale
        )
    }

    public static func format(_ key: String, language: AppLanguage, _ arguments: CVarArg...) -> String {
        let template = string(key, language: language)
        return String(format: template, locale: language.locale, arguments: arguments)
    }
}

extension AppLanguage {
    public var locale: Locale {
        switch self {
        case .zh: Locale(identifier: "zh-Hans")
        case .en: Locale(identifier: "en")
        }
    }

    public var displayName: String {
        switch self {
        case .zh: LanguageManager.string("language_name_zh", language: self)
        case .en: LanguageManager.string("language_name_en", language: self)
        }
    }
}
