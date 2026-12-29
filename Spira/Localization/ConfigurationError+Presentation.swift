import Foundation

extension ConfigurationError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version): String(localized: L10n.System.unsupportedVersion(version))
        case .invalid(let reason): reason
        case .localized(let issue): String(localized: issue.resource)
        }
    }
}
