import Foundation

/// One authoring contract shared by packages, native custom bindings and Dial.
/// Factories select a validated execution recipe; presentation is independent of timing.
public struct InteractionDefinition: Codable, Equatable {
    public enum Operation: Equatable {
        case staged([ExtensionStage])
        case continuous(ExtensionContinuousControl)
        case shuttle(ExtensionShuttleControl)
        case rotary([String])
    }
    public enum Presentation: String, Codable { case regions, rail, ring }
    public enum Mapping: String, Codable { case segmented, continuous, rotary }
    public enum Update: String, Codable { case selection, immediate, continuous }
    public enum Release: String, Codable { case executeSelection, retainValue, stop }
    public enum Execution: String, Codable { case command, scalar, shuttle }
    public var operation: Operation
    public var presentation: Presentation
    public init(operation: Operation, presentation: Presentation) {
        self.operation = operation; self.presentation = presentation
    }
    public static func staged(_ stages: [ExtensionStage]) -> Self { .init(operation: .staged(stages), presentation: .regions) }
    public static func continuous(_ control: ExtensionContinuousControl) -> Self { .init(operation: .continuous(control), presentation: .rail) }
    public static func shuttle(_ control: ExtensionShuttleControl) -> Self { .init(operation: .shuttle(control), presentation: .rail) }
    public static func rotary(_ ids: [String]) -> Self { .init(operation: .rotary(ids), presentation: .ring) }
    public func replacingOperation(_ operation: Operation) -> Self {
        let value = Self(operation: operation, presentation: presentation)
        if value.supportsPresentation { return value }
        switch operation {
        case .staged(let stages): return .staged(stages)
        case .continuous(let control): return .continuous(control)
        case .shuttle(let control): return .shuttle(control)
        case .rotary(let ids): return .rotary(ids)
        }
    }
    public var mapping: Mapping {
        switch operation { case .staged, .shuttle: .segmented; case .continuous: .continuous; case .rotary: .rotary }
    }
    public var update: Update {
        switch operation { case .staged, .rotary: .selection; case .shuttle: .immediate; case .continuous: .continuous }
    }
    public var release: Release {
        switch operation { case .staged, .rotary: .executeSelection; case .shuttle: .stop; case .continuous: .retainValue }
    }
    public var execution: Execution {
        switch operation { case .staged, .rotary: .command; case .continuous: .scalar; case .shuttle: .shuttle }
    }
    public var supportsPresentation: Bool {
        switch operation {
        case .staged, .shuttle: presentation == .regions || presentation == .rail
        case .continuous: presentation == .rail
        case .rotary: presentation == .ring
        }
    }
    public var actionIDs: [String] {
        switch operation {
        case .staged(let stages): stages.flatMap { [$0.negativeActionID, $0.positiveActionID] }
        case .continuous(let control): control.actionID.map { [$0] } ?? []
        case .shuttle(let control): control.actionIDs
        case .rotary(let ids): ids
        }
    }
    private enum CodingKeys: String, CodingKey { case mode, presentation, stages, control, actionIDs }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let mode = try c.decode(String.self, forKey: .mode)
        presentation = try c.decode(Presentation.self, forKey: .presentation)
        switch mode {
        case "staged":
            try checkFields(decoder, ["mode", "presentation", "stages"])
            operation = .staged(try c.decode([ExtensionStage].self, forKey: .stages))
        case "continuous":
            try checkFields(decoder, ["mode", "presentation", "control"])
            operation = .continuous(try c.decode(ExtensionContinuousControl.self, forKey: .control))
        case "shuttle":
            try checkFields(decoder, ["mode", "presentation", "control"])
            operation = .shuttle(try c.decode(ExtensionShuttleControl.self, forKey: .control))
        case "rotary":
            try checkFields(decoder, ["mode", "presentation", "actionIDs"])
            operation = .rotary(try c.decode([String].self, forKey: .actionIDs))
        default:
            throw ExtensionDiagnostic(code: "invalid_interaction_recipe", path: wirePath(decoder.codingPath) + ".mode", message: "Choose staged, continuous, shuttle or rotary.")
        }
        guard supportsPresentation else {
            throw ExtensionDiagnostic(code: "invalid_interaction_recipe", path: wirePath(decoder.codingPath) + ".presentation", message: "Presentation must match a supported interaction.")
        }
    }
    public func encode(to encoder: Encoder) throws {
        guard supportsPresentation else { throw ExtensionDiagnostic(code: "invalid_interaction_recipe", path: wirePath(encoder.codingPath), message: "Unsupported presentation.") }
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(presentation, forKey: .presentation)
        switch operation {
        case .staged(let stages):
            try c.encode("staged", forKey: .mode)
            try c.encode(stages, forKey: .stages)
        case .continuous(let control):
            try c.encode("continuous", forKey: .mode)
            try c.encode(control, forKey: .control)
        case .shuttle(let control):
            try c.encode("shuttle", forKey: .mode)
            try c.encode(control, forKey: .control)
        case .rotary(let ids):
            try c.encode("rotary", forKey: .mode)
            try c.encode(ids, forKey: .actionIDs)
        }
    }
}

extension InteractionDefinition {
    /// Materialized custom definitions have no source-owned edit restrictions.
    public var editableCopy: Self {
        var result = self
        if case .continuous(var control) = operation {
            control.valueMappingPolicy = nil; control.valueMappingPresets = nil
            result.operation = .continuous(control)
        }
        return result
    }
    public func negativeStageIndices(referencing id: String) -> [Int] {
        guard case .staged(let value) = operation else { return [] }
        return value.indices.filter { value[$0].negativeActionID == id }
    }
    public func positiveStageIndices(referencing id: String) -> [Int] {
        guard case .staged(let value) = operation else { return [] }
        return value.indices.filter { value[$0].positiveActionID == id }
    }
    public func remappingActions(_ mapping: [String: String]) -> Self {
        var result = self
        switch operation {
        case .staged(let value):
            result.operation = .staged(value.map {
                .init(negativeActionID: mapping[$0.negativeActionID] ?? $0.negativeActionID,
                      positiveActionID: mapping[$0.positiveActionID] ?? $0.positiveActionID)
            })
        case .shuttle(var control):
            control.reverseActionID = mapping[control.reverseActionID] ?? control.reverseActionID
            control.stopActionID = mapping[control.stopActionID] ?? control.stopActionID
            control.forwardActionID = mapping[control.forwardActionID] ?? control.forwardActionID
            result.operation = .shuttle(control)
        case .continuous(var control):
            control.actionID = control.actionID.map { mapping[$0] ?? $0 }
            result.operation = .continuous(control)
        case .rotary(let ids): result.operation = .rotary(ids.map { mapping[$0] ?? $0 })
        }
        return result
    }
}
