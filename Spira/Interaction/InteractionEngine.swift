import Foundation
import SpiraExtensionKit

enum InteractionKind { case dial, track }

struct InteractionCompletion {
    let kind: InteractionKind
    var profileContext: ProfileApplicationContext? = nil
    let action: SpiraAction?
    let commitContinuous: Bool
    let cancellationReason: GestureCancellationReason?
}

enum InteractionEffect {
    case inputPolicy(InteractionInputPolicy)
    case begin(InteractionKind, captureNativeWindow: Bool)
    case captureNativeWindowContext
    case show(RingSnapshot)
    case update(RingSnapshot)
    case trackPresentation(TrackInteractionPresentation)
    case shuttle(ShuttleCommands, tier: Int)
    case continuous(SpiraAction, normalizedDelta: Double, mapping: ExtensionValueMapping? = nil)
    case tick(deviceID: UInt, count: Int, kind: InteractionKind)
    case finish(InteractionCompletion)
}

/// Serial, pure coordinator for both gesture families. It owns routing, contact
/// snapshots, activation and termination; the Controller only applies effects.
final class InteractionEngine {
    enum TracePhase { case resolutionBegin, resolutionEnd, routeBegin, routeEnd, recognitionBegin, recognitionEnd }
    private let router = ContactRouter()
    // Merely watching a two-finger start does not claim native input.
    var claimsNativeInput: Bool { router.owner == .track || policy.suppress || policy.pointerFrozen }
    private let recognizer = RotationGestureRecognizer()
    private let track = TrackGestureSession()
    private let configuration: () -> GestureConfiguration
    private var contactConfiguration: GestureConfiguration?
    private var contactDial: ResolvedDial?
    private(set) var resolvedBinding: CompiledInteraction?
    private var contactProfile: ResolvedInteractionProfile?
    private var profileCaptured = false
    private(set) var contactID = UUID()
    var hasDialContact: Bool { contactDial != nil }
    var hasShuttleContact: Bool { if case .shuttle? = resolvedBinding?.behavior { return true }; return false }
    var profileContext: ProfileApplicationContext? { contactProfile?.context }
    private var ringSession: RingSession?
    private var activeKind: InteractionKind?
    private var policy = InteractionInputPolicy()
    private var lastRingUpdate = 0.0
    private var lastSelectedIndex: Int?
    private(set) var observationSnapshot = TrackpadObservationSnapshot()

    init(configuration: @escaping () -> GestureConfiguration = { .standard }) {
        self.configuration = configuration
    }

    func process(_ frame: TouchFrame, interceptionReady: Bool,
                 application: String? = nil, observe: (TracePhase) -> Void = { _ in }, profile: () -> ResolvedInteractionProfile?) -> [InteractionEffect] {
        guard router.accepts(frame) else { return [] }
        if !profileCaptured && frame.hasLiveContacts && !frame.isTimeout {
            contactID = UUID()
            observe(.resolutionBegin)
            contactProfile = profile(); profileCaptured = true
            observe(.resolutionEnd)
        }
        if let profileContext, !profileContext.matches(application) {
            return cancel(.applicationChanged, resetContact: !frame.hasLiveContacts || frame.isTimeout)
        }
        observe(.routeBegin)
        let result = router.process(frame, trackCanTransfer: track.state == .recognizing,
            gestures: { contactProfile?.gestures ?? [] })
        observe(.routeEnd)
        guard result.accepted else { return [] }
        observe(.recognitionBegin)
        defer { observe(.recognitionEnd) }

        var effects: [InteractionEffect] = []
        if result.transferredToRing, let event = track.cancel(.handoff) {
            effects += handleTrack(event, deviceID: frame.deviceID)
            track.reset()
        }
        if let starting = result.startingGesture {
            track.reset()
            resolvedBinding = starting.resolved
            if starting.resolved.requiresNativeWindowCapture {
                effects.append(.captureNativeWindowContext)
            }
            _ = track.process(frame, candidates: [starting])
        }

        if result.owner == .track {
            if !interceptionReady {
                if let event = track.cancel(.interceptionUnavailable) { effects += handleTrack(event, deviceID: frame.deviceID) }
            } else {
                if result.startingGesture == nil, let event = track.process(frame) { effects += handleTrack(event, deviceID: frame.deviceID) }
                effects += setPolicy(.init(suppress: activeKind == .track,
                                          pointerFrozen: track.candidatePointerFrozen || activeKind == .track,
                                          freezePointer: track.gesture?.snapshot.freezePointer))
            }
            observationSnapshot = track.observationSnapshot
            if frame.hasLiveContacts && track.state == .active {
                effects.append(.trackPresentation(trackPresentation()))
            }
        } else if result.owner == .ring {
            if contactDial == nil, let resolvedDial = contactProfile?.dial, frame.hasLiveContacts && frame.fingers.count == 2 {
                recognizer.reset()
                contactConfiguration = configuration(); contactDial = resolvedDial
                resolvedBinding = resolvedDial.resolved(configuration: contactConfiguration ?? .standard)
                if resolvedBinding?.isEnabled == true, resolvedBinding?.requiresNativeWindowCapture == true {
                    effects.append(.captureNativeWindowContext)
                }
                observationSnapshot = .init(); observationSnapshot.phase = .recognizing
            }
            if contactDial != nil, let resolvedBinding, resolvedBinding.isEnabled, !resolvedBinding.commandActions.isEmpty {
                if !interceptionReady && recognizer.state == .idle && frame.hasLiveContacts {
                    _ = recognizer.process(frame)
                }
                let event = interceptionReady ? recognizer.process(frame) : recognizer.cancel(.interceptionUnavailable)
                if let event { effects += handleDial(event, frame: frame) }
            }

        } else { observationSnapshot = .init() }
        observationSnapshot.hasLiveContact = frame.hasLiveContacts && !frame.isTimeout
        if !frame.hasLiveContacts || frame.isTimeout {
            // The terminal snapshot remains available to diagnostics, but no contact
            // policy or recognizer state survives a real release/timeout boundary.
            recognizer.reset(); track.reset(); contactConfiguration = nil; contactDial = nil; resolvedBinding = nil; contactProfile = nil; profileCaptured = false
        }
        return effects
    }

    func cancel(_ reason: GestureCancellationReason, resetContact: Bool = true) -> [InteractionEffect] {
        var effects: [InteractionEffect] = []
        if router.ownsTrack {
            if let event = track.cancel(reason) {
                effects += handleTrack(event, deviceID: 0)
                let liveContact = observationSnapshot.hasLiveContact
                observationSnapshot = track.observationSnapshot
                observationSnapshot.hasLiveContact = liveContact
            }
        } else if let event = recognizer.cancel(reason), contactDial != nil {
            effects += handleDial(event, frame: .init(deviceID: 0, time: 0, fingers: []))
        }
        effects += setPolicy(.init())
        if resetContact {
            observationSnapshot.hasLiveContact = false
            router.reset(); recognizer.reset(); track.reset()
            contactConfiguration = nil; contactDial = nil; resolvedBinding = nil; contactProfile = nil; profileCaptured = false
        }
        return effects
    }

    /// A delayed execution result may terminate only its original, still-held contact.
    func executionFailed(contactID: UUID) -> [InteractionEffect] {
        guard self.contactID == contactID, activeKind != nil else { return [] }
        return cancel(.executionFailed, resetContact: false)
    }

    func rejectCandidateClick() -> [InteractionEffect] {
        guard activeKind == nil else { return [] } // activated gestures own their clicks
        return cancel(.click, resetContact: false)
    }

    private func handleTrack(_ event: TrackGestureEvent, deviceID: UInt) -> [InteractionEffect] {
        switch event {
        case .selection(_, let crossed):

            var effects = begin(.track)
            if crossed > 0 { effects.append(.tick(deviceID: deviceID, count: crossed, kind: .track)) }
            return effects
        case .shuttle(let commands, let tier, let crossed):

            var effects = begin(.track)
            if crossed > 0 { effects.append(.tick(deviceID: deviceID, count: crossed, kind: .track)) }
            effects.append(.shuttle(commands, tier: tier))
            return effects
        case .continuous(let action, let delta, let crossed):

            var effects = begin(.track)
            let mapping: ExtensionValueMapping?
            mapping = resolvedBinding?.valueMapping
            if crossed > 0 { effects.append(.tick(deviceID: deviceID, count: crossed, kind: .track)) }
            effects.append(.continuous(action, normalizedDelta: delta, mapping: mapping))
            return effects
        case .finished(let action, let commit):

            return (action == nil ? [] : begin(.track)) + finish(.init(kind: .track, action: action, commitContinuous: commit, cancellationReason: nil))
        case .cancelled(let reason):


            return finish(.init(kind: .track, action: nil, commitContinuous: false, cancellationReason: reason))
        }
    }

    private func handleDial(_ event: GestureEvent, frame: TouchFrame) -> [InteractionEffect] {
        switch event {
        case .candidateReady(let ready):
            observationSnapshot.phase = ready ? .recognizing : .cancelled
            return setPolicy(.init(pointerFrozen: ready))
        case .activated(let progress):
            guard let resolvedBinding else { return [] }
            let session = RingSession(binding: resolvedBinding)
            ringSession = session
            let crossed = session.select(progress: progress)
            lastSelectedIndex = session.selectedIndex; lastRingUpdate = frame.time
            var effects = begin(.dial)
            if crossed > 0 && resolvedBinding.feedback.hapticEnabled { effects.append(.tick(deviceID: frame.deviceID, count: crossed, kind: .dial)) }
            effects.append(.show(session.snapshot))
            updateDialObservation(session)
            return effects
        case .changed(let progress):
            guard let session = ringSession else { return [] }
            let crossed = session.select(progress: progress)
            var effects: [InteractionEffect] = []
            if crossed > 0 && resolvedBinding?.feedback.hapticEnabled == true { effects.append(.tick(deviceID: frame.deviceID, count: crossed, kind: .dial)) }
            if session.selectedIndex != lastSelectedIndex || frame.time - lastRingUpdate >= 1.0 / 60 {
                lastSelectedIndex = session.selectedIndex; lastRingUpdate = frame.time
                effects.append(.update(session.snapshot))
            }
            updateDialObservation(session)
            return effects
        case .ended:
            let action = ringSession?.selectedItem?.action
            observationSnapshot.phase = action == nil ? .cancelled : .committed
            observationSnapshot.candidateActionID = action?.id
            return finish(.init(kind: .dial, action: action, commitContinuous: false, cancellationReason: nil))
        case .cancelled(let reason):
            observationSnapshot.phase = .cancelled; observationSnapshot.candidateActionID = nil
            observationSnapshot.cancellationReason = reason
            return finish(.init(kind: .dial, action: nil, commitContinuous: false, cancellationReason: reason))
        }
    }

    private func begin(_ kind: InteractionKind) -> [InteractionEffect] {
        guard activeKind == nil else { return [] }
        activeKind = kind
        let capture = resolvedBinding?.requiresNativeWindowCapture == true
        return [.begin(kind, captureNativeWindow: capture)] + setPolicy(.init(suppress: true, pointerFrozen: true,
            freezePointer: resolvedBinding?.feedback.freezePointer))
    }

    private func finish(_ completion: InteractionCompletion) -> [InteractionEffect] {
        activeKind = nil; ringSession = nil; lastSelectedIndex = nil
        // Keep the contact snapshot until full release, including partial lifts and cancellations.
        var scoped = completion; scoped.profileContext = profileContext
        return setPolicy(.init()) + [.finish(scoped)]
    }

    private func trackPresentation() -> TrackInteractionPresentation {
        let state = track.observationSnapshot
        let binding = track.gesture!.snapshot
        let origin = binding.resolvedTrigger.origin(contact: state.start)
        let originCoordinate = binding.axis == .horizontal ? origin.x : origin.y
        let currentCoordinate = state.current.map { binding.axis == .horizontal ? $0.x : $0.y } ?? originCoordinate
        let actionID = binding.triggerConfiguration.activation == .tap
            ? state.start.flatMap { binding.resolvedTrigger.tapAction(at: $0) } : state.candidateActionID
        let previewActionID: String?
        if case .continuous(let control) = binding.interaction.operation { previewActionID = control.actionID }
        else { previewActionID = nil }
        let stages: [TrackStagePresentation] = binding.usesStageLayout ? GestureStageLayout(binding: binding).stages.map { stage in
            let actionID = stage.actionID
            return TrackStagePresentation(id: stage.signedIndex,
                position: originCoordinate + (stage.signedIndex < 0 ? -1 : 1) * (stage.near + stage.far) / 2,
                action: track.gesture?.action(actionID))
        } : []
        return .init(axis: binding.axis, region: binding.startRegion,
            action: track.gesture?.action(actionID ?? previewActionID),
            position: binding.usesStageLayout ? currentCoordinate : TrackFeedbackMotion.continuousPosition(normalizedDelta: state.continuousProgress ?? 0),
            selectedStage: state.signedStage, stages: stages,
            neutralPosition: binding.usesStageLayout ? originCoordinate : 0.5,
            isTap: binding.triggerConfiguration.activation == .tap, requestedStage: track.requestedStage)
    }

    private func setPolicy(_ value: InteractionInputPolicy) -> [InteractionEffect] {
        let value = (value.suppress || value.pointerFrozen) ? value : InteractionInputPolicy()
        guard value != policy else { return [] }
        policy = value
        return [.inputPolicy(value)]
    }
    private func updateDialObservation(_ session: RingSession) {
        observationSnapshot.phase = .active; observationSnapshot.dialPhase = session.dialPhase
        observationSnapshot.candidateActionID = session.selectedItem?.action.id
    }
}
