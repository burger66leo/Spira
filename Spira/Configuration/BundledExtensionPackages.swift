import SpiraExtensionIO
import Foundation
import SpiraExtensionKit

private final class BundledExtensionBundleToken: NSObject {}

/// Immutable app/test/preview resources use the public loader and validator, like author folders.
/// Never fall back to the checkout or synthesize a recipe when a packaged resource is missing.
enum AppPackageResources {
    static let resolve = required("resolve")
    static let values = required("values")
    static let windows = required("windows")
    static let shortcuts = required("shortcuts")
    static let raycast = required("raycast")
    static let caldays = required("caldays")
    static let affinity = required("affinity")
    static let codex = required("codex")
    static let finder = required("finder")
    static let starter = required("starter")
    static let safari = required("safari")
    static var initialPackages: [ExtensionPackage] { [windows, values, shortcuts, starter] }
    /// Delivery candidates, independent of saved sources and applied uses.
    static var allPackages: [ExtensionPackage] { initialPackages + [finder, safari, resolve, raycast, caldays, affinity, codex] }
    static var initialGestures: [GestureSourceDefinition] {
        try! initialPackages.flatMap { try GestureSourceAdapter.definitions(from: $0, locale: LocalizationContext.locale.identifier) }
    }

    static func gestureReference(packageID: String, gestureID: String) -> GestureSourceReference {
        let package = allPackages.first { $0.manifest.id == packageID }!
        return .init(source: try! GestureSourceAdapter.sourcePin(package), gestureID: gestureID)
    }

    static var resourceRoot: URL {
        Bundle(for: BundledExtensionBundleToken.self).resourceURL!
            .appendingPathComponent("Extensions", isDirectory: true)
    }
    static func load(from folder: URL) throws -> ExtensionPackage {
        let package = try ExtensionPackageLoader.load(from: folder)
        let issues = ExtensionPackageValidator.validate(package)
        guard issues.isEmpty else { throw ExtensionPackageError(diagnostics: issues) }
        return package
    }
    private static func required(_ name: String) -> ExtensionPackage {
        do { return try load(from: resourceRoot.appendingPathComponent(name, isDirectory: true)) }
        catch { preconditionFailure("Invalid bundled JSON package \(name): \(error)") }
    }
}
