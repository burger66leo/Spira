import Foundation
import SpiraExtensionKit

enum GestureSourcePlacement: Codable, Equatable {
    case edge(GestureStartRegion), dial
    private enum CodingKeys: String, CodingKey { case kind, edge }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .kind) {
        case "edge":
            try checkNativeFields(decoder, ["kind", "edge"])
            let edge = try c.decode(GestureStartRegion.self, forKey: .edge)
            guard GestureStartRegion.edges.contains(edge) else { throw ConfigurationOperationError.invalidFormat }; self = .edge(edge)
        case "dial": try checkNativeFields(decoder, ["kind"]); self = .dial
        default: throw ConfigurationOperationError.invalidFormat
        }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self { case .edge(let edge): try c.encode("edge", forKey: .kind); try c.encode(edge, forKey: .edge); case .dial: try c.encode("dial", forKey: .kind) }
    }
}

/// One source admission and value construction path for direct and arranged application.
enum GestureSourceMaterializer {
    static func checkSource(_ pin: PackageSourcePin, in configuration: SpiraConfiguration) throws {
        guard let package = configuration.sourcePackages.first(where: { $0.manifest.id == pin.packageID }) else { throw ConfigurationControlDiagnostic(code: "source_unavailable", message: "Add this source to the Content Library first.") }
        guard try GestureSourceAdapter.sourcePin(package) == pin else { throw ConfigurationControlDiagnostic(code: "source_changed", message: "Prepare and confirm the current source again.") }
    }
    static func applying(_ definition: GestureSourceDefinition, destination: ConfigurationDestination, placement: GestureSourcePlacement,
                         to original: SpiraConfiguration, allocateID: @escaping InteractionOwnership.AllocateID) throws -> SpiraConfiguration {
        try checkSource(definition.reference.source, in: original)
        guard definition.scope.allows(destination: destination.bundleIdentifier) else { throw ConfigurationControlDiagnostic(code: "restricted_destination", message: "Choose one of this content's Apps.") }
        guard definition.allows(destination) else { throw ConfigurationControlDiagnostic(code: "unsupported_runtime_destination", message: "Resolve Shuttle requires Global or Resolve.") }
        switch placement {
        case .edge(let region): guard !definition.isDial, definition.supports(region) else { throw ConfigurationControlDiagnostic(code: "gesture_kind_mismatch", message: "Choose a compatible Edge position.") }
        case .dial: guard definition.isDial else { throw ConfigurationControlDiagnostic(code: "gesture_kind_mismatch", message: "Choose a Dial gesture.") }
        }
        var next = original
        let index: Int
        if let existing = next.profiles.firstIndex(where: { destination.matches($0) }) { index = existing }
        else {
            guard let bundle = destination.bundleIdentifier else { throw ConfigurationOperationError.invalidFormat }
            let id = allocateID()
            guard !id.isEmpty, !next.profiles.contains(where: { $0.id == id }) else { throw ConfigurationOperationError.invalidFormat }
            next.profiles.append(.init(id: id, bundleIdentifier: bundle, isEnabled: true)); index = next.profiles.count - 1
        }
        var reserved = Set(next.actions.map(\.id) + next.savedActionPresets.map { $0.action.id })
        var mapping: [String: String] = [:]
        let actions = try definition.actions.map { original -> SpiraAction in
            var action = original; action.id = allocateID()
            guard !action.id.isEmpty, reserved.insert(action.id).inserted else { throw LocalActionStorage.ownershipError() }
            mapping[original.id] = action.id; action.templateSlot?.id = action.id
            return action
        }
        switch placement {
        case .dial:
            let enabled = next.dialPreview(for: next.profiles[index]).isEnabled
            var dial = DialConfiguration(actionIDs: definition.interaction.actionIDs.map { mapping[$0] ?? $0 },
                localActions: actions, scope: definition.scope, origin: definition.origin,
                appearance: definition.appearance, hapticEnabled: next.dialPreview(for: next.profiles[index]).configuration.hapticEnabled)
            dial = InteractionOwnership.finish(dial)
            next.profiles[index].storeDial(dial); next.profiles[index].setDialEnabled(enabled)
        case .edge(let region):
            guard let previous = next.effectiveGestures(for: next.profiles[index]).first(where: { $0.startRegion == region }), let axis = region.requiredAxis else { throw ConfigurationOperationError.invalidFormat }
            var binding = GestureBinding(id: previous.id, startRegion: region, fingerCount: 1,
                triggerSize: previous.triggerSize, axis: axis,
                interaction: definition.interaction.remappingActions(mapping),
                editingPolicy: .authored(interaction: definition.interaction, actions: definition.actions),
                scope: definition.scope, origin: definition.origin, tuning: previous.tuningForReplacement(with: definition.interaction),
                armingSeconds: previous.armingSeconds, isEnabled: previous.isEnabled,
                hapticEnabled: previous.hapticEnabled, freezePointer: previous.freezePointer)
            binding.editingPolicy.remapActions(mapping)
            binding.localActions = actions
            binding.appearance = definition.appearance
            let slots: [GestureTemplateSlotBinding] = definition.actionSlots.map { slot in
                .init(slot: slot, actionID: mapping[slot.id] ?? slot.id,
                    negativeStages: definition.interaction.negativeStageIndices(referencing: slot.id),
                    positiveStages: definition.interaction.positiveStageIndices(referencing: slot.id))
            }
            binding.slotBindings = slots.isEmpty ? nil : slots
            next.profiles[index].storeGesture(InteractionOwnership.finish(binding))
        }
        return next
    }
}

struct GestureSourceEdits {
    let configuration: SpiraConfiguration
    let profileID: String
    let gestures: [GestureBinding]
    let definitions: [GestureSourceDefinition]
    var allocateID: InteractionOwnership.AllocateID = { UUID().uuidString }
    func applyGesture(_ reference: GestureSourceReference, to binding: GestureBinding) throws -> SpiraConfiguration? {
        guard gestures.contains(where: { $0.id == binding.id && $0.startRegion == binding.startRegion }),
              let profile = configuration.profiles.first(where: { $0.id == profileID }),
              let definition = definitions.first(where: { $0.reference == reference }) else { return nil }
        return try GestureSourceMaterializer.applying(definition, destination: .init(profile: profile), placement: .edge(binding.startRegion), to: configuration, allocateID: allocateID)
    }
    func convertToCustom(_ binding: GestureBinding) throws -> SpiraConfiguration? {
        guard gestures.contains(where: { $0.id == binding.id && $0.startRegion == binding.startRegion }) else { return nil }
        guard binding.hasAuthoringConstraints else { return nil }
        let resolved = binding.interaction
        var next = configuration
        var changed = binding
        changed.interaction = resolved.editableCopy
        changed.editingPolicy = .unrestricted
        changed.slotBindings = nil
        changed = InteractionOwnership.finish(changed)
        let (copied, _) = try InteractionOwnership.copy(changed, allocateID: allocateID)
        storeGesture(copied, in: &next)
        return next
    }
    func bindTemplateSlot(_ slotID: String, to actionID: String, in binding: GestureBinding) throws -> SpiraConfiguration? {
        guard let target = try configuration.extractedAction(actionID), target.type == .raycastCommand,
              target.capability == .oneShot, target.isEnabled, target.isConfigured,
              gestures.contains(where: { $0.id == binding.id && $0.startRegion == binding.startRegion }) else { return nil }
        var next = configuration
        var changed = try next.materializeEdge(profileID: profileID, edge: binding.startRegion, allocateID: allocateID).binding
        guard let connectionIndex = changed.slotBindings?.firstIndex(where: { $0.id == slotID }),
              let connection = changed.slotBindings?[connectionIndex], connection.slot.provider == "raycast" else { return nil }
        var recipe = changed.interaction
        var selected = target
        if !changed.localActions.contains(where: { $0.id == actionID }) {
            selected.id = allocateID(); selected.templateSlot?.id = selected.id
            changed.localActions.append(selected)
        }
        if case .staged(var selection) = recipe.operation {
            for index in connection.negativeStages {
                guard selection.indices.contains(index) else { return nil }; selection[index].negativeActionID = selected.id
            }
            for index in connection.positiveStages {
                guard selection.indices.contains(index) else { return nil }; selection[index].positiveActionID = selected.id
            }
            recipe = recipe.replacingOperation(.staged(selection))
        } else if !connection.negativeStages.isEmpty || !connection.positiveStages.isEmpty { return nil }
        if connection.tapTarget == true { changed.triggerConfiguration.tapActionID = selected.id }
        if let zoneIDs = connection.tapZoneIDs, let zones = changed.triggerConfiguration.tapZones {
            changed.triggerConfiguration.tapZones = zones.map { original in
                var zone = original; if zoneIDs.contains(zone.id) { zone.actionID = selected.id }; return zone
            }
        }
        changed.interaction = recipe.editableCopy
        changed.slotBindings?[connectionIndex].actionID = selected.id
        storeGesture(changed, in: &next)
        return next
    }
    private func storeGesture(_ binding: GestureBinding, in next: inout SpiraConfiguration) {
        guard let index = next.profiles.firstIndex(where: { $0.id == profileID }) else { return }
        next.profiles[index].storeGesture(InteractionOwnership.finish(binding))
    }
}


/// Arrange selected gestures through the same materializer; Keep never clones inherited data.
enum PackageConfigurationPlanner {
    static func applying(id: String, choices: PackageConfigurationChoices, paths: [String: String],
                         to original: SpiraConfiguration, catalog: ((SpiraConfiguration) throws -> NativeContentCatalog)? = nil,
                         allocateID: @escaping InteractionOwnership.AllocateID = { UUID().uuidString }) throws -> SpiraConfiguration {
        guard let catalog else { throw ConfigurationOperationError.invalidFormat }
        let content = try catalog(original)
        guard let configuration = content.configurations.first(where: { $0.id == id }) else { throw ConfigurationOperationError.stalePreview }
        let package = content.packages.first { $0.pin == configuration.source }
        return try reviewed(configuration, choices: choices, definitions: content.gestures, attribution: package, paths: paths, to: original, allocateID: allocateID)
    }
    static func validate(_ value: PackageConfigurationDefinition, definitions: [GestureSourceDefinition]) throws {
        guard !value.id.isEmpty, !value.packageID.isEmpty,
              !(value.title["en"] ?? "").isEmpty, !(value.summary["en"] ?? "").isEmpty,
              (!value.edges.isEmpty || value.dialGesture != nil), Set(value.edges.map(\.region)).count == value.edges.count,
              value.edges.allSatisfy({ edge in definitions.contains { $0.reference == edge.gesture && $0.supports(edge.region) } }),
              value.dialGesture.map({ $0.isDial }) ?? true else { throw ConfigurationOperationError.invalidFormat }
    }
    static func allows(_ value: PackageConfigurationDefinition, destination: ConfigurationDestination, definitions: [GestureSourceDefinition]) -> Bool {
        value.scope.allows(destination: destination.bundleIdentifier)
            && value.edges.allSatisfy { edge in definitions.first { $0.reference == edge.gesture }?.allows(destination) == true }
            && (value.dialGesture?.allows(destination) ?? true)
    }
    static func defaults(for value: PackageConfigurationDefinition, in configuration: SpiraConfiguration, destination: ConfigurationDestination) -> PackageConfigurationChoices {
        let profile = configuration.profiles.first { destination.matches($0) }
        return .init(edges: Set(value.edges.map(\.region).filter { profile?.gestureMode(for: $0) == .inherit || profile == nil }),
            dial: value.dialGesture != nil && profile?.dial == nil && profile?.isDialEnabled != false, destination: destination)
    }
    static func applying(_ value: PackageConfigurationDefinition, choices: PackageConfigurationChoices,
                         to configuration: SpiraConfiguration, definitions: [GestureSourceDefinition],
                         allocateID: @escaping InteractionOwnership.AllocateID = { UUID().uuidString }) throws -> SpiraConfiguration {
        try validate(value, definitions: definitions); try GestureSourceMaterializer.checkSource(value.source, in: configuration)
        guard value.scope.allows(destination: choices.destination.bundleIdentifier),
              choices.edges.isSubset(of: Set(value.edges.map(\.region))), !choices.dial || value.dialGesture != nil else { throw ConfigurationOperationError.invalidFormat }
        if choices.edges.isEmpty && !choices.dial { return configuration }
        var next = configuration
        for edge in value.edges where choices.edges.contains(edge.region) {
            guard let definition = definitions.first(where: { $0.reference == edge.gesture }) else { throw ConfigurationOperationError.stalePreview }
            next = try GestureSourceMaterializer.applying(definition, destination: choices.destination, placement: .edge(edge.region), to: next, allocateID: allocateID)
        }
        if choices.dial, let dial = value.dialGesture {
            next = try GestureSourceMaterializer.applying(dial, destination: choices.destination, placement: .dial, to: next, allocateID: allocateID)
        }
        try ConfigurationValidator.validate(next); _ = try ConfigurationSnapshot.encodeForStorage(next)
        return next
    }
    static func reviewed(_ value: PackageConfigurationDefinition, choices: PackageConfigurationChoices, definitions: [GestureSourceDefinition],
                         attribution: NativeContentPackage?, paths: [String: String], to original: SpiraConfiguration,
                         allocateID: @escaping InteractionOwnership.AllocateID = { UUID().uuidString }) throws -> SpiraConfiguration {
        let selected = definitions.filter { definition in value.edges.contains { $0.gesture == definition.reference && choices.edges.contains($0.region) } || (choices.dial && definition.reference == value.dialGesture?.reference) }
        let allowed = Set(selected.flatMap(\.actions).flatMap { action -> [String] in if case .localCommand(let executable, _, let files) = action.configuration { return [executable] + files }; return [] })
        guard paths.values.allSatisfy({ $0.hasPrefix("/") && !$0.contains("\0") }), Set(paths.keys).isSubset(of: allowed) else { throw ConfigurationOperationError.invalidFormat }
        var next = try applying(value, choices: choices, to: original, definitions: definitions, allocateID: allocateID)
        let oldIDs = Set(original.actions.map(\.id))
        next.profiles = next.profiles.map { profile in
            var profile = profile.mappingOwnedActions { original in
                var action = original
                if !oldIDs.contains(action.id), case .localCommand(let executable, let arguments, let files) = action.configuration {
                    action.configuration = .localCommand(executable: paths[executable] ?? executable, arguments: arguments.map { paths[$0] ?? $0 }, requiredFiles: files.map { paths[$0] ?? $0 })
                }
                return action
            }
            for edge in GestureStartRegion.edges {
                profile.edges[edge] = profile.edges[edge].map { $0.mapSettings { original in
                    var binding = original
                    for id in binding.editingPolicy.actionRequirements.keys where !oldIDs.contains(id) {
                        if case .localCommand? = binding.editingPolicy.actionRequirements[id], let action = binding.localActions.first(where: { $0.id == id }) { binding.editingPolicy.actionRequirements[id] = action.configuration }
                    }
                    return binding
                } }
            }
            return profile
        }
        try ConfigurationValidator.validate(next); return next
    }
}
