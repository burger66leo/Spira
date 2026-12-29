import Foundation

/// Host gesture entry rules. Coordinates and tolerances are normalized to the surface.
public struct GestureTriggerZone: Codable, Equatable {
    public var id: String
    public var lower: Double
    public var upper: Double
    public var actionID: String
    public init(id: String, lower: Double, upper: Double, actionID: String) {
        self.id = id; self.lower = lower; self.upper = upper; self.actionID = actionID
    }
    private enum CodingKeys: String, CodingKey { case id, lower, upper, actionID }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["id", "lower", "upper", "actionID"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        lower = try c.decode(Double.self, forKey: .lower)
        upper = try c.decode(Double.self, forKey: .upper)
        actionID = try c.decode(String.self, forKey: .actionID)
    }
}

public struct GestureTriggerConfiguration: Codable, Equatable {
    /// First-batch edge admission: no author-controlled trigger fields are accepted.
    public static var centeredEdgeSchema: [String: Any] {
        ["type": "object", "properties": [:] as [String: Any], "additionalProperties": false]
    }
    public enum Coverage: String, Codable { case region, wholeEdge }
    public enum Reference: String, Codable { case fixed, contact }
    public enum Activation: String, Codable { case motion, tap }
    public var coverage: Coverage
    public var reference: Reference
    public var activation: Activation
    public var cornerInset: Double
    public var tapMaximumDuration: Double
    public var tapMovementTolerance: Double
    public var tapActionID: String?
    public var tapZones: [GestureTriggerZone]?
    public init(coverage: Coverage = .region, reference: Reference = .fixed, activation: Activation = .motion,
                cornerInset: Double = 0.12, tapMaximumDuration: Double = 0.35, tapMovementTolerance: Double = 0.015,
                tapActionID: String? = nil, tapZones: [GestureTriggerZone]? = nil) {
        self.coverage = coverage; self.reference = reference; self.activation = activation
        self.cornerInset = cornerInset; self.tapMaximumDuration = tapMaximumDuration
        self.tapMovementTolerance = tapMovementTolerance; self.tapActionID = tapActionID; self.tapZones = tapZones
    }
    private enum CodingKeys: String, CodingKey {
        case coverage, reference, activation, cornerInset, tapMaximumDuration, tapMovementTolerance, tapActionID, tapZones
    }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["coverage", "reference", "activation", "cornerInset", "tapMaximumDuration", "tapMovementTolerance", "tapActionID", "tapZones"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        coverage = c.contains(.coverage) ? try c.decode(Coverage.self, forKey: .coverage) : .region
        reference = c.contains(.reference) ? try c.decode(Reference.self, forKey: .reference) : .fixed
        activation = c.contains(.activation) ? try c.decode(Activation.self, forKey: .activation) : .motion
        cornerInset = c.contains(.cornerInset) ? try c.decode(Double.self, forKey: .cornerInset) : 0.12
        tapMaximumDuration = c.contains(.tapMaximumDuration) ? try c.decode(Double.self, forKey: .tapMaximumDuration) : 0.35
        tapMovementTolerance = c.contains(.tapMovementTolerance) ? try c.decode(Double.self, forKey: .tapMovementTolerance) : 0.015
        tapActionID = c.contains(.tapActionID) ? try c.decode(String.self, forKey: .tapActionID) : nil
        tapZones = c.contains(.tapZones) ? try c.decode([GestureTriggerZone].self, forKey: .tapZones) : nil
    }
    public func diagnostics(path: String = "trigger") -> [ExtensionDiagnostic] {
        var result: [ExtensionDiagnostic] = []
        func reject(_ field: String, _ message: String) {
            result.append(.init(code: "invalid_gesture_trigger", path: path + "." + field, message: message))
        }
        for (name, value, bounds) in [("cornerInset", cornerInset, 0.05...0.4),
                                     ("tapMaximumDuration", tapMaximumDuration, 0.05...1),
                                     ("tapMovementTolerance", tapMovementTolerance, 0.001...0.05)] {
            if !value.isFinite || !bounds.contains(value) { reject(name, "Use a finite value in \(bounds).") }
        }
        if activation == .motion {
            if coverage == .wholeEdge && reference != .contact { reject("reference", "Whole-edge motion uses the contact as its origin.") }
            if tapActionID != nil || tapZones != nil { reject("activation", "Tap actions belong only to tap activation.") }
        } else {
            if reference != .fixed { reject("reference", "Tap activation uses fixed regions.") }
            if (tapActionID != nil) == (tapZones != nil) { reject("tapActionID", "Provide either one tap action or tap zones.") }
            if let id = tapActionID, id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { reject("tapActionID", "Use a stable action identifier.") }
            if let zones = tapZones {
                if zones.isEmpty { reject("tapZones", "Provide at least one tap zone.") }
                var ids = Set<String>()
                for (index, zone) in zones.enumerated() {
                    let field = "tapZones.\(index)"
                    if !ExtensionPackageValidator.validLocalID(zone.id) || !ids.insert(zone.id).inserted { reject(field + ".id", "Use unique stable zone identifiers.") }
                    if zone.actionID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { reject(field + ".actionID", "Use a stable action identifier.") }
                    if !zone.lower.isFinite || !zone.upper.isFinite || !(0...1).contains(zone.lower) || !(0...1).contains(zone.upper) || zone.lower >= zone.upper {
                        reject(field, "Use bounds in [0, 1] with lower < upper.")
                    }
                }
                let sorted = zones.sorted { $0.lower < $1.lower }
                for index in sorted.indices.dropFirst() where sorted[index].lower < sorted[index - 1].upper { reject("tapZones", "Tap zones must not overlap.") }
            }
        }
        return result
    }
    public static var schema: [String: Any] {
        let action: [String: Any] = ["type": "string", "minLength": 1]
        let zone: [String: Any] = ["type": "object", "additionalProperties": false, "required": ["id", "lower", "upper", "actionID"],
            "properties": ["id": ["type": "string", "pattern": "^[A-Za-z0-9][A-Za-z0-9._-]*$"],
                           "lower": ["type": "number", "minimum": 0, "maximum": 1],
                           "upper": ["type": "number", "minimum": 0, "maximum": 1], "actionID": action]]
        return ["type": "object", "additionalProperties": false, "properties": [
            "coverage": ["type": "string", "enum": ["region", "wholeEdge"], "default": "region"],
            "reference": ["type": "string", "enum": ["fixed", "contact"], "default": "fixed"],
            "activation": ["type": "string", "enum": ["motion", "tap"], "default": "motion"],
            "cornerInset": ["type": "number", "minimum": 0.05, "maximum": 0.4, "default": 0.12],
            "tapMaximumDuration": ["type": "number", "minimum": 0.05, "maximum": 1, "default": 0.35],
            "tapMovementTolerance": ["type": "number", "minimum": 0.001, "maximum": 0.05, "default": 0.015],
            "tapActionID": action, "tapZones": ["type": "array", "minItems": 1, "items": zone]],
            "allOf": [[
                "if": ["properties": ["activation": ["const": "tap"]], "required": ["activation"]],
                "then": ["properties": ["reference": ["const": "fixed"]], "oneOf": [
                    ["required": ["tapActionID"], "not": ["required": ["tapZones"]]],
                    ["required": ["tapZones"], "not": ["required": ["tapActionID"]]]]],
                "else": ["not": ["anyOf": [["required": ["tapActionID"]], ["required": ["tapZones"]]]],
                         "if": ["properties": ["coverage": ["const": "wholeEdge"]], "required": ["coverage"]],
                         "then": ["properties": ["reference": ["const": "contact"]], "required": ["reference"]]]
            ]],
            "description": "Host trigger rules. SDK also checks activation/reference compatibility, exclusive tap targets, unique zone IDs, ordered bounds and non-overlap."]
    }
}

public struct GestureTriggerGeometryDescription: Codable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var reference: GestureTriggerConfiguration.Reference
    public var originX: Double
    public var originY: Double
    public var dynamicOrigin: Bool
    public var excludedCornerFraction: Double?
    public init(x: Double, y: Double, width: Double, height: Double, reference: GestureTriggerConfiguration.Reference,
                originX: Double, originY: Double, dynamicOrigin: Bool, excludedCornerFraction: Double? = nil) {
        self.x = x; self.y = y; self.width = width; self.height = height; self.reference = reference
        self.originX = originX; self.originY = originY; self.dynamicOrigin = dynamicOrigin; self.excludedCornerFraction = excludedCornerFraction
    }
}
