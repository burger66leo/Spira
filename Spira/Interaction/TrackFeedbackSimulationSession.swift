import Foundation

/// Inert interaction state shared by Canvas. No clock, provider or input ownership.
struct TrackFeedbackSimulationSession {
    let binding: ResolvedGestureBinding
    private(set) var displacement = 0.0
    private(set) var selectedStage = 0
    private let actions: [SpiraAction]
    private(set) var requestedStage: Int?
    private var mapper: ContinuousValueMapper?

    init(binding: ResolvedGestureBinding, actions: [SpiraAction] = []) {
        self.binding = binding; self.actions = actions
        mapper = ContinuousValueMapper(initial: 0.5, mapping: binding.valueMapping)
    }
    mutating func reset() {
        displacement = 0; selectedStage = 0; requestedStage = nil
        mapper = ContinuousValueMapper(initial: 0.5, mapping: binding.valueMapping)
    }
    /// Terminal preview intent only. No command transport or platform effects are available here.
    mutating func finish(presentation: TrackInteractionPresentation) -> TrackInteractionPresentation {
        let requested = requestedStage
        reset()
        let action: SpiraAction?
        let tier: Int?
        if case .shuttle(let mapping) = binding.resolved.behavior {
            tier = requested == nil ? nil : 0
            action = actions.first { $0.id == mapping.control.stopActionID && $0.isEnabled && $0.isConfigured }
        } else { tier = nil; action = presentation.action }
        return .init(axis: presentation.axis, region: presentation.region, action: action,
            position: presentation.neutralPosition, selectedStage: 0, stages: presentation.stages,
            neutralPosition: presentation.neutralPosition, isTap: presentation.isTap,
            requestedStage: tier)
    }

    mutating func move(to value: Double, presentation: TrackInteractionPresentation) -> (track: TrackInteractionPresentation, value: Double?) {
        displacement = value.isFinite ? value : 0
        let position: Double
        let action: SpiraAction?
        var output: Double?
        if binding.interaction.mapping == .segmented {
            let next = GestureStageLayout(binding: binding).selected(displacement: displacement, previous: selectedStage)?.signedIndex ?? 0
            selectedStage = next
            position = binding.usesStageLayout ? min(1, max(0, presentation.neutralPosition + displacement))
                : TrackFeedbackMotion.continuousPosition(normalizedDelta: binding.normalizedContinuousDelta(for: displacement))
            if case .shuttle(let mapping) = binding.resolved.behavior {
                requestedStage = selectedStage
                let tier = requestedStage ?? 0
                let id = tier < 0 ? mapping.control.reverseActionID : tier > 0 ? mapping.control.forwardActionID : mapping.control.stopActionID
                action = actions.first { $0.id == id && $0.isEnabled && $0.isConfigured }
            } else { action = actions.first { $0.id == GestureStageLayout(binding: binding).stages.first { $0.signedIndex == selectedStage }?.actionID } }
        } else {
            let delta = binding.normalizedContinuousDelta(for: displacement)
            position = TrackFeedbackMotion.continuousPosition(normalizedDelta: delta)
            action = presentation.action
            output = mapper?.update(normalizedDelta: delta)?.value
        }
        return (.init(axis: presentation.axis, region: presentation.region, action: action,
            position: position, selectedStage: selectedStage, stages: presentation.stages,
            neutralPosition: presentation.neutralPosition, isTap: presentation.isTap, requestedStage: requestedStage), output)
    }
}
