import Foundation
import SpiraExtensionKit

struct PackageSourcePin: Codable, Equatable, Hashable {
    let packageID: String
    let packageVersion: String
    let contentHash: String
    private enum CodingKeys: String, CodingKey { case packageID, packageVersion, contentHash }
    init(packageID: String, packageVersion: String, contentHash: String) {
        self.packageID = packageID; self.packageVersion = packageVersion; self.contentHash = contentHash
    }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["packageID", "packageVersion", "contentHash"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        packageID = try c.decode(String.self, forKey: .packageID); packageVersion = try c.decode(String.self, forKey: .packageVersion)
        contentHash = try c.decode(String.self, forKey: .contentHash)
        guard !packageID.isEmpty, SemanticVersion(packageVersion) != nil, !contentHash.isEmpty else { throw ImportSourcePinError.invalid }
    }
    private enum ImportSourcePinError: Error { case invalid }
}

/// Library selection pins current content; local values store only descriptive origin.
struct GestureSourceReference: Codable, Equatable, Hashable {
    let source: PackageSourcePin
    let gestureID: String
    var origin: ContentOrigin { .init(packageID: source.packageID, packageVersion: source.packageVersion, contentKind: .gesture, contentID: gestureID) }
    var visibilityID: String { "\(source.packageID.utf8.count):\(source.packageID)\(gestureID)" }
    private enum CodingKeys: String, CodingKey { case source, gestureID }
    init(source: PackageSourcePin, gestureID: String) { self.source = source; self.gestureID = gestureID }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["source", "gestureID"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = try c.decode(PackageSourcePin.self, forKey: .source); gestureID = try c.decode(String.self, forKey: .gestureID)
    }
}

/// Local editing rules are independent of provenance and executable recipes.
struct GestureEditingPolicy: Codable, Equatable {
    var allowsStructuralChanges: Bool
    var actionRequirements: [String: ActionConfiguration] = [:]
    var valueMappingPolicy: ExtensionValueMappingPolicy? = nil
    var valueMappingPresets: [ExtensionValueMappingPreset]? = nil
    var defaultValueMapping: ExtensionValueMapping? = nil
    static let unrestricted = Self(allowsStructuralChanges: true)

    private enum CodingKeys: String, CodingKey {
        case allowsStructuralChanges, actionRequirements, valueMappingPolicy, valueMappingPresets, defaultValueMapping
    }
    init(allowsStructuralChanges: Bool) { self.allowsStructuralChanges = allowsStructuralChanges }
    init(from decoder: Decoder) throws {
        try checkNativeFields(decoder, ["allowsStructuralChanges", "actionRequirements", "valueMappingPolicy", "valueMappingPresets", "defaultValueMapping"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        allowsStructuralChanges = try c.decode(Bool.self, forKey: .allowsStructuralChanges)
        actionRequirements = try c.decode([String: ActionConfiguration].self, forKey: .actionRequirements)
        valueMappingPolicy = try c.decodeIfPresent(ExtensionValueMappingPolicy.self, forKey: .valueMappingPolicy)
        valueMappingPresets = try c.decodeIfPresent([ExtensionValueMappingPreset].self, forKey: .valueMappingPresets)
        defaultValueMapping = try c.decodeIfPresent(ExtensionValueMapping.self, forKey: .defaultValueMapping)
    }
    mutating func remapActions(_ mapping: [String: String]) {
        actionRequirements = Dictionary(actionRequirements.map { (mapping[$0.key] ?? $0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
    }
}

extension GestureEditingPolicy {
    static func authored(interaction: InteractionDefinition, actions: [SpiraAction]) -> Self {
        var value = Self(allowsStructuralChanges: false)
        value.actionRequirements = Dictionary(uniqueKeysWithValues: actions.filter { $0.templateSlot == nil }.map { ($0.id, $0.configuration) })
        if case .continuous(let control) = interaction.operation {
            value.valueMappingPolicy = control.valueMappingPolicy
            value.valueMappingPresets = control.valueMappingPresets
            value.defaultValueMapping = control.valueMapping ?? .init()
        }
        return value
    }
}
