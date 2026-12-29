import Foundation

public enum AuthoringCompatibility {
    public static let sdkVersion = "1.0.0"
    public static let minimumHostVersion = "27.4.0"
    /// Offline preflight only; this does not connect to or grant control of an App.
    public static func diagnostics(_ package: ExtensionPackage, hostVersion: String) -> [ExtensionDiagnostic] {
        guard let required = SemanticVersion(package.manifest.minimumHostVersion),
              let actual = SemanticVersion(hostVersion), actual >= required else {
            return [.init(code: "host_version_required", path: "manifest.minimumHostVersion", message: "This package requires Spira \(package.manifest.minimumHostVersion) or later.")]
        }
        return []
    }
}
