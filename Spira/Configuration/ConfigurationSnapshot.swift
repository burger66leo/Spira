import Foundation
import CryptoKit

/// Storage reports typed failures; localization belongs to the presentation boundary.
enum ConfigurationStorageError: Error {
    case conflict
    case externalChange
    case documentTooLarge
    case loadFailed(Error)
    case saveFailed(Error)
}

/// One coherent configuration read, shared by Settings and developer automation.
struct ConfigurationSnapshot {
    let configuration: SpiraConfiguration
    let loadError: ConfigurationStorageError?
    let data: Data
    let revision: String

    init(configuration: SpiraConfiguration, loadError: ConfigurationStorageError?) throws {
        self.configuration = configuration
        self.loadError = loadError
        let encoded = try Self.encode(configuration)
        data = encoded
        revision = Self.revision(for: encoded)
    }

    static func encode(_ configuration: SpiraConfiguration) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(configuration)
    }
    /// The actual disk representation must obey the same budget as future reads.
    static func encodeForStorage(_ configuration: SpiraConfiguration) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(configuration)
        guard data.count <= ConfigurationDocumentLimit.maximumBytes else { throw ConfigurationStorageError.documentTooLarge }
        return data
    }
    static func revision(for data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
