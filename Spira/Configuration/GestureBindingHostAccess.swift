import Foundation
import SpiraExtensionKit

/// Read-only host projections. All writes belong to explicit parameter, structure or source edits.
extension GestureBinding {
    var authoredOrigin: ContentOrigin? { hasAuthoringConstraints ? origin : nil }
    var allowsDirectActionEditing: Bool { !hasAuthoringConstraints }
    var isBehaviorAvailable: Bool { true }
    var mode: GestureMode { if case .staged = interaction.operation { return .discrete }; return .continuous }
    var negativeActionIDs: [String] {
        if case .staged(let stages) = interaction.operation { return stages.map(\.negativeActionID) }; return []
    }
    var positiveActionIDs: [String] {
        if case .staged(let stages) = interaction.operation { return stages.map(\.positiveActionID) }; return []
    }
    var continuousActionID: String? {
        if case .continuous(let control) = interaction.operation { return control.actionID }; return nil
    }
    var referencedActionIDs: [String] {
        let shuttleIDs: [String] = { if case .shuttle(let c) = interaction.operation { return c.actionIDs }; return [] }()
        let resolved = shuttleIDs + negativeActionIDs + positiveActionIDs + (continuousActionID.map { [$0] } ?? []) + triggerActionIDs
        let retained = Array(editingPolicy.actionRequirements.keys)
            + (slotBindings?.map(\.actionID) ?? [])
        return resolved + Set(retained).sorted().filter { !resolved.contains($0) }
    }

    var stageCount: Int {
        if case .staged(let stages) = interaction.operation { return stages.count }; return 0
    }

    /// Activation begins outside the shared start band, including continuous controls.
    var motionThreshold: Double { resolvedSnapshot?.motionThreshold ?? Self.stageCancelDistance }

    func stageThresholds(negative: Bool) -> [Double] { resolvedSnapshot?.stageThresholds(negative: negative) ?? [] }

    var behaviorContract: GestureBehaviorContract {
        interaction.behaviorContract(trigger: triggerConfiguration)
    }
    var isScalarInteraction: Bool { behaviorContract.requiresValueSession }
    var usesStageLayout: Bool { behaviorContract.usesStageLayout }
    var valueMapping: ExtensionValueMapping {
        if case .continuous(let control) = interaction.operation { return control.valueMapping ?? .init() }
        return .init()
    }
    var valueMappingPolicy: ExtensionValueMappingPolicy { editingPolicy.valueMappingPolicy ?? .init() }
    var valueMappingPresets: [ExtensionValueMappingPreset] { editingPolicy.valueMappingPresets ?? [] }
    var defaultValueMapping: ExtensionValueMapping { editingPolicy.defaultValueMapping ?? .init() }

    var continuousTuning: ContinuousControlTuning? { tuning }

    /// One response calculation for live sessions and inert feedback simulations.
    func normalizedContinuousDelta(for displacement: Double, initialOffset: Double = 0) -> Double {
        resolvedSnapshot?.normalizedContinuousDelta(for: displacement, initialOffset: initialOffset) ?? 0
    }

    var presentationChoices: [InteractionDefinition.Presentation] {
        guard isBehaviorAvailable, triggerConfiguration.activation == .motion else { return [] }
        switch interaction.operation {
        case .staged, .shuttle: return [.regions, .rail]
        case .continuous: return [.rail]
        case .rotary: return [.ring]
        }
    }

    var hasAuthoringConstraints: Bool { !editingPolicy.allowsStructuralChanges }
}
