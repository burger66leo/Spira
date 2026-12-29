import Foundation

public struct ResolvedExtensionGesture: Equatable {
    public let definition: ExtensionGesture
    public let actions: [ExtensionAction]
}
public struct ExtensionPackageContent: Equatable {
    public let operations: [ExtensionAction]
    public let gestures: [ResolvedExtensionGesture]
    public let configurations: [ExtensionConfiguration]
}
extension ExtensionPackage {
    public func content() throws -> ExtensionPackageContent {
        let issues = ExtensionPackageValidator.validate(self)
        guard issues.isEmpty else { throw ExtensionPackageError(diagnostics: issues) }
        return resolvedContent()
    }
    func resolvedContent() -> ExtensionPackageContent {
        let byID = Dictionary(manifest.operations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return .init(operations: manifest.operations, gestures: gestures.map {
            .init(definition: $0, actions: $0.operationIDs.compactMap { byID[$0] })
        }, configurations: manifest.configurations)
    }
}
