import Foundation

struct InstalledApplicationIdentity: Codable, Equatable, Sendable {
    var name: String
    var bundleIdentifier: String
}
