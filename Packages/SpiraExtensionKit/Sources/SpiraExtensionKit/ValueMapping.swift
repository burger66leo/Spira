import Foundation

/// Shared by package validation, native configuration validation and snapshot checks.
public enum ExtensionValueMappingValidation {
    public static func diagnostics(mapping: ExtensionValueMapping?, policy: ExtensionValueMappingPolicy?, presets: [ExtensionValueMappingPreset]? = nil, path: String) -> [ExtensionDiagnostic] {
        var result = mapping?.diagnostics(path: path + ".valueMapping") ?? []
        if let policy {
            if mapping == nil {
                result.append(.init(code: "missing_value_mapping", path: path + ".valueMappingPolicy", message: "A policy requires a value mapping."))
            }
            result += policy.definitionDiagnostics(path: path + ".valueMappingPolicy")
            if let mapping { result += policy.constraintDiagnostics(mapping, path: path + ".valueMapping") }
        }
        if let presets {
            if mapping == nil { result.append(.init(code: "missing_value_mapping", path: path + ".valueMappingPresets", message: "Recommendations require an explicit default value mapping.")) }
            if presets.count > 12 { result.append(.init(code: "too_many_value_presets", path: path + ".valueMappingPresets", message: "At most 12 recommendations are supported.")) }
            var ids = Set<String>()
            for (index, preset) in presets.enumerated() {
                let pp = path + ".valueMappingPresets.\(index)"
                if !ExtensionPackageValidator.validLocalID(preset.id) || !ids.insert(preset.id).inserted {
                    result.append(.init(code: "invalid_value_preset_id", path: pp + ".id", message: "Recommendation IDs must be valid and unique."))
                }
                if preset.title["en"]?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false ||
                    preset.title.contains(where: { $0.key.isEmpty || $0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                    result.append(.init(code: "invalid_value_preset_title", path: pp + ".title", message: "Provide a nonempty English title and nonempty translations."))
                }
                result += preset.valueMapping.diagnostics(path: pp + ".valueMapping")
                if let mapping { result += (policy ?? .init()).diagnostics(from: mapping, to: preset.valueMapping, path: pp + ".valueMapping") }
            }
        }
        return result
    }
}

/// Bounds for one smooth relative scalar control. Command stages are a separate interaction.
public struct ExtensionValueMapping: Codable, Equatable {
    public var minimum: Double
    public var maximum: Double
    public init(minimum: Double = 0, maximum: Double = 1) {
        self.minimum = minimum; self.maximum = maximum
    }
    private enum CodingKeys: String, CodingKey { case minimum, maximum }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["minimum", "maximum"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        minimum = c.contains(.minimum) ? try c.decode(Double.self, forKey: .minimum) : 0
        maximum = c.contains(.maximum) ? try c.decode(Double.self, forKey: .maximum) : 1
    }
    public func diagnostics(path: String = "valueMapping") -> [ExtensionDiagnostic] {
        var result: [ExtensionDiagnostic] = []
        for (field, value) in [("minimum", minimum), ("maximum", maximum)] {
            if !value.isFinite || !(0...1).contains(value) {
                result.append(.init(code: "invalid_value_range", path: path + "." + field, message: "Value must be finite and in [0, 1]."))
            }
        }
        if minimum.isFinite && maximum.isFinite && minimum >= maximum {
            result.append(.init(code: "invalid_value_range", path: path + ".maximum", message: "Maximum must be greater than minimum."))
        }
        return result
    }
    public static var schema: [String: Any] {
        ["type": "object", "additionalProperties": false, "properties": [
            "minimum": ["type": "number", "minimum": 0, "maximum": 1, "default": 0],
            "maximum": ["type": "number", "minimum": 0, "maximum": 1, "default": 1]
        ], "description": "Normalized bounds for smooth relative output. SDK additionally checks minimum < maximum."]
    }
}

public enum ExtensionValueMappingField: String, Codable, CaseIterable { case range }

/// Author bounds are independent from recommended ranges and platform-wide field bounds.
public struct ExtensionValueMappingConstraints: Codable, Equatable {
    public var minimum: Double?
    public var maximum: Double?
    public init(minimum: Double? = nil, maximum: Double? = nil) {
        self.minimum = minimum; self.maximum = maximum
    }
    private enum CodingKeys: String, CodingKey { case minimum, maximum }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["minimum", "maximum"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        minimum = c.contains(.minimum) ? try c.decode(Double.self, forKey: .minimum) : nil
        maximum = c.contains(.maximum) ? try c.decode(Double.self, forKey: .maximum) : nil
    }
    public func diagnostics(path: String = "constraints") -> [ExtensionDiagnostic] {
        var result: [ExtensionDiagnostic] = []
        func issue(_ field: String) { result.append(.init(code: "invalid_value_constraint", path: path + "." + field, message: "Bounds must be finite, ordered and inside [0, 1].")) }
        if let minimum, !minimum.isFinite || !(0...1).contains(minimum) { issue("minimum") }
        if let maximum, !maximum.isFinite || !(0...1).contains(maximum) { issue("maximum") }
        if (minimum ?? 0) >= (maximum ?? 1) { issue("maximum") }
        return result
    }
    public static var schema: [String: Any] {
        ["type": "object", "additionalProperties": false, "properties": [
            "minimum": ["type": "number", "minimum": 0, "maximum": 1],
            "maximum": ["type": "number", "minimum": 0, "maximum": 1]
        ]]
    }
}

public struct ExtensionValueMappingPreset: Codable, Equatable {
    public var id: String
    public var title: [String: String]
    public var valueMapping: ExtensionValueMapping
    public init(id: String, title: [String: String], valueMapping: ExtensionValueMapping) {
        self.id = id; self.title = title; self.valueMapping = valueMapping
    }
    private enum CodingKeys: String, CodingKey { case id, title, valueMapping }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["id", "title", "valueMapping"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); title = try c.decode([String: String].self, forKey: .title)
        valueMapping = try c.decode(ExtensionValueMapping.self, forKey: .valueMapping)
    }
    public static var schema: [String: Any] {
        ["type": "array", "maxItems": 12, "items": ["type": "object", "additionalProperties": false,
            "required": ["id", "title", "valueMapping"], "properties": [
                "id": ["type": "string", "pattern": "^[A-Za-z0-9][A-Za-z0-9._-]*$"],
                "title": ["type": "object", "required": ["en"], "additionalProperties": ["type": "string", "minLength": 1]],
                "valueMapping": ExtensionValueMapping.schema
            ]]]
    }
}

public struct ExtensionValueMappingPolicy: Codable, Equatable {
    public var editableFields: [ExtensionValueMappingField]
    public var constraints: ExtensionValueMappingConstraints?
    public init(editableFields: [ExtensionValueMappingField] = ExtensionValueMappingField.allCases, constraints: ExtensionValueMappingConstraints? = nil) {
        self.editableFields = editableFields; self.constraints = constraints
    }
    private enum CodingKeys: String, CodingKey { case editableFields, constraints }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["editableFields", "constraints"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        editableFields = try c.decode([ExtensionValueMappingField].self, forKey: .editableFields)
        constraints = c.contains(.constraints) ? try c.decode(ExtensionValueMappingConstraints.self, forKey: .constraints) : nil
    }
    public func definitionDiagnostics(path: String = "valueMappingPolicy") -> [ExtensionDiagnostic] {
        var result = constraints?.diagnostics(path: path + ".constraints") ?? []
        if Set(editableFields).count != editableFields.count {
            result.append(.init(code: "duplicate_editable_field", path: path + ".editableFields", message: "Editable fields must be unique."))
        }
        return result
    }
    public func constraintDiagnostics(_ candidate: ExtensionValueMapping, path: String = "valueMapping") -> [ExtensionDiagnostic] {
        guard let constraints else { return [] }
        var result: [ExtensionDiagnostic] = []
        func issue(_ field: String) { result.append(.init(code: "value_mapping_constraint", path: path + "." + field, message: "Value is outside this template's allowed settings.")) }
        if candidate.minimum < (constraints.minimum ?? 0) || candidate.maximum > (constraints.maximum ?? 1) { issue("range") }
        return result
    }
    public func allowsChanges(from original: ExtensionValueMapping, to candidate: ExtensionValueMapping) -> Bool {
        diagnostics(from: original, to: candidate).isEmpty
    }
    public func diagnostics(from original: ExtensionValueMapping, to candidate: ExtensionValueMapping, path: String = "valueMapping") -> [ExtensionDiagnostic] {
        let locked = original != candidate && !editableFields.contains(.range)
        return definitionDiagnostics(path: path + ".policy") + candidate.diagnostics(path: path) + constraintDiagnostics(candidate, path: path) + (locked ? [
            .init(code: "value_mapping_locked", path: path + ".range", message: "The template does not allow changing this range.")
        ] : [])
    }
    public static var schema: [String: Any] {
        ["type": "object", "required": ["editableFields"], "additionalProperties": false, "properties": [
            "editableFields": ["type": "array", "items": ["enum": ["range"]], "uniqueItems": true],
            "constraints": ExtensionValueMappingConstraints.schema
        ]]
    }
}
