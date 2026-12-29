import Foundation
import SpiraExtensionKit

// Explicit fixture construction and deliberate corruption helpers. Never used by product code.
extension AppProfile {
    init(id: String, bundleIdentifier: String?, dial: DialConfiguration?, gestureBindings: [GestureBinding],
         isEnabled: Bool, isDialEnabled: Bool = true, disabledGestureRegions: [GestureStartRegion] = []) {
        var edges: [GestureStartRegion: ProfileOverride<GestureBinding>] = [:]
        for original in gestureBindings {
            var binding = original; binding.isEnabled = true
            edges[binding.startRegion] = original.isEnabled ? .custom(binding) : .disabled(binding)
        }
        for edge in disabledGestureRegions { edges[edge] = .disabled(edges[edge]?.settings) }
        self.init(id: id, bundleIdentifier: bundleIdentifier, edges: edges,
            dialOverride: isDialEnabled ? dial.map(ProfileOverride.custom) ?? .inherit : .disabled(dial), isEnabled: isEnabled)
    }
    mutating func fixtureGesture(_ index: Int, _ edit: (inout GestureBinding) -> Void) {
        var binding = gestureBindings[index]; edit(&binding); storeGesture(binding)
    }
    mutating func fixtureDial(_ edit: (inout DialConfiguration) -> Void) {
        guard var value = dial else { return }; edit(&value); storeDial(value)
    }
    mutating func fixtureDisabledEdges(_ edges: [GestureStartRegion]) {
        for edge in GestureStartRegion.edges {
            if edges.contains(edge) { self.edges[edge] = .disabled(self.edges[edge]?.settings) }
            else if self.edges[edge]?.isDisabled == true { self.edges[edge] = self.edges[edge]?.settings.map(ProfileOverride.custom) ?? .inherit }
        }
    }
    mutating func fixtureGestures(_ values: [GestureBinding]) {
        let disabled = disabledGestureRegions
        edges = [:]
        for var value in values { value.isEnabled = value.isEnabled && !disabled.contains(value.startRegion); storeGesture(value) }
        for edge in disabled where edges[edge] == nil { edges[edge] = .disabled(nil) }
    }
}
extension SpiraConfiguration {
    init(actions: [SpiraAction], profiles: [AppProfile], savedActionPresets: [SavedActionPreset] = []) {
        self = try! .materializing(actions: actions, profiles: profiles, savedActionPresets: savedActionPresets)
    }
    mutating func fixtureAction(_ index: Int, _ edit: (inout SpiraAction) throws -> Void) rethrows {
        let id = actions[index].id
        profiles = try profiles.map { try $0.mappingOwnedActions { original in
            var action = original; if action.id == id { try edit(&action) }; return action
        } }
    }
    mutating func fixtureAddDialAction(_ action: SpiraAction) {
        var dial = profiles[0].dial ?? .init(actionIDs: [])
        dial.actionIDs.append(action.id); dial.localActions.append(action); profiles[0].storeDial(dial)
    }
    mutating func fixtureConstructOwners() {
        var seen = Set<String>()
        let pool = actions.filter { seen.insert($0.id).inserted }
        let assembled = try! Self.materializing(actions: pool, profiles: profiles, savedActionPresets: savedActionPresets)
        profiles = assembled.profiles
    }
}

/// Creates real package attribution through the production semantic command planner.
enum OwnedInteractionFixture {
    static func windowPackage(id: String, configurationID: String, scope: ExecutionScope = .universal) -> ExtensionPackage {
        var package = AppPackageResources.windows
        package.manifest.id = id; package.manifest.scope = scope; package.manifest.version = "1.0.0"
        let edge = package.gestures.first { $0.id == "split" }!
        let dialID = configurationID + ".dial"
        package.gestures.append(.init(id: dialID, title: edge.title, summary: edge.summary,
            definition: .dial(.init(operationIDs: Array(edge.operationIDs.prefix(2))))))
        package.manifest.gestures.append("gestures/" + dialID + ".json")
        package.manifest.configurations = [.init(id: configurationID, title: ["en": "Windows"], summary: ["en": "Window layout"],
            edges: [.init(region: "top", gestureID: edge.id)], dialGestureID: dialID)]
        return package
    }
    static func windowDial(profileID: String = AppProfile.defaultID, operations: [String],
                           baseline: SpiraConfiguration = .demo) throws -> SpiraConfiguration {
        var configuration = try GestureConfigurationCommand.dialClear(profileID: profileID).applying(to: baseline)
        let catalog: (SpiraConfiguration) throws -> NativeContentCatalog = { try .fixture(configuration: $0, locale: "en") }
        guard let package = try catalog(configuration).packages.first(where: { $0.id == "app.spira.windows" }) else { throw ConfigurationOperationError.invalidFormat }
        for id in operations {
            guard let operation = package.operations.first(where: { $0.id == id }) else { throw ConfigurationOperationError.invalidFormat }
            configuration = try GestureConfigurationCommand.placeAction(action: operation.action,
                placement: .init(profileID: profileID, region: nil, slot: .dial(nil)), prepared: nil,
                package: package.package, operationID: operation.id).applying(to: configuration, catalog: catalog)
        }
        return configuration
    }
}

extension GestureBinding {
    /// Explicit value construction for fixtures. Product reads never consult these resources.
    mutating func fixtureTemplate(_ reference: GestureSourceReference) {
        let definitions = try! AppPackageResources.allPackages.flatMap { try GestureSourceAdapter.definitions(from: $0, locale: "en") }
        let definition = definitions.first { $0.reference == reference }!
        interaction = definition.interaction.editableCopy
        editingPolicy = .authored(interaction: definition.interaction, actions: definition.actions)
        scope = definition.scope; origin = definition.origin; appearance = definition.appearance
        localActions = definition.actions
        tuning = ContinuousControlTuning.defaults(for: interaction)
        triggerConfiguration = .init()
    }
}

// Mutating typed source fixtures is explicit; the production source projection remains immutable.
extension ExtensionGesture {
    var fixtureEdge: ExtensionEdgeDefinition {
        get { guard case .edge(let value) = definition else { preconditionFailure("Expected Edge fixture") }; return value }
        set { definition = .edge(newValue) }
    }
    var fixtureDial: ExtensionDialDefinition {
        get { guard case .dial(let value) = definition else { preconditionFailure("Expected Dial fixture") }; return value }
        set { definition = .dial(newValue) }
    }
}
