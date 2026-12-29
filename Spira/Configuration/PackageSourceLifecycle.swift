import Foundation
import SpiraExtensionKit

/// The sole stored source value. Acquisition is assigned by host admission, never author metadata.
struct PackageSourceEntry: Codable, Equatable {
    enum Acquisition: String, Codable { case appResource, externalFile }
    var package: ExtensionPackage
    let acquisition: Acquisition
    private enum CodingKeys: String, CodingKey { case package, acquisition }
    init(package: ExtensionPackage, acquisition: Acquisition) { self.package = package; self.acquisition = acquisition }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["package", "acquisition"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        package = try ExtensionPackage(storedSourceFrom: c.superDecoder(forKey: .package))
        acquisition = try c.decode(Acquisition.self, forKey: .acquisition)
    }
}

/// Source admission, replacement and removal participate in the existing configuration CAS.
/// Public exports deliberately remain detached snapshots; private backups retain this data.
enum PackageSourceLifecycle {
    static func check(_ package: ExtensionPackage, replacing previous: ExtensionPackage?) throws {
        if let issue = ExtensionPackageValidator.validate(package).first { throw issue }
        guard let previous else { return }
        if try previous.canonicalContentData() == package.canonicalContentData() { return }
        guard previous.manifest.id == package.manifest.id,
              let old = SemanticVersion(previous.manifest.version), let new = SemanticVersion(package.manifest.version), old < new else {
            throw ExtensionDiagnostic(code: "version_conflict", path: "manifest.version", message: "Source replacement requires a newer package version.")
        }
    }
    static func storing(_ package: ExtensionPackage, in previous: SpiraConfiguration, acquisition: PackageSourceEntry.Acquisition = .externalFile) throws -> SpiraConfiguration {
        guard acquisition == .appResource || !package.manifest.id.hasPrefix("app.spira.") else {
            throw ExtensionDiagnostic(code: "reserved_package_identity", path: "manifest.id", message: "Official package identity requires an App resource.")
        }
        try check(package, replacing: previous.sourcePackages.first { $0.manifest.id == package.manifest.id })
        if let old = previous.sourcePackages.first(where: { $0.manifest.id == package.manifest.id }),
           try old.canonicalContentData() == package.canonicalContentData() { return previous }
        var next = previous
        next.sourceEntries.removeAll { $0.package.manifest.id == package.manifest.id }
        next.sourceEntries.append(.init(package: package, acquisition: acquisition))
        return next
    }
    static func removing(_ id: String, from configuration: SpiraConfiguration) -> SpiraConfiguration {
        var next = configuration
        next.sourceEntries.removeAll { $0.package.manifest.id == id }
        return next
    }
    static func validate(_ configuration: SpiraConfiguration) throws {
        guard Set(configuration.sourcePackages.map { $0.manifest.id }).count == configuration.sourceEntries.count else { throw ConfigurationOperationError.invalidFormat }
        for entry in configuration.sourceEntries {
            try check(entry.package, replacing: nil)
            guard entry.acquisition == .appResource || !entry.package.manifest.id.hasPrefix("app.spira.") else { throw ConfigurationOperationError.invalidFormat }
        }
    }
}
