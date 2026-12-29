import Foundation

extension ConfigurationStorageError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .documentTooLarge: String(localized: L10n.System.fileTooLarge)
        case .externalChange: String(localized: L10n.System.configurationChangedOnDisk)
        case .conflict: String(localized: L10n.Settings.settingsChanged)
        case .loadFailed(let error): String(localized: L10n.System.loadFailed(error.localizedDescription))
        case .saveFailed(let error): String(localized: L10n.System.saveFailed(error.localizedDescription))
        }
    }
}

extension PreferenceError: LocalizedError {
    var errorDescription: String? { String(localized: L10n.Settings.rejectedChange) }
}
