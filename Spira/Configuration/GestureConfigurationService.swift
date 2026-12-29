import Foundation
import SpiraExtensionKit

/// Resolves effective profile bindings and constructs validated configuration candidates.
enum GestureConfigurationService {
    static func binding(for target: GestureControlTarget, in configuration: SpiraConfiguration) throws -> (Int, GestureBinding) {
        guard let index = configuration.profiles.firstIndex(where: { $0.id == target.profileID }) else {
            throw ConfigurationControlDiagnostic(code: "profile_not_found", path: "/profileID", message: "Profile ID does not exist.")
        }
        guard let edge = GestureStartRegion(rawValue: target.edge), GestureStartRegion.edges.contains(edge),
              let binding = configuration.effectiveGestures(for: configuration.profiles[index]).first(where: { $0.startRegion == edge }) else {
            throw ConfigurationControlDiagnostic(code: "edge_not_found", path: "/edge", message: "Select top, bottom, left or right.")
        }
        return (index, binding)
    }

    static func describe(_ target: GestureControlTarget, in configuration: SpiraConfiguration) throws -> GestureControlDescription {
        let (index, binding) = try binding(for: target, in: configuration)
        return describe(binding: binding, profileID: target.profileID,
            bundleIdentifier: configuration.profiles[index].bundleIdentifier,
            profileMode: configuration.profiles[index].gestureMode(for: binding.startRegion), in: configuration)
    }

    static func describe(binding: GestureBinding, profileID: String, bundleIdentifier: String?,
                         profileMode: ProfileGestureMode, in configuration: SpiraConfiguration) -> GestureControlDescription {
        let triggerGeometry = binding.resolvedTrigger
        let triggerRect = triggerGeometry.activationRect
        var values: [String: GestureParameterValue] = [
            "armingSeconds": .number(binding.armingSeconds), "regionDepth": .number(binding.triggerSize.depth),
            "regionSpan": .number(binding.triggerSize.length), "regionCenter": .number(0.5),
            "hapticEnabled": .boolean(binding.hapticEnabled), "freezePointer": .boolean(binding.freezePointer), "isEnabled": .boolean(binding.isEnabled)
        ]
        if let tuning = binding.continuousTuning {
            values["speed"] = .number(tuning.relativeSpeed)
            values["neutralDistance"] = .number(binding.neutralDistance)
        }
        let mode = GestureParameterMutation.mode(of: binding)
        let contract = binding.behaviorContract
        let layout = GestureStageLayout(binding: binding)
        let stages = layout.stages.map { stage in
            GestureStageDescriptor(id: stage.id, signedIndex: stage.signedIndex, near: stage.near, far: stage.far, actionID: stage.actionID)
        }
        let constraints = ["axis": binding.axis.rawValue, "fingerCount": "1", "commitPolicy": contract.commitPolicy.rawValue,
            "updatePolicy": contract.updatePolicy.rawValue, "triggerActivation": binding.triggerConfiguration.activation.rawValue,
            "cancellationPolicy": "hostOwned", "behaviorAvailable": String(binding.isBehaviorAvailable), "valuePreferencesScope": "gestureBinding"]
        let hostDefaults = ContinuousControlTuning.defaults(for: binding.interaction)
        let definitions = GestureParameterRegistry.applicable(to: mode).map { original in
            var definition = original
            if definition.id == .speed { definition.defaultValue = hostDefaults.map { .number($0.relativeSpeed) } }
            if definition.id == .neutralDistance { definition.defaultValue = hostDefaults.map { .number($0.neutralDistance) } }
            return definition
        }
        var preferences = GesturePreferenceRegistry.describe(mode: mode, values: values,
            mapping: binding.isScalarInteraction ? binding.valueMapping : nil,
            defaultMapping: binding.defaultValueMapping, policy: binding.valueMappingPolicy, presets: binding.valueMappingPresets,
            calibration: .init(action: configuration.actions.first { $0.id == binding.continuousActionID }?.type), trigger: binding.triggerConfiguration)
        for index in preferences.definitions.indices {
            if let parameter = preferences.definitions[index].parameter,
               let definition = definitions.first(where: { $0.id == parameter.id }) {
                preferences.definitions[index].parameter = definition
            }
        }
        return .init(profileID: profileID, edge: binding.startRegion.rawValue, mode: mode,
            definitions: definitions, values: values,
            constraints: constraints,
            valueMapping: binding.isScalarInteraction ? binding.valueMapping : nil,
            valueMappingPolicy: binding.isScalarInteraction ? binding.valueMappingPolicy : nil,
            valueMappingPresets: binding.isScalarInteraction ? binding.valueMappingPresets : nil,
            stageLayout: binding.interaction.mapping == .segmented && binding.triggerConfiguration.activation == .motion ? .init(origin: layout.origin, neutralDistance: layout.neutralDistance, stages: stages) : nil,
            trigger: binding.triggerConfiguration,
            triggerGeometry: .init(x: triggerRect.x, y: triggerRect.y, width: triggerRect.width, height: triggerRect.height,
                reference: binding.triggerConfiguration.reference, originX: binding.fixedOrigin.x, originY: binding.fixedOrigin.y,
                dynamicOrigin: binding.triggerConfiguration.reference == .contact,
                excludedCornerFraction: binding.triggerConfiguration.coverage == .wholeEdge ? binding.triggerConfiguration.cornerInset : nil),
            behaviorContract: contract,
            preferences: preferences, profileApplicationID: bundleIdentifier,
            profileGestureMode: profileMode)
    }

    static func commands(_ target: GestureControlTarget, in configuration: SpiraConfiguration) throws -> [GestureConfigurationCommand] {
        let (_, original) = try binding(for: target, in: configuration)
        guard target.presentation != nil || target.trigger != nil || target.parameters?.values.isEmpty == false || target.valueMapping != nil else {
            throw ConfigurationControlDiagnostic(code: "parameters_required", path: "/parameters", message: "Supply at least one declared parameter.")
        }
        let patch = target.parameters ?? .init()
        var commands: [GestureConfigurationCommand] = []
        if let trigger = target.trigger { commands.append(.trigger(profileID: target.profileID, edge: original.startRegion, value: trigger)) }
        commands.append(.patch(profileID: target.profileID, edge: original.startRegion,
            parameters: patch, presentation: target.presentation, valueMapping: target.valueMapping))
        return commands
    }
    static func applying(_ target: GestureControlTarget, to configuration: SpiraConfiguration) throws -> SpiraConfiguration {
        try ConfigurationPlanner.prepare(commands(target, in: configuration), in: configuration).candidate
    }
}
