import Foundation

enum ConfigurationError: Error, Equatable {
    case unsupportedVersion(Int)
    case invalid(String)
    case localized(ConfigurationIssue)


}
