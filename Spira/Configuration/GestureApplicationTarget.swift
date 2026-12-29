import Foundation

/// Matching is explicit: unique display names or exact bundle identifiers, never fuzzy aliases.
enum GestureApplicationTarget {
    static func matches(_ input: String, installed: [InstalledApplicationIdentity], configuration: SpiraConfiguration) -> [InstalledApplicationIdentity] {
        var identities = Dictionary(installed.map { ($0.bundleIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
        for profile in configuration.profiles {
            if let bundle = profile.bundleIdentifier, identities[bundle] == nil {
                identities[bundle] = .init(name: bundle, bundleIdentifier: bundle)
            }
        }
        if let exact = identities[input] { return [exact] }
        return identities.values.filter { $0.name.caseInsensitiveCompare(input) == .orderedSame }
            .sorted { $0.bundleIdentifier < $1.bundleIdentifier }
    }
}
