import Foundation
import SpiraExtensionKit

enum TrackGestureEvent {
    case selection(SpiraAction?, crossedZones: Int)
    case shuttle(ShuttleCommands, tier: Int, crossedTiers: Int)
    case continuous(SpiraAction, normalizedDelta: Double, crossedDetents: Int)
    case finished(SpiraAction?, commitContinuous: Bool)
    case cancelled(GestureCancellationReason)
}

/// Maps recognized geometry to a snapshotted binding's actions and feedback policy.
final class TrackGestureSession {
    private let recognizer = TrackGestureRecognizer()
    private(set) var gesture: ResolvedGesture?
    private var selection = InteractionSelectionState()
    private var hasLiveRequest = false
    private var slot: Int { selection.selected }
    var requestedStage: Int? { hasLiveRequest ? selection.selected : nil }
    private var selectedAction: SpiraAction?
    private var detent = 0
    private var lastContinuousDelta = 0.0
    private var completed = false
    private var phase: TrackpadObservationPhase?
    private var cancellationReason: GestureCancellationReason?
    var state: TrackGestureState { recognizer.state }
    var candidatePointerFrozen: Bool { !completed && recognizer.candidateReady && gesture?.snapshot.freezePointer == true }

    var observationSnapshot: TrackpadObservationSnapshot {
        var value = TrackpadObservationSnapshot()
        value.phase = phase ?? TrackpadObservationPhase(rawValue: String(describing: state)) ?? .idle
        if phase == nil && recognizer.armingProgress < 1 && state == .recognizing { value.phase = .waiting }
        value.cancellationReason = cancellationReason
        value.current = recognizer.current; value.armingProgress = recognizer.armingProgress
        value.requestedStage = phase == .committed && requestedStage != nil ? 0 : (cancellationReason == nil ? requestedStage : nil)
        value.binding = gesture?.binding; value.start = recognizer.start; value.signedStage = slot
        value.candidateActionID = selectedAction?.id ?? (gesture?.snapshot.isScalarInteraction == true ? gesture?.action(gesture?.snapshot.continuousActionID)?.id : nil)
        if let control = gesture?.snapshot.shuttleControl {
            let requested = value.requestedStage ?? 0
            value.candidateActionID = requested < 0 ? control.reverseActionID : requested > 0 ? control.forwardActionID : control.stopActionID
        }
        if cancellationReason != nil { value.candidateActionID = nil }
        if gesture?.snapshot.shuttleControl != nil,
           let action = gesture?.action(value.candidateActionID), case .keyboardShortcut = action.configuration {
            value.requestedAction = action
        }
        value.continuousProgress = gesture?.snapshot.interaction.presentation == .rail ? lastContinuousDelta : nil
        return value
    }

    func reset() {
        recognizer.reset(); gesture = nil; selection = .init(); hasLiveRequest = false; selectedAction = nil
        detent = 0; lastContinuousDelta = 0; completed = false; phase = nil; cancellationReason = nil
    }

    func cancel(_ reason: GestureCancellationReason) -> TrackGestureEvent? {
        guard !completed, recognizer.cancel(reason) != nil else { return nil }
        completed = true; phase = .cancelled; cancellationReason = reason
        return .cancelled(reason)
    }

    func process(_ frame: TouchFrame, candidates: [ResolvedGesture] = []) -> TrackGestureEvent? {
        guard !completed else { return nil }
        if gesture == nil, frame.hasLiveContacts, frame.fingers.count == 1 {
            let matches = candidates.filter { $0.snapshot.isEnabled && $0.snapshot.fingerCount == 1 && $0.snapshot.acceptsStart(frame.fingers[0]) }
            gesture = matches.count == 1 ? matches.first : nil
        }
        guard let gesture else { return nil }
        let event = recognizer.process(frame, binding: gesture.snapshot)
        guard let event else { return nil }
        switch event {
        case .cancelled(let reason):
            completed = true; phase = .cancelled; cancellationReason = reason
            return .cancelled(reason)
        case .tapped:
            guard let start = recognizer.start,
                  let id = gesture.snapshot.resolvedTrigger.tapAction(at: start),
                  let action = gesture.resolved.commandActions.first(where: { $0.id == id }), action.capability == .oneShot else {
                completed = true; phase = .cancelled; cancellationReason = .missingAction
                return .cancelled(.missingAction)
            }
            completed = true; phase = .committed; selectedAction = action
            return .finished(action, commitContinuous: false)
        case .ended:
            let commit: Bool
            let commitContinuous: Bool
            switch gesture.resolved.completionPolicy {
            case .commandOnRelease: commit = selectedAction != nil; commitContinuous = false
            case .retainOrRestoreValue:
                commit = abs(lastContinuousDelta) > 0.000_000_001; commitContinuous = commit
            case .stopForegroundPlayback: commit = requestedStage != nil; commitContinuous = false
            }
            completed = true; phase = commit ? .committed : .cancelled
            return .finished(selectedAction, commitContinuous: commitContinuous)
        case .moved(let major):
            switch gesture.resolved.behavior {
            case .shuttle:
                lastContinuousDelta = normalizedTravel(major, binding: gesture.snapshot)
                guard let commands = gesture.shuttleCommands else { return cancel(.missingAction) }
                let next = GestureStageLayout(binding: gesture.snapshot).selected(displacement: major, previous: slot)?.signedIndex ?? 0
                guard next != requestedStage else { return nil }
                let transition = selection.update(next)
                let crossed = hasLiveRequest ? transition?.crossed ?? 0 : 0
                hasLiveRequest = true
                return .shuttle(commands, tier: next, crossedTiers: gesture.resolved.feedback.hapticEnabled ? min(crossed, 3) : 0)
            case .commandSelection(.linearRegions):
                lastContinuousDelta = normalizedTravel(major, binding: gesture.snapshot)
                let layout = GestureStageLayout(binding: gesture.snapshot)
                let stage = layout.selected(displacement: major, previous: slot)
                let next = stage?.signedIndex ?? 0
                let transition = selection.update(next)
                let crossed = transition?.crossed ?? 0
                let changed = transition != nil
                if case .action(let id)? = stage?.content { selectedAction = gesture.resolved.commandActions.first { $0.id == id } } else { selectedAction = nil }
                guard changed else { return nil }
                return .selection(selectedAction, crossedZones: gesture.resolved.feedback.hapticEnabled ? crossed : 0)
            case .valueAdjustment:
                lastContinuousDelta = normalizedTravel(major, binding: gesture.snapshot)
                let travel = lastContinuousDelta * gesture.snapshot.fullRangeDistance / ContinuousControlTuning.standardTravel
                let next = Int(travel / 0.05), crossed = abs(next - detent); detent = next
                guard let action = gesture.resolved.valueAction else { return cancel(.missingAction) }
                return .continuous(action, normalizedDelta: lastContinuousDelta,
                                   crossedDetents: gesture.resolved.feedback.hapticEnabled ? min(crossed, 8) : 0)
            case .commandSelection:
                return cancel(.missingAction)
            }
        }
    }

    private func normalizedTravel(_ major: Double, binding: ResolvedGestureBinding) -> Double {
        // Fixed references subtract the initial contact offset as well as the dead zone.
        let start = binding.axis == .horizontal ? recognizer.start?.x : recognizer.start?.y
        let initialOffset = binding.triggerConfiguration.reference == .contact ? 0
            : abs((start ?? binding.fixedAxisOrigin) - binding.fixedAxisOrigin)
        return binding.normalizedContinuousDelta(for: major, initialOffset: initialOffset)
    }

}
