import Foundation
import SpiraExtensionKit

/// Immutable execution inputs. Templates are resolved before entering recognition/session code.
struct ResolvedGestureBinding {
    let source: GestureBinding
    let interaction: InteractionDefinition
    let resolved: CompiledInteraction
    init(source: GestureBinding, interaction: InteractionDefinition, actions: [SpiraAction] = []) {
        self.source = source; self.interaction = interaction
        resolved = .edge(source: source, interaction: interaction, actions: actions)
    }
    private var input: CompiledInteraction.EdgeInput {
        guard case .edgeContact(let input) = resolved.input else {
            preconditionFailure("An edge snapshot requires resolved edge input")
        }
        return input
    }
    var id: String { source.id }
    var startRegion: GestureStartRegion { input.region }
    var startRect: NormalizedRect { input.startRect }
    var axis: GestureAxis { input.axis }
    var fingerCount: Int { input.fingerCount }
    var armingSeconds: Double { input.armingSeconds }
    var neutralDistance: Double {
        switch resolved.behavior {
        case .valueAdjustment(let mapping): mapping.neutralDistance
        case .shuttle(let mapping): mapping.neutralDistance
        case .commandSelection: GestureBinding.stageCancelDistance
        }
    }
    var isEnabled: Bool { resolved.isEnabled }
    var hapticEnabled: Bool { resolved.feedback.hapticEnabled }
    var freezePointer: Bool { resolved.feedback.freezePointer ?? true }
    var triggerConfiguration: GestureTriggerConfiguration { input.trigger }
    var resolvedTrigger: GestureTriggerGeometry { input.geometry }
    var fixedOrigin: CGPoint { input.geometry.fixedOrigin }
    var fixedAxisOrigin: Double { axis == .horizontal ? fixedOrigin.x : fixedOrigin.y }
    var activationRect: NormalizedRect { input.geometry.activationRect }
    func acceptsStart(_ finger: Finger) -> Bool {
        finger.state != 5 && finger.x.isFinite && finger.y.isFinite && activationRect.contains(finger)
    }
    var referencedActionIDs: [String] {
        let commands: [String]
        switch interaction.operation {
        case .rotary(let ids): commands = ids
        case .staged(let value): commands = value.flatMap { [$0.negativeActionID, $0.positiveActionID] }
        case .shuttle(let control): commands = control.actionIDs
        case .continuous(let control): commands = control.actionID.map { [$0] } ?? []
        }
        return commands + source.triggerActionIDs
    }
    var stageCount: Int { if case .staged(let value) = interaction.operation { return value.count }; return 0 }
    var motionThreshold: Double {
        if interaction.update != .selection {
            return neutralDistance
        }
        return GestureBinding.stageCancelDistance
    }
    var shuttleControl: ShuttleControl? { if case .shuttle(let c) = interaction.operation { return c }; return nil }
    var continuousActionID: String? { if case .continuous(let control) = interaction.operation { return control.actionID }; return nil }
    var fullRangeDistance: Double { source.fullRangeDistance }
    var valueMapping: ExtensionValueMapping { if case .continuous(let control) = interaction.operation { return control.valueMapping ?? .init() }; return .init() }
    func stageThresholds(negative: Bool) -> [Double] {
        guard stageCount > 0 else { return [] }
        let available = negative ? fixedAxisOrigin : 1 - fixedAxisOrigin
        guard available > GestureBinding.stageCancelDistance else { return [] }
        let width = (available - GestureBinding.stageCancelDistance) / Double(stageCount)
        return (0..<stageCount).map { GestureBinding.stageCancelDistance + Double($0) * width }
    }
    func normalizedContinuousDelta(for displacement: Double, initialOffset: Double = 0) -> Double {
        ContinuousControlTuning(fullRangeDistance: fullRangeDistance)
            .normalizedDelta(for: displacement, neutralDistance: motionThreshold, initialOffset: initialOffset)
    }
}

struct ResolvedGesture {
    let binding: GestureBinding
    let snapshot: ResolvedGestureBinding
    let actions: [SpiraAction]
    init?(binding: GestureBinding, actions: [SpiraAction]) {
        let interaction = binding.interaction.editableCopy
        guard interaction.supportsPresentation else { return nil }
        if case .rotary = interaction.operation { return nil }
        guard let effective = try? InteractionOwnership.effectiveActions(actions, scope: binding.scope) else { return nil }
        self.binding = binding; self.actions = effective
        snapshot = .init(source: binding, interaction: interaction, actions: effective)
    }
    var resolved: CompiledInteraction { snapshot.resolved }
    var shuttleCommands: ShuttleCommands? { resolved.shuttleCommands }
    func action(_ id: String?) -> SpiraAction? {
        guard let id else { return nil }
        return actions.first { $0.id == id && $0.isEnabled && $0.isConfigured }
    }
}
