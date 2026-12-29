import Foundation
import SpiraExtensionKit

/// Pure binding edits used by native Detail and the live CLI service.
enum GestureParameterMutation {
    static func applyingTrigger(_ trigger: GestureTriggerConfiguration, to original: GestureBinding) throws -> GestureBinding {
        var binding = original; try binding.setTriggerConfiguration(trigger); return binding
    }
    static func applyingValueMapping(_ mapping: ExtensionValueMapping, to original: GestureBinding) throws -> GestureBinding {
        var binding = original
        try binding.setValueMapping(mapping)
        return binding
    }
    static func mode(of binding: GestureBinding) -> String {
        return binding.mode == .continuous ? "continuous" : "staged"
    }

    static func applying(_ patch: GestureParameterPatch, to original: GestureBinding) throws -> GestureBinding {
        let errors = GestureParameterRegistry.validate(patch, mode: mode(of: original))
        if let error = errors.first { throw ConfigurationControlDiagnostic(code: error.code, path: error.path, message: error.message) }
        var binding = original
        if var tuning = original.continuousTuning {
            if let speed = patch.values[.speed]?.number, speed != tuning.relativeSpeed {
                tuning.fullRangeDistance = GestureParameterRegistry.standardTravel / speed
            }
            if let neutral = patch.values[.neutralDistance]?.number { tuning.neutralDistance = neutral }
            if tuning != original.continuousTuning { binding.setContinuousTuning(tuning) }
        }
        if let value = patch.values[.armingSeconds]?.number { binding.armingSeconds = value }
        if let value = patch.values[.hapticEnabled]?.boolean { binding.hapticEnabled = value }
        if let value = patch.values[.freezePointer]?.boolean { binding.freezePointer = value }
        if let value = patch.values[.isEnabled]?.boolean { binding.isEnabled = value }
        if let center = patch.values[.regionCenter]?.number, center != 0.5 {
            throw ConfigurationControlDiagnostic(code: "unsupported_edge_origin", path: "/parameters/regionCenter", message: "Edge triggers are fixed at the edge midpoint.")
        }
        if let depth = patch.values[.regionDepth]?.number { binding.triggerSize.depth = depth }
        if let length = patch.values[.regionSpan]?.number { binding.triggerSize.length = length }
        return binding
    }


}

/// Named parameter writes preserve provenance, editing policy and the interaction family.
/// Source conversion and Action ownership remain in GestureSourceEdits.
extension GestureBinding {
    mutating func setValueMapping(_ mapping: ExtensionValueMapping) throws {
        guard case .continuous(var control) = interaction.operation else {
            throw ExtensionDiagnostic(code: "parameter_not_applicable", path: "/valueMapping", message: "Value mapping requires a continuous scalar control.")
        }
        if let error = mapping.diagnostics(path: "/valueMapping").first { throw error }
        if let error = valueMappingPolicy.diagnostics(from: valueMapping, to: mapping, path: "/valueMapping").first { throw error }
        guard mapping != valueMapping else { return }
        control.valueMapping = mapping
        interaction = interaction.replacingOperation(.continuous(control)).editableCopy
    }

    mutating func setContinuousTuning(_ tuning: ContinuousControlTuning) {
        guard tuning.isValid, continuousTuning != nil else { return }
        self.tuning = tuning
    }

    mutating func setTriggerConfiguration(_ candidate: GestureTriggerConfiguration) throws {
        // Native positions may be explicitly empty. Validate the same geometry/tagged shape
        // using nonempty stand-ins; package authoring still requires actual action references.
        var structural = candidate
        if structural.tapActionID == "" { structural.tapActionID = "unassigned" }
        structural.tapZones = structural.tapZones?.map { original in
            var zone = original; if zone.actionID.isEmpty { zone.actionID = "unassigned" }; return zone
        }
        if let error = structural.diagnostics(path: "/trigger").first { throw error }
        if case .shuttle = interaction.operation, candidate != .init() {
            throw ExtensionDiagnostic(code: "trigger_interaction_mismatch", path: "/trigger", message: "Shuttle requires the centered trigger.")
        }
        if candidate.activation == .motion && candidate.reference == .contact && interaction.update == .selection {
            throw ExtensionDiagnostic(code: "trigger_reference_not_supported", path: "/trigger/reference", message: "Contact-relative motion requires a continuous control; positional stages use a fixed reference.")
        }
        if let connections = slotBindings {
            slotBindings = connections.compactMap { original in
                var connection = original
                connection.tapTarget = original.tapTarget == true && candidate.tapActionID == connection.actionID ? true : nil
                connection.tapZoneIDs = original.tapZoneIDs?.filter { id in
                    candidate.tapZones?.contains { $0.id == id && $0.actionID == connection.actionID } == true
                }
                if connection.negativeStages.isEmpty && connection.positiveStages.isEmpty && connection.tapTarget != true && connection.tapZoneIDs?.isEmpty != false { return nil }
                return connection
            }
        }
        triggerConfiguration = candidate
    }

    mutating func setPresentation(_ presentation: InteractionDefinition.Presentation) {
        guard presentationChoices.contains(presentation) else { return }
        interaction.presentation = presentation
    }
}

/// Structural edits operate only on an already-custom definition; they never resolve or detach a template.
enum GestureCustomMutation {
    static func settingStageCount(_ requested: Int, in original: GestureBinding) throws -> GestureBinding {
        guard !original.hasAuthoringConstraints,
              case .staged(let stages) = original.interaction.operation else { throw ConfigurationOperationError.stalePreview }
        let count = min(5, max(1, requested))
        let selection = (0..<count).map { index in
            GestureStage(negativeActionID: stages.indices.contains(index) ? stages[index].negativeActionID : "",
                positiveActionID: stages.indices.contains(index) ? stages[index].positiveActionID : "")
        }
        var result = original
        result.interaction = original.interaction.replacingOperation(.staged(selection)).editableCopy
        result.tuning = nil
        return result
    }
}

/// The chosen interaction is independent of where its recipe came from.
enum GestureOperation: CaseIterable, Hashable {
    case stages, tap, continuous, shuttle
    static let editableCases: [Self] = [.stages, .continuous]
    init(binding: GestureBinding) {
        switch InteractionEditingCapabilities(binding: binding).kind {
        case .regions, .dial: self = .stages
        case .tap: self = .tap
        case .value: self = .continuous
        case .shuttle: self = .shuttle
        }
    }
    /// Tap is a prepared draft: its first action and activation commit together later.
    func preparing(_ binding: GestureBinding) -> GestureBinding? {
        guard InteractionEditingCapabilities(binding: binding).operations.contains(self), self != Self(binding: binding) else { return nil }
        var next = binding
        next.triggerConfiguration = .init()
        switch self {
        case .stages, .tap:
            next.interaction = .staged([])
            guard let staged = try? GestureCustomMutation.settingStageCount(1, in: next) else { return nil }
            next = staged
            if self == .tap {
                next.triggerConfiguration = .init(activation: .tap, tapActionID: "pending.tap")
                next.armingSeconds = min(binding.armingSeconds, next.triggerConfiguration.tapMaximumDuration)
            }
        case .shuttle: return nil
        case .continuous:
            next.interaction = .continuous(.init())
            next.tuning = ContinuousControlTuning.defaults(for: next.interaction)
        }
        return next
    }
}

/// Shared editing rules for Settings presentation, admission and pure operation preparation.
/// These permissions do not replace position checks or complete configuration validation.
struct InteractionEditingCapabilities: Equatable {
    enum Kind: Equatable { case regions, tap, value, shuttle, dial }
    let kind: Kind
    let available: Bool
    let requiresCustomCopy: Bool
    let commands: Bool
    let layout: Bool
    let trigger: Bool
    let response: Bool
    let feedback: Bool
    let parameters: Bool
    let convertSource: Bool
    let operations: [GestureOperation]
    init(kind: Kind, available: Bool, custom: Bool) {
        self.kind = kind; self.available = available; requiresCustomCopy = !custom
        commands = available && custom
        layout = available && custom && (kind == .regions || kind == .tap)
        trigger = available && custom && kind != .dial
        response = available && (kind == .value || kind == .shuttle)
        feedback = available
        parameters = available && kind != .dial
        convertSource = available && !custom
        operations = available && custom && kind != .dial
            ? GestureOperation.editableCases + (kind == .shuttle ? [.shuttle] : []) : []
    }
    init(binding: GestureBinding) {
        self.init(binding: binding, resolved: binding.resolvedGesture(actions: [])?.resolved)
    }
    init(binding: GestureBinding, resolved: CompiledInteraction?) {
        self.init(kind: resolved.map { Self.kind(of: $0.behavior) } ?? .regions,
                  available: resolved != nil, custom: !binding.hasAuthoringConstraints)
    }
    static func kind(of behavior: CompiledInteraction.Behavior) -> Kind {
        switch behavior {
        case .valueAdjustment: return .value
        case .shuttle: return .shuttle
        case .commandSelection(let layout):
            switch layout { case .linearRegions: return .regions; case .tapTargets: return .tap; case .rotaryMenu: return .dial }
        }
    }
    /// Authored slots retain their explicit connections. Ordinary assignments require an
    /// unlocked editing policy, independent of whether the source was bundled or imported.
    static func allowsActionComposition(_ slot: ActionPlacement.Slot, in binding: GestureBinding) -> Bool {
        switch slot {
        case .dial: return false
        case .template(let id): return binding.slotBindings?.contains { $0.id == id } == true
        default: return binding.allowsDirectActionEditing
        }
    }
    static func allowsTapComposition(_ binding: GestureBinding) -> Bool {
        allowsActionComposition(.tap(nil), in: binding) && binding.triggerConfiguration.activation == .tap
    }
}

/// Coverage and movement origin stay separate; choices only describe valid motion combinations.
enum MotionTriggerChoice: Hashable {
    case regionFixed, regionContact, wholeEdgeContact
    static func supported(by binding: GestureBinding) -> [Self] {
        let model = InteractionEditingCapabilities(binding: binding)
        guard model.kind != .tap else { return [] }
        if model.kind == .regions { return [.regionFixed] }
        if model.kind == .shuttle { return [.regionFixed] }
        return [.regionFixed, .regionContact, .wholeEdgeContact]
    }
    init(trigger: GestureTriggerConfiguration) {
        self = trigger.coverage == .wholeEdge ? .wholeEdgeContact : trigger.reference == .contact ? .regionContact : .regionFixed
    }
    var trigger: GestureTriggerConfiguration {
        .init(coverage: self == .wholeEdgeContact ? .wholeEdge : .region,
              reference: self == .regionFixed ? .fixed : .contact)
    }
    func applying(to binding: GestureBinding) throws -> GestureBinding {
        guard Self.supported(by: binding).contains(self) else { throw ConfigurationOperationError.invalidFormat }
        var next = binding
        if self == .wholeEdgeContact { next.armingSeconds = max(0.15, next.armingSeconds) }
        var changed = binding.triggerConfiguration
        changed.coverage = trigger.coverage; changed.reference = trigger.reference
        return try GestureParameterMutation.applyingTrigger(changed, to: next)
    }
}
