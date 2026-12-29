import Foundation
import SpiraExtensionKit
import SpiraExtensionIO

// A standalone consumer of the stable author API. No App source or private imports.
let path = CommandLine.arguments.dropFirst().first ?? "Examples/WindowHalves"
let package = try ExtensionPackageLoader.load(from: URL(fileURLWithPath: path))
let diagnostics = ExtensionPackageValidator.validate(package)
    + AuthoringCompatibility.diagnostics(package, hostVersion: AuthoringCompatibility.minimumHostVersion)
guard diagnostics.isEmpty else { throw ExtensionPackageError(diagnostics: diagnostics) }
let encoded = try JSONEncoder().encode(package)
let decoded = try JSONDecoder().decode(ExtensionPackage.self, from: encoded)
precondition(decoded == package)
let content = try decoded.content()
if let palette = decoded.manifest.palette {
    let pair: AppearancePalette = try JSONDecoder().decode(AppearancePalette.self, from: JSONEncoder().encode(palette))
    precondition(pair == palette)
}
for operation in content.operations {
    if let icon = operation.icon {
        let roundTrip = try JSONDecoder().decode(ExtensionIcon.self, from: JSONEncoder().encode(icon))
        precondition(roundTrip == icon)
        if case .svg(let svg) = icon { precondition(!svg.paths.isEmpty && !svg.source.isEmpty) }
    }
}
for resolved: ResolvedExtensionGesture in content.gestures {
    let authored: ExtensionGesture = resolved.definition
    let actions: [ExtensionAction] = resolved.actions
    precondition(authored.operationIDs == actions.map(\.id))
    let roundTripped = try JSONDecoder().decode(ExtensionGesture.self, from: JSONEncoder().encode(authored))
    precondition(roundTripped == authored)
}
print("Validated author consumer: \(decoded.manifest.id) · \(content.operations.count) operations, \(content.gestures.count) gestures, \(content.configurations.count) App configurations")
