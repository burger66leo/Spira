import Foundation

public enum GesturePreferenceEditReason: String, Codable {
    case editable, templateFixed, constrained, invalidValue, notApplicable
}
public struct GesturePreferenceEditState: Codable, Equatable {
    public var reason: GesturePreferenceEditReason
    public var diagnostics: [ExtensionDiagnostic]
    public var canEdit: Bool { reason == .editable }
    public init(_ reason: GesturePreferenceEditReason, diagnostics: [ExtensionDiagnostic] = []) {
        self.reason = reason; self.diagnostics = diagnostics
    }
}

/// Platform calibration, independent of an author's output recommendations.
public enum GestureControlCalibration: String, Codable, CaseIterable {
    case standard, volume
    public init(action: ActionKind?) { self = action == .volume ? .volume : .standard }
}
public enum GestureSpeedPreset: String, Codable, CaseIterable { case slow, standard, fast }
public struct GestureSpeedRecommendation: Codable, Equatable {
    public var id: GestureSpeedPreset
    public var speed: Double
    public var fullRangeDistance: Double { GestureParameterRegistry.standardTravel / speed }
}
public struct GestureTuningDescription: Codable, Equatable {
    public var calibration: GestureControlCalibration
    public var speedRecommendations: [GestureSpeedRecommendation]
    public init(calibration: GestureControlCalibration) {
        self.calibration = calibration
        speedRecommendations = GestureSpeedPreset.allCases.map { preset in
            let travel: Double
            switch preset {
            case .slow: travel = calibration == .volume ? 2 : 1
            case .standard: travel = GestureParameterRegistry.standardTravel
            case .fast: travel = GestureParameterRegistry.standardTravel / 2
            }
            return .init(id: preset, speed: GestureParameterRegistry.standardTravel / travel)
        }
    }
    public func recommendation(_ preset: GestureSpeedPreset) -> GestureSpeedRecommendation {
        speedRecommendations.first { $0.id == preset }!
    }
    public func matching(speed: Double) -> GestureSpeedPreset? {
        guard speed.isFinite, speed > 0 else { return nil }
        return speedRecommendations.first { abs($0.fullRangeDistance - GestureParameterRegistry.standardTravel / speed) < 0.000001 }?.id
    }
}

public struct GesturePreferenceDefinition: Codable, Equatable {
    public enum Kind: String, Codable { case number, boolean, valueMapping, trigger }
    public enum Storage: String, Codable { case bindingField, mappingOverride, triggerConfiguration }
    public enum Scope: String, Codable { case gestureBinding }
    public var id: String
    public var kind: Kind
    public var unit: String
    public var interactionModes: [String]
    public var scope: Scope = .gestureBinding
    public var storage: Storage
    public var schemaKey: String
    public var parameter: GestureParameterDefinition?
}
public struct ValueMappingRecommendationChoice: Codable, Equatable {
    public var preset: ExtensionValueMappingPreset
    public var state: GesturePreferenceEditState
}
public struct ValueMappingEditingDescription: Codable, Equatable {
    public var current: ExtensionValueMapping
    public var defaultValue: ExtensionValueMapping
    public var policy: ExtensionValueMappingPolicy
    public var range: GesturePreferenceEditState
    public var recommendations: [ValueMappingRecommendationChoice]
    public var allowedMinimum: Double
    public var allowedMaximum: Double
    public var reset: GesturePreferenceEditState
}

public struct GesturePreferenceDiscovery: Codable, Equatable {
    public var version = 3
    public var definitions: [GesturePreferenceDefinition]
    public var parameterStates: [String: GesturePreferenceEditState]
    public var valueMapping: ValueMappingEditingDescription?
    public var tuning: GestureTuningDescription?
    public var triggerState: GesturePreferenceEditState
    public init(definitions: [GesturePreferenceDefinition], parameterStates: [String: GesturePreferenceEditState],
                valueMapping: ValueMappingEditingDescription?, tuning: GestureTuningDescription?, triggerState: GesturePreferenceEditState) {
        self.definitions = definitions; self.parameterStates = parameterStates
        self.valueMapping = valueMapping; self.tuning = tuning; self.triggerState = triggerState
    }
    private enum CodingKeys: String, CodingKey { case version, definitions, parameterStates, valueMapping, tuning, triggerState }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decode(Int.self, forKey: .version)
        guard version == 3 else { throw ExtensionDiagnostic(code: "unsupported_preference_discovery_version", path: "preferences.version", message: "Preference discovery version 3 is required.") }
        self.init(definitions: try c.decode([GesturePreferenceDefinition].self, forKey: .definitions),
            parameterStates: try c.decode([String: GesturePreferenceEditState].self, forKey: .parameterStates),
            valueMapping: (c.contains(.valueMapping) ? try c.decode(ValueMappingEditingDescription.self, forKey: .valueMapping) : nil),
            tuning: (c.contains(.tuning) ? try c.decode(GestureTuningDescription.self, forKey: .tuning) : nil),
            triggerState: try c.decode(GesturePreferenceEditState.self, forKey: .triggerState))
    }
}

/// Discovery and editing are projections of existing typed validators, never a new write API.
public enum GesturePreferenceRegistry {
    public static func definitions(mode: String? = nil) -> [GesturePreferenceDefinition] {
        let parameters = mode.map(GestureParameterRegistry.applicable) ?? GestureParameterRegistry.definitions
        var result = parameters.map {
            GesturePreferenceDefinition(id: $0.id.rawValue, kind: $0.type == "boolean" ? .boolean : .number,
                unit: $0.unit, interactionModes: $0.interactionModes,
                storage: .bindingField,
                schemaKey: "schema", parameter: $0)
        }
        if mode == nil || mode == "continuous" {
            result.append(.init(id: "valueMapping", kind: .valueMapping, unit: "normalizedFraction", interactionModes: ["continuous"],
                storage: .mappingOverride, schemaKey: "valueMappingSchema"))
        }
        result.append(.init(id: "trigger", kind: .trigger, unit: "structured", interactionModes: ["continuous", "staged"],
            storage: .triggerConfiguration, schemaKey: "triggerSchema"))
        return result
    }
    public static func parameterState(_ id: GestureParameterID, value: GestureParameterValue, mode: String) -> GesturePreferenceEditState {
        let diagnostics = GestureParameterRegistry.validate(.init(values: [id: value]), mode: mode)
        if diagnostics.contains(where: { $0.code == "parameter_not_applicable" }) { return .init(.notApplicable, diagnostics: diagnostics) }
        if !diagnostics.isEmpty { return .init(.invalidValue, diagnostics: diagnostics) }
        if GestureParameterRegistry.definitions.first(where: { $0.id == id })?.readOnly == true { return .init(.templateFixed) }
        return .init(.editable)
    }
    public static func mappingState(from original: ExtensionValueMapping, to candidate: ExtensionValueMapping,
                                    policy: ExtensionValueMappingPolicy) -> GesturePreferenceEditState {
        let diagnostics = policy.diagnostics(from: original, to: candidate)
        if diagnostics.isEmpty { return .init(.editable) }
        if !candidate.diagnostics().isEmpty || !policy.definitionDiagnostics().isEmpty { return .init(.invalidValue, diagnostics: diagnostics) }
        if diagnostics.contains(where: { $0.code == "value_mapping_locked" }) {
            return .init(.templateFixed, diagnostics: diagnostics)
        }
        return .init(.constrained, diagnostics: diagnostics)
    }
    public static func mapping(_ current: ExtensionValueMapping, defaultValue: ExtensionValueMapping? = nil,
                               policy: ExtensionValueMappingPolicy, presets: [ExtensionValueMappingPreset] = []) -> ValueMappingEditingDescription {
        let range: GesturePreferenceEditState = policy.editableFields.contains(.range) ? .init(.editable) : .init(.templateFixed)
        let defaults = defaultValue ?? current
        return .init(current: current, defaultValue: defaults, policy: policy, range: range,
            recommendations: presets.map { .init(preset: $0, state: mappingState(from: current, to: $0.valueMapping, policy: policy)) },
            allowedMinimum: policy.constraints?.minimum ?? 0, allowedMaximum: policy.constraints?.maximum ?? 1,
            reset: mappingState(from: current, to: defaults, policy: policy))
    }
    public static func describe(mode: String, values: [String: GestureParameterValue], mapping: ExtensionValueMapping? = nil,
                                defaultMapping: ExtensionValueMapping? = nil, policy: ExtensionValueMappingPolicy = .init(),
                                presets: [ExtensionValueMappingPreset] = [], calibration: GestureControlCalibration = .standard, trigger: GestureTriggerConfiguration? = nil) -> GesturePreferenceDiscovery {
        let definitions = definitions(mode: mode)
        let states = Dictionary(uniqueKeysWithValues: definitions.compactMap { definition -> (String, GesturePreferenceEditState)? in
            guard let parameter = definition.parameter else { return nil }
            guard let value = values[definition.id] else { return (definition.id, .init(.notApplicable)) }
            return (definition.id, parameterState(parameter.id, value: value, mode: mode))
        })
        return .init(definitions: definitions, parameterStates: states,
            valueMapping: mapping.map { self.mapping($0, defaultValue: defaultMapping, policy: policy, presets: presets) },
            tuning: mode == "continuous" ? .init(calibration: calibration) : nil,
            triggerState: trigger.map { value in
                let diagnostics = value.diagnostics()
                return .init(diagnostics.isEmpty ? .editable : .invalidValue, diagnostics: diagnostics)
            } ?? .init(.notApplicable))
    }
}
