import Foundation
import SpiraExtensionKit

enum GestureSourceAdapter {
    static func sourcePin(_ package: ExtensionPackage) throws -> PackageSourcePin {
        .init(packageID: package.manifest.id, packageVersion: package.manifest.version,
              contentHash: ConfigurationSnapshot.revision(for: try package.canonicalContentData()))
    }
    static func action(_ source: ExtensionAction, package: ExtensionPackage, locale: String) throws -> SpiraAction {
        var action = SpiraAction(id: source.id, name: source.name,
            appearance: .captured(item: source.icon, package: package.manifest, operation: true),
            configuration: try nativeConfiguration(source.configuration), isEnabled: source.isEnabled)
        action.scope = package.manifest.scope
        action.origin = .init(packageID: package.manifest.id, packageVersion: package.manifest.version, contentKind: .operation, contentID: source.id)
        action.title = source.title
        if let slot = source.slot {
            action.templateSlot = .init(id: action.id, title: localized(slot.title, locale: locale), summary: localized(slot.summary, locale: locale),
                provider: slot.provider, capability: slot.capability, required: slot.required)
        }
        return action
    }
    static func definitions(from package: ExtensionPackage, locale: String) throws -> [GestureSourceDefinition] {
        let content = try package.content(); let pin = try sourcePin(package)
        return try content.gestures.map { item in
            .init(reference: .init(source: pin, gestureID: item.definition.id), definition: item.definition,
                actions: try item.actions.map { try action($0, package: package, locale: locale) },
                scope: package.manifest.scope,
                appearance: .captured(item: item.definition.icon, package: package.manifest, operation: false), locale: locale)
        }
    }
    static func nativeConfiguration(_ source: ExtensionActionConfiguration) throws -> ActionConfiguration {
        switch source {
        case .volume: return .volume
        case .brightness: return .brightness
        case .windowLayout(let value): return .windowLayout(value)
        case .windowCommand(let value): return .windowCommand(value)
        case .localCommand(let executable, let arguments, let files): return .localCommand(executable: executable, arguments: arguments, requiredFiles: files)
        case .raycastCommand(let link): return .raycastCommand(link)
        case .macOSShortcut(let name): return .macOSShortcut(name)
        case .keyboardShortcut(let shortcut): return .keyboardShortcut(shortcut)
        case .launchApplication(let identifier): return .launchApplication(bundleIdentifier: identifier)
        case .openURL(let value): return .openURL(value)
        case .needsLocalSetup(let value):
            guard value == "raycastCommand" else { throw ExtensionDiagnostic(code: "unsupported_action", path: "configuration.type", message: "Unsupported local setup provider.") }
            return .needsLocalSetup(.raycastCommand)
        }
    }
    static func localized(_ values: [String: String], locale: String) -> String {
        let normalized = locale.replacingOccurrences(of: "_", with: "-")
        if let exact = values[normalized] { return exact }
        let key = SpiraLanguagePolicy.resolve(normalized, preferredLanguages: [])
        if let value = values[key] { return value }
        if let language = normalized.split(separator: "-").first, let value = values[String(language)] { return value }
        return values["en"] ?? ""
    }
}
