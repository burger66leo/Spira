import AppKit
import Foundation

/// Shared identity discovery. Icons and UI records remain owned by Settings composition.
enum InstalledApplicationCatalog {
    @MainActor static func displayName(for bundle: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return bundle }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
    @MainActor static func load(_ selectedIDs: [String]) async -> [InstalledApplicationIdentity] {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier)
        let task = Task.detached(priority: .userInitiated) {
            let manager = FileManager.default
            let roots = [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/System/Applications"),
                         manager.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
            var records: [String: InstalledApplicationIdentity] = [:]
            for root in roots {
                guard let files = manager.enumerator(at: root, includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
                for case let url as URL in files {
                    guard !Task.isCancelled else { return records }
                    guard url.pathExtension == "app", let id = Bundle(url: url)?.bundleIdentifier, records[id] == nil else { continue }
                    records[id] = .init(name: manager.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""), bundleIdentifier: id)
                }
            }
            return records
        }
        var records = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
        guard !Task.isCancelled else { return [] }
        for id in selectedIDs + running where records[id] == nil {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                records[id] = .init(name: FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""), bundleIdentifier: id)
            }
        }
        return records.values.sorted { $0.bundleIdentifier < $1.bundleIdentifier }
    }
}
