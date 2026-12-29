import Foundation
import SpiraExtensionKit

/// Advanced input stays separate from the saved link until every option validates.
struct RaycastEditorDraft: Equatable {
    var launchType = ""
    var argumentsJSON = ""
    var contextJSON = ""
    var includesFallbackText = false
    var fallbackText = ""

    init(link: String) {
        guard let parsed = try? RaycastDeeplink(link), let options = try? parsed.launchOptions else { return }
        launchType = options.launchType ?? ""
        argumentsJSON = options.argumentsJSON ?? ""
        contextJSON = options.contextJSON ?? ""
        includesFallbackText = options.fallbackText != nil
        fallbackText = options.fallbackText ?? ""
    }

    func replacingOptions(in link: String) throws -> String {
        try RaycastDeeplink(link).replacingOptions(.init(
            launchType: launchType.isEmpty ? nil : launchType,
            argumentsJSON: argumentsJSON.isEmpty ? nil : argumentsJSON,
            contextJSON: contextJSON.isEmpty ? nil : contextJSON,
            fallbackText: includesFallbackText ? fallbackText : nil))
    }

    static func suggestedName(for link: String) -> String? {
        guard let parsed = try? RaycastDeeplink(link) else { return nil }
        return parsed.commandName.replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ").capitalized
    }
}
