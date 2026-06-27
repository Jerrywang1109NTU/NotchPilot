import Foundation
import SwiftUI

/// Languages NotchPilot ships UI translations for. `rawValue` is persisted in UserDefaults.
enum AppLanguage: String, CaseIterable, Identifiable {
    case zh, en, ja, ko, es

    var id: String { rawValue }

    /// Native name shown in the language picker.
    var displayName: String {
        switch self {
        case .zh: return "中文"
        case .en: return "English"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .es: return "Español"
        }
    }

    /// Locale used for date/number formatting (e.g. the clock header weekday/month).
    var locale: Locale {
        switch self {
        case .zh: return Locale(identifier: "zh_CN")
        case .en: return Locale(identifier: "en_US")
        case .ja: return Locale(identifier: "ja_JP")
        case .ko: return Locale(identifier: "ko_KR")
        case .es: return Locale(identifier: "es_ES")
        }
    }

    /// Best match for the system's preferred language on first launch (else Chinese).
    static var systemDefault: AppLanguage {
        for pref in Locale.preferredLanguages {
            if pref.hasPrefix("zh") { return .zh }
            if pref.hasPrefix("ja") { return .ja }
            if pref.hasPrefix("ko") { return .ko }
            if pref.hasPrefix("es") { return .es }
            if pref.hasPrefix("en") { return .en }
        }
        return .zh
    }
}

/// UserDefaults key for the persisted UI language (file-scope so non-isolated readers can use it).
let appLanguageDefaultsKey = "appLanguage"

/// Drives the app's current UI language. Persisted to UserDefaults; views re-render via `.id`
/// on the language (see the root view) so switching is instant, no restart needed.
@MainActor
final class LocalizationManager: ObservableObject {
    static let shared = LocalizationManager()

    @Published var language: AppLanguage {
        didSet {
            guard language != oldValue else { return }
            UserDefaults.standard.set(language.rawValue, forKey: appLanguageDefaultsKey)
        }
    }

    private init() {
        let saved = UserDefaults.standard.string(forKey: appLanguageDefaultsKey).flatMap(AppLanguage.init(rawValue:))
        let resolved = saved ?? AppLanguage.systemDefault
        self.language = resolved
        // Make sure the free `L(_:)` reader (which consults UserDefaults) agrees from the first frame.
        UserDefaults.standard.set(resolved.rawValue, forKey: appLanguageDefaultsKey)
    }
}

/// Current language for the non-isolated `L(_:)` readers. Reads UserDefaults (cheap, in-memory)
/// so it's safe to call from any context — enum computed properties, off-main, or view bodies.
private var currentLanguage: AppLanguage {
    UserDefaults.standard.string(forKey: appLanguageDefaultsKey)
        .flatMap(AppLanguage.init(rawValue:)) ?? .zh
}

/// Localized UI string for `key` in the current language. Falls back to Chinese, then the key.
func L(_ key: String) -> String {
    let lang = currentLanguage
    return LocalizedStrings.table[lang]?[key]
        ?? LocalizedStrings.table[.zh]?[key]
        ?? key
}

/// Localized string template filled with `%@` runtime arguments.
func L(_ key: String, _ args: CVarArg...) -> String {
    String(format: L(key), locale: currentLanguage.locale, arguments: args)
}
