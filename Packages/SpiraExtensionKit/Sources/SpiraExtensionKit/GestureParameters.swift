import Foundation

/// Named UI sizes; exact ratios remain available to developer clients.
public enum GestureRegionSize: String, CaseIterable, Codable {
    case small, medium, large
    public var depth: Double {
        switch self { case .small: 0.05; case .medium: 0.08; case .large: 0.12 }
    }
    public var span: Double {
        switch self { case .small: 0.15; case .medium: 0.20; case .large: 0.25 }
    }
}

public enum GestureParameterID: String, Codable, CaseIterable {
    case speed, neutralDistance, armingSeconds, regionDepth, regionSpan, regionCenter
    case hapticEnabled, freezePointer, isEnabled
}

public enum GestureParameterValue: Codable, Equatable {
    case number(Double), boolean(Bool)
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let value = try? c.decode(Bool.self) { self = .boolean(value) }
        else { self = .number(try c.decode(Double.self)) }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self { case .number(let value): try c.encode(value); case .boolean(let value): try c.encode(value) }
    }
    public var number: Double? { if case .number(let value) = self { return value }; return nil }
    public var boolean: Bool? { if case .boolean(let value) = self { return value }; return nil }
}

public struct GestureParameterDefinition: Codable, Equatable {
    public var id: GestureParameterID
    public var type: String
    public var unit: String
    public var defaultValue: GestureParameterValue? = nil
    public var minimum: Double? = nil
    public var maximum: Double? = nil
    public var step: Double? = nil
    public var interactionModes: [String]
    public var description: String
    public var readOnly = false
}

/// The CLI, native tuning and validators discover bounds and semantics from this registry.
public enum GestureParameterRegistry {
    public static let standardTravel = 0.55
    public static let travelRange = 0.1...2.0
    public static let speedRange = (standardTravel / travelRange.upperBound)...(standardTravel / travelRange.lowerBound)
    public static let neutralRange = 0.0...0.29
    public static let continuousNeutralDefault = 0.10
    public static let continuousNeutralRange = continuousNeutralDefault...0.29
    public static let armingRange = 0.0...1.0
    public static let regionDepthRange = 0.05...0.4
    public static let regionSpanRange = 0.05...0.8
    public static let regionCenterRange = 0.0...1.0
    private static let allDefinitions: [GestureParameterDefinition] = [
        numeric(.speed, unit: "multiplier", value: 1, range: speedRange, step: nil, modes: ["continuous"], description: "Value change per swipe relative to standard speed. Stored as standardTravel / speed, never as a second source of truth."),
        numeric(.neutralDistance, unit: "trackpadFraction", value: continuousNeutralDefault, range: continuousNeutralRange, step: 0.01, modes: ["continuous"], description: "Continuous gesture safe-zone radius from the fixed/contact reference. Stored, displayed and executed unchanged."),
        numeric(.armingSeconds, unit: "seconds", value: 0, range: armingRange, step: 0.01, description: "Hold duration before motion can activate. Moving before arming cancels."),
        numeric(.regionDepth, unit: "trackpadFraction", value: nil, range: regionDepthRange, step: 0.01, description: "Start region depth from its fixed edge. Default inherits the selected binding."),
        numeric(.regionSpan, unit: "trackpadFraction", value: nil, range: regionSpanRange, step: 0.01, description: "Start region length along its fixed edge. Default inherits the selected binding."),
        numeric(.regionCenter, unit: "trackpadFraction", value: nil, range: regionCenterRange, step: 0.01, description: "Region center along the edge; its full span must remain on the trackpad."),
        boolean(.hapticEnabled, value: true, description: "Enable gesture haptic feedback."),
        boolean(.freezePointer, value: true, description: "Freeze pointer during the owning gesture."),
        boolean(.isEnabled, value: true, description: "Enable this edge binding without deleting its configuration.")
    ]
    /// Available centered window and volume tuning parameters.
    public static let definitions: [GestureParameterDefinition] = allDefinitions.filter { $0.id != .regionCenter }
    public static func applicable(to mode: String) -> [GestureParameterDefinition] {
        guard mode == "staged" || mode == "continuous" else { return [] }
        return definitions.filter { $0.interactionModes.contains(mode) }
    }
    public static func schema(mode: String? = nil) -> [String: Any] {
        let definitions = applicable(to: mode ?? "staged")
        var properties: [String: Any] = [:]
        for definition in definitions {
            var property: [String: Any] = ["type": definition.type, "description": definition.description,
                "readOnly": definition.readOnly, "x-spira-unit": definition.unit]
            if let minimum = definition.minimum { property["minimum"] = minimum }
            if let maximum = definition.maximum { property["maximum"] = maximum }
            if let value = definition.defaultValue {
                switch value { case .number(let number): property["default"] = number; case .boolean(let boolean): property["default"] = boolean }
            }
            properties[definition.id.rawValue] = property
        }
        return ["$schema": "https://json-schema.org/draft/2020-12/schema", "title": "Spira gesture parameter patch",
                "type": "object", "minProperties": 1, "additionalProperties": false, "properties": properties]
    }
    public static func validate(_ patch: GestureParameterPatch, mode: String) -> [ExtensionDiagnostic] {
        patch.values.keys.sorted { $0.rawValue < $1.rawValue }.compactMap { id in
            let path = "/parameters/" + id.rawValue
            guard let definition = applicable(to: mode).first(where: { $0.id == id }) else {
                return .init(code: "parameter_not_applicable", path: path, message: "Parameter does not apply to this interaction mode.")
            }
            let value = patch.values[id]!
            if definition.type == "boolean" {
                guard value.boolean != nil else { return .init(code: "parameter_type_mismatch", path: path, message: "Expected a boolean.") }
            } else {
                guard let number = value.number else { return .init(code: "parameter_type_mismatch", path: path, message: "Expected a number.") }
                guard number.isFinite, number >= definition.minimum!, number <= definition.maximum! else {
                    return .init(code: "parameter_out_of_range", path: path, message: "Value is outside the declared finite range.")
                }
            }
            return nil
        }
    }
    private static func numeric(_ id: GestureParameterID, unit: String, value: Double?, range: ClosedRange<Double>, step: Double?,
                                modes: [String] = ["staged", "continuous"], description: String) -> GestureParameterDefinition {
        .init(id: id, type: "number", unit: unit, defaultValue: value.map(GestureParameterValue.number), minimum: range.lowerBound,
              maximum: range.upperBound, step: step, interactionModes: modes, description: description)
    }
    private static func boolean(_ id: GestureParameterID, value: Bool, description: String) -> GestureParameterDefinition {
        .init(id: id, type: "boolean", unit: "boolean", defaultValue: .boolean(value), interactionModes: ["staged", "continuous"], description: description)
    }
}

public struct GestureParameterPatch: Codable, Equatable {
    public var values: [GestureParameterID: GestureParameterValue]
    public init(values: [GestureParameterID: GestureParameterValue] = [:]) { self.values = values }
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let dictionary = try c.decode([String: GestureParameterValue].self)
        values = [:]
        for key in dictionary.keys.sorted() {
            guard let id = GestureParameterID(rawValue: key) else {
                throw ExtensionDiagnostic(code: "unknown_parameter", path: "/parameters/" + key, message: "Parameter is not declared by Spira.")
            }
            values[id] = dictionary[key]!
        }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, $0.value) }))
    }
}

public struct GestureControlTarget: Codable {
    public var profileID: String
    public var edge: String
    public var parameters: GestureParameterPatch?
    public var preview: Bool
    public var valueMapping: ExtensionValueMapping?
    public var presentation: InteractionDefinition.Presentation?
    public var trigger: GestureTriggerConfiguration?
    public init(profileID: String, edge: String, parameters: GestureParameterPatch? = nil, preview: Bool = false, valueMapping: ExtensionValueMapping? = nil,
                trigger: GestureTriggerConfiguration? = nil, presentation: InteractionDefinition.Presentation? = nil) {
        self.profileID = profileID; self.edge = edge; self.parameters = parameters; self.preview = preview; self.valueMapping = valueMapping
        self.trigger = trigger; self.presentation = presentation
    }
    private enum CodingKeys: String, CodingKey { case profileID, edge, parameters, preview, valueMapping, trigger, presentation }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["profileID", "edge", "parameters", "preview", "valueMapping", "trigger", "presentation"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        profileID = try c.decode(String.self, forKey: .profileID)
        edge = try c.decode(String.self, forKey: .edge)
        parameters = (c.contains(.parameters) ? try c.decode(GestureParameterPatch.self, forKey: .parameters) : nil)
        preview = (c.contains(.preview) ? try c.decode(Bool.self, forKey: .preview) : false)
        valueMapping = c.contains(.valueMapping) ? try c.decode(ExtensionValueMapping.self, forKey: .valueMapping) : nil
        presentation = try c.decodeIfPresent(InteractionDefinition.Presentation.self, forKey: .presentation)
        trigger = c.contains(.trigger) ? try c.decode(GestureTriggerConfiguration.self, forKey: .trigger) : nil
    }
}

public struct GestureStageDescriptor: Codable {
    public var id: String
    public var signedIndex: Int
    public var near: Double
    public var far: Double
    public var actionID: String?
    public init(id: String, signedIndex: Int, near: Double, far: Double, actionID: String? = nil) {
        self.id = id; self.signedIndex = signedIndex; self.near = near; self.far = far; self.actionID = actionID
    }
}
public struct GestureStageLayoutDescription: Codable {
    public var origin: Double
    public var neutralDistance: Double
    public var stages: [GestureStageDescriptor]
    public init(origin: Double, neutralDistance: Double, stages: [GestureStageDescriptor]) {
        self.origin = origin; self.neutralDistance = neutralDistance; self.stages = stages
    }
}

public enum ProfileGestureMode: String, Codable, CaseIterable, Sendable { case inherit, custom, disabled }

public struct GestureControlDescription: Codable {
    public var profileGestureMode: ProfileGestureMode
    public var profileApplicationID: String?
    public var profileID: String
    public var edge: String
    public var mode: String
    public var isInherited: Bool { profileGestureMode == .inherit }
    public var definitions: [GestureParameterDefinition]
    public var values: [String: GestureParameterValue]
    public var constraints: [String: String]
    public var valueMapping: ExtensionValueMapping?
    public var valueMappingPolicy: ExtensionValueMappingPolicy?
    public var valueMappingPresets: [ExtensionValueMappingPreset]?
    public var stageLayout: GestureStageLayoutDescription?
    public var trigger: GestureTriggerConfiguration?
    public var triggerGeometry: GestureTriggerGeometryDescription?
    public var behaviorContract: GestureBehaviorContract?
    public var preferences: GesturePreferenceDiscovery?
    public init(profileID: String, edge: String, mode: String, definitions: [GestureParameterDefinition],
                values: [String: GestureParameterValue], constraints: [String: String],
                valueMapping: ExtensionValueMapping? = nil, valueMappingPolicy: ExtensionValueMappingPolicy? = nil, valueMappingPresets: [ExtensionValueMappingPreset]? = nil,
                stageLayout: GestureStageLayoutDescription? = nil, trigger: GestureTriggerConfiguration? = nil,
                triggerGeometry: GestureTriggerGeometryDescription? = nil, behaviorContract: GestureBehaviorContract? = nil, preferences: GesturePreferenceDiscovery? = nil, profileApplicationID: String? = nil, profileGestureMode: ProfileGestureMode = .custom) {
        self.profileID = profileID; self.edge = edge; self.mode = mode
        self.definitions = definitions; self.values = values; self.constraints = constraints
        self.valueMapping = valueMapping; self.valueMappingPolicy = valueMappingPolicy; self.valueMappingPresets = valueMappingPresets
        self.stageLayout = stageLayout
        self.trigger = trigger; self.triggerGeometry = triggerGeometry
        self.behaviorContract = behaviorContract
        self.preferences = preferences
        self.profileGestureMode = profileGestureMode
        self.profileApplicationID = profileApplicationID
    }
}
