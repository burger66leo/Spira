import Foundation
import SpiraExtensionKit

/// Bundled and imported packages share authored metadata and language fallback.
extension NativeContentPackage {
    var displayTitle: String { package.manifest.localizedTitle(locale: LocalizationContext.locale.identifier) }
    var displaySummary: String { package.manifest.localizedSummary(locale: LocalizationContext.locale.identifier) }
}

extension ExtensionPackage {
    func matchesLibrarySearch(_ terms: [String], locale: Locale, applicationName: (String) -> String?) -> Bool {
        guard !terms.isEmpty else { return true }

        let language = locale.identifier
        var fields = [
            manifest.localizedTitle(locale: language),
            manifest.localizedTitle(locale: "en"),
            manifest.localizedSummary(locale: language)
        ]
        for bundleID in manifest.scope.bundleIdentifiers ?? [] {
            fields.append(bundleID)
            if let name = applicationName(bundleID) { fields.append(name) }
        }
        for gesture in gestures {
            fields.append(GestureSourceAdapter.localized(gesture.title, locale: language))
            fields.append(GestureSourceAdapter.localized(gesture.title, locale: "en"))
        }
        let kinds = Set(gestures.map(\.type))
        if kinds.contains(.edge) {
            fields.append(String(localized: L10n.Settings.edgeGestureSearchTerm))
            fields.append("edge gesture")
        }
        if kinds.contains(.dial) {
            fields.append(String(localized: L10n.Settings.dial))
            fields.append(ExtensionGesture.Kind.dial.rawValue)
        }
        return terms.allSatisfy { term in
            fields.contains { $0.range(of: term, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale) != nil }
        }
    }
}
