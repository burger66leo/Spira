import Observation
import AppKit
import SwiftUI
import SpiraExtensionKit

/// Resolves each application name and icon once, including missing applications. Never called from View.body.
@Observable
final class SettingsAppIconProvider {
    private(set) var names: [String: String] = [:]
    private(set) var images: [String: Image] = [:]
    @ObservationIgnored private var resolvedIDs: Set<String> = []

    func prepare(configuration: SpiraConfiguration) {
        let scopedIDs = configuration.sourceEntries.flatMap { $0.package.manifest.scope.bundleIdentifiers ?? [] }
        let launchIDs = configuration.actions.compactMap { action -> String? in
            if case .launchApplication(let id) = action.configuration { return id }; return nil
        }
        prepare(ids: configuration.profiles.compactMap(\.bundleIdentifier) + scopedIDs + launchIDs)
    }
    func prepare(ids values: [String]) {
        let ids = Set(values)
        var next = images
        for id in ids.subtracting(resolvedIDs) {
            resolvedIDs.insert(id)
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                names[id] = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
                next[id] = Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            }
        }
        if next.count != images.count { images = next }
    }

    var source: SettingsAppIcons {
        let snapshot = images
        let nameSnapshot = names
        return SettingsAppIcons(name: { nameSnapshot[$0] }, resolve: { snapshot[$0] })
    }
}


/// Installed application discovery belongs to helper composition, never to View.body or Profile routing.
enum SettingsApplicationCatalogProvider {
    @MainActor static func load(_ selectedIDs: [String]) async -> [SettingsApplication] {
        let identities = await InstalledApplicationCatalog.load(selectedIDs)
        return identities.map { SettingsApplication(name: $0.name, bundleIdentifier: $0.bundleIdentifier) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
