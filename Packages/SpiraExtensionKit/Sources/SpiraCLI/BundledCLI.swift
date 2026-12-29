#if SPIRA_APP_CLI
import Foundation
import Darwin

struct BundledCLI {
    static let bundleIdentifier = "tw.com.prizm.spira"
    let app: URL
    let executable: URL
    let version: String
    let build: String
    private struct EmbeddedIdentity: Decodable {
        let status: String
        let schemaVersion: Int
        let sourceRevision: String
        let sourceContentSHA256: String
        let dirty: Bool
        let target: String
        let version: String
        let build: String
    }
    var buildIdentity: [String: Any] {
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Resources/SpiraBuildIdentity.json")),
              let identity = try? JSONDecoder().decode(EmbeddedIdentity.self, from: data),
              identity.status == "available", identity.schemaVersion == 1, !identity.sourceRevision.isEmpty,
              !identity.target.isEmpty, !identity.version.isEmpty, !identity.build.isEmpty,
              identity.sourceContentSHA256.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil,
              let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return ["status": "unavailable"] }
        return value
    }
    var schemas: URL { app.appendingPathComponent("Contents/Resources/CLI/Schemas") }

    static func current() throws -> Self {
        var size: UInt32 = 0
        _NSGetExecutablePath(nil, &size)
        var buffer = [CChar](repeating: 0, count: Int(size))
        guard _NSGetExecutablePath(&buffer, &size) == 0 else { throw invalid() }
        let executable = canonical(URL(fileURLWithPath: String(cString: buffer)))
        let app = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard executable.path == app.appendingPathComponent("Contents/Helpers/spira").path,
              app.pathExtension == "app",
              let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")), format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == bundleIdentifier,
              let version = info["CFBundleShortVersionString"] as? String,
              let build = info["CFBundleVersion"] as? String else { throw invalid() }
        return Self(app: app, executable: executable, version: version, build: build)
    }
    // realpath retains the same /private/var spelling for both live and not-yet-created paths.
    static func canonical(_ url: URL) -> URL { CommandEntryInstallation.canonical(url) }
    private static func invalid() -> CLIError {
        CLIError(code: "cli.invalid_bundle", path: "app", message: "Run the author CLI inside its Spira.app bundle.")
    }
}
#endif

/// The standalone executable has no App resource and never substitutes checkout metadata.
enum CLIDistributionIdentity {
    static var current: [String: Any] {
        #if SPIRA_APP_CLI
        return (try? BundledCLI.current().buildIdentity) ?? ["status": "unavailable"]
        #else
        return ["status": "unavailable"]
        #endif
    }
}
