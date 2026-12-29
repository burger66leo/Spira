import Foundation

/// Read persisted language only at live composition boundaries.
enum AppLanguagePreferences {
    static func load(preferences: PreferenceStore = .init()) -> AppLanguageMode {
        preferences.enumValue(.language, as: AppLanguageMode.self)
    }
}
