import Foundation
import Observation

/// Reactive localization store enabling live language switching without app restart.
/// Reads from the app's existing `en.lproj` / `zh-Hans.lproj` `Localizable.strings` bundles.
@MainActor
@Observable
public final class AppLocalization {
    public static let shared = AppLocalization()

    public private(set) var language: AppLanguage = .system
    public private(set) var bundle: Bundle = .main
    public private(set) var locale: Locale = .autoupdatingCurrent

    private init() {}

    public func update(language: AppLanguage) {
        self.language = language
        switch language {
        case .system:
            self.bundle = .main
            self.locale = .autoupdatingCurrent
        case .zhHans:
            self.bundle = Self.lprojBundle(for: "zh-Hans") ?? .main
            self.locale = Locale(identifier: "zh-Hans")
        case .en:
            self.bundle = Self.lprojBundle(for: "en") ?? .main
            self.locale = Locale(identifier: "en")
        }
    }

    public func string(_ key: String) -> String {
        let value = bundle.localizedString(forKey: key, value: nil, table: nil)
        if value == key, bundle != .main {
            return Bundle.main.localizedString(forKey: key, value: nil, table: nil)
        }
        return value
    }

    public func format(_ key: String, _ args: CVarArg...) -> String {
        let template = string(key)
        return String(format: template, locale: locale, arguments: args)
    }

    private static func lprojBundle(for code: String) -> Bundle? {
        if let path = Bundle.main.path(forResource: code, ofType: "lproj"),
           let b = Bundle(path: path) {
            return b
        }
        return nil
    }
}

/// Live-localized lookup that tracks `AppLocalization.shared` inside SwiftUI views.
@MainActor
public func L(_ key: String) -> String {
    AppLocalization.shared.string(key)
}

@MainActor
public func L(_ key: String, _ args: CVarArg...) -> String {
    let template = AppLocalization.shared.string(key)
    return String(format: template, locale: AppLocalization.shared.locale, arguments: args)
}
