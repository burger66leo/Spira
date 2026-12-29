import Foundation

/// Persisted product selection. Keep `automatic` compatible with existing preferences.
enum AppLanguageMode: String, CaseIterable, Identifiable {
    case automatic
    case traditionalChinese = "zh-Hant"
    case simplifiedChinese = "zh-Hans"
    case japanese = "ja"
    case english = "en"
    case french = "fr"
    case italian = "it"
    case german = "de"
    case spanish = "es"

    var id: String { rawValue }
    var languageIdentifier: String? { self == .automatic ? nil : rawValue }
}

/// Foundation-only language identity. No release list, resources or preference IO.
/// Accept Foundation's underscore spelling at locale boundaries as well as BCP-47.
struct LocalizationLanguageIdentifier {
    private let language: Locale.Language

    init?(_ identifier: String) {
        let normalized = identifier.replacingOccurrences(of: "_", with: "-")
        let parts = normalized.split(separator: "-", omittingEmptySubsequences: false)
        func letter(_ value: UInt8) -> Bool { (65...90).contains(value) || (97...122).contains(value) }
        guard let first = parts.first, (2...8).contains(first.count), first.utf8.allSatisfy(letter),
              parts.allSatisfy({ (1...8).contains($0.count) && $0.utf8.allSatisfy { letter($0) || (48...57).contains($0) } }) else { return nil }
        language = Locale.Language(identifier: normalized)
    }

    func accepts(_ requested: Self) -> Bool {
        guard language.languageCode == requested.language.languageCode else { return false }
        if let script = language.script, script != requested.language.script { return false }
        if let region = language.region, region != requested.language.region { return false }
        return true
    }
}

/// Product rollout and fallback policy, independent of resources and preference storage.
enum SpiraLanguagePolicy {
    static let supportedIdentifiers = AppLanguageMode.allCases.compactMap(\.languageIdentifier)
    static let fallbackIdentifier = "en"

    /// Resolve in preference order, skipping unsupported languages. Chinese script takes
    /// precedence over region (e.g. zh-Hant-CN); bare zh follows Foundation's likely script.
    static func resolve(_ selection: String?, preferredLanguages: [String]) -> String {
        if let selection {
            return matching(selection) ?? fallbackIdentifier
        }
        return preferredLanguages.lazy.compactMap(matching).first ?? fallbackIdentifier
    }

    private static func matching(_ identifier: String) -> String? {
        guard let requested = LocalizationLanguageIdentifier(identifier) else { return nil }
        return supportedIdentifiers.first {
            LocalizationLanguageIdentifier($0)?.accepts(requested) == true
        }
    }
}
