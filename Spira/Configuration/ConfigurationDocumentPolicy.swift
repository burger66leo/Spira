import Foundation

enum ConfigurationOperationError: Error, LocalizedError {
    case invalidFormat, tooLarge, stalePreview
    var errorDescription: String? {
        switch self {
        case .invalidFormat: String(localized: L10n.System.invalidFile)
        case .tooLarge: String(localized: L10n.System.fileTooLarge)
        case .stalePreview: String(localized: L10n.Settings.settingsChanged)
        }
    }
}

/// Document payload budget; transport envelopes keep their separate framing limits.
enum ConfigurationDocumentLimit {
    static let maximumBytes = 2_000_000
    static func validate(_ data: Data) throws {
        guard data.count <= maximumBytes else { throw ConfigurationOperationError.tooLarge }
    }
}
