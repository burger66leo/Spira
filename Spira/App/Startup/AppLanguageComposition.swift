import Foundation

/// App composition applies the selected language to all live presentation surfaces.
@MainActor enum AppLanguageComposition {
    static func apply(_ mode: AppLanguageMode) {
        LocalizationContext.language.languageIdentifier = mode.languageIdentifier
    }
}
