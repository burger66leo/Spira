#if DEBUG
import Foundation

@MainActor enum GestureFeedbackFixture {
    static func navigate(_ state: GestureFeedbackState, position: Double, selectedStage: Int) {
        guard let track = state.track else { return }
        state.track = .init(axis: track.axis, region: track.region,
            action: track.stages.isEmpty ? track.action : track.stages.first { $0.id == selectedStage }?.action,
            position: position, selectedStage: selectedStage, stages: track.stages,
            neutralPosition: track.neutralPosition, isTap: track.isTap)
    }
    static func shuttle(displacement: Double) -> GestureFeedbackState {
        let definition = (try! GestureSourceAdapter.definitions(from: AppPackageResources.resolve, locale: "en")).first!
        var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        binding.interaction = definition.interaction.editableCopy
        binding.editingPolicy = .authored(interaction: definition.interaction, actions: definition.actions)
        binding.localActions = definition.actions
        binding.triggerConfiguration = .init()
        binding.tuning = ContinuousControlTuning.defaults(for: binding.interaction)
        let resolved = binding.resolvedGesture(actions: definition.actions)!
        var session = TrackFeedbackSimulationSession(binding: resolved.snapshot, actions: definition.actions)
        let state = GestureFeedbackState()
        state.track = .init(axis: .horizontal, region: .top, action: nil, position: 0.5, selectedStage: 0, stages: [])
        drag(state, displacement: displacement, session: &session)
        return state
    }
    static func binding(vertical: Bool, staged: Bool) -> GestureBinding {
        let configuration = SpiraConfiguration.demo
        let axis: GestureAxis = vertical ? .vertical : .horizontal
        let candidates = configuration.defaultProfile.gestureBindings.filter {
            staged ? $0.usesStageLayout && $0.stageCount > 0 : $0.isScalarInteraction && !$0.usesStageLayout
        }
        var binding = candidates.first { $0.axis == axis } ?? candidates.first!
        binding.axis = axis
        binding.startRegion = vertical ? .left : .bottom
        return binding
    }

    static func sampleDisplacement(binding: GestureBinding, staged: Bool) -> Double {
        staged ? 0.35 : binding.motionThreshold + binding.fullRangeDistance * 0.4
    }

    static func drag(_ state: GestureFeedbackState, displacement: Double, session: inout TrackFeedbackSimulationSession) {
        guard let track = state.track else { return }
        let output = session.move(to: displacement, presentation: track)
        state.track = output.track
        state.detail = output.track.requestedStage.map { String(localized: ShuttleCommand.requestedTierResource($0)) }
            ?? output.value?.formatted(.percent.precision(.fractionLength(0)).locale(LocalizationContext.locale))
    }

    static func track(vertical: Bool = false, staged: Bool = false, stageCount: Int? = nil) -> GestureFeedbackState {
        let state = GestureFeedbackState()
        let configuration = SpiraConfiguration.demo
        var binding = binding(vertical: vertical, staged: staged)
        if staged, let stageCount {
            binding.editingPolicy = .unrestricted
            binding = try! GestureCustomMutation.settingStageCount(stageCount, in: binding)
        }
        let layout = GestureStageLayout(binding: binding)
        let origin = staged ? layout.origin : 0.5
        let stages = staged ? layout.stages.map { stage -> TrackStagePresentation in
            let actionID = stage.actionID
            return .init(id: stage.signedIndex,
                position: origin + (stage.signedIndex < 0 ? -1 : 1) * (stage.near + stage.far) / 2,
                action: configuration.actions.first { $0.id == actionID })
        } : []
        state.track = .init(axis: binding.axis, region: binding.startRegion,
            action: staged ? nil : configuration.actions.first { $0.id == binding.continuousActionID },
            position: origin, selectedStage: 0, stages: stages, neutralPosition: origin)
        guard let snapshot = binding.resolvedSnapshot else { preconditionFailure("Preview requires a resolved gesture.") }
        var session = TrackFeedbackSimulationSession(binding: snapshot, actions: configuration.actions)
        drag(state, displacement: sampleDisplacement(binding: binding, staged: staged), session: &session)
        return state
    }
}
#endif
