import AppKit
import SpiraExtensionKit

/// Owns input callbacks and applies recognizer effects to platform services and UI.
/// Recognition runs on interactionQueue; UI and window effects run on the main queue.
final class InteractionController {
    private let interactionQueue = DispatchQueue(label: "tw.com.prizm.spira.interaction", qos: .userInteractive)
    private let interactionUpdates = InteractionUpdateCoalescer(interval: 1.0 / 60.0)
    private let touchObservation = TrackpadTouchObservation(gestureConfiguration: { GesturePreferences.current() })
    private let engine = InteractionEngine(configuration: { GesturePreferences.current() })
    private let haptics = HapticPulseScheduler()
    private let hapticHardware = HapticHardwareAdapter()
    private let executionPermit = InteractionExecutionPermit()
    private let shuttleFocusPermit = InteractionExecutionPermit()
    private var actionFocusTicket: UInt64?
    private var readinessGate = InteractionReadinessGate()
    private var dragRelease = ThreeFingerDragRelease()
    private let dragReleasePermit = InteractionExecutionPermit()
    @MainActor private var ringController: CommandRingController?
    @MainActor private var ring: CommandRingController {
        if let ringController { return ringController }
        let controller = CommandRingController()
        ringController = controller
        return controller
    }
    private var gestureFeedback: GestureFeedbackController?
    private var actionContext: ActionContext?
    private var actionFailureFeedback: ActionFeedbackController?
    private let scalarWorker = ContinuousActionWorker(label: "tw.com.prizm.spira.scalar")
    @MainActor private var feedbackGeneration: UInt64 = 0
    @MainActor private var contactFeedbackGeneration: UInt64 = 0
    // interactionQueue owns admission and terminal submission; the worker owns device I/O.
    private var continuousDriver: ContinuousActionDriver?
    @MainActor private var shuttleSession: ShuttleActionSession?
    @MainActor private var activeContactID: UUID?
    @MainActor private var retiredContactID: UUID?
    @MainActor private var shuttleFailure: (contactID: UUID, generation: UInt64, focusTicket: UInt64?, failure: ShuttleActionSession.Failure)?
    private var configurationObservations: [NSObjectProtocol] = []
    private var contactHasTouches = false
    private var dialContactTicket: ScrollSuppressor.RotationTicket?
    private var foregroundObservation: NSObjectProtocol?
    private var pointerAnchor: CGPoint?

    func touchTransport() -> TrackpadObservationTransport {
        TrackpadObservationTransport(available: TrackpadManager.shared.isAvailable, stop: { [weak self] id in
            self?.interactionQueue.async { [weak self] in self?.touchObservation.stop(id) }
        }, update: { [weak self] id, configuration in
            self?.interactionQueue.async { [weak self] in self?.touchObservation.update(id, configuration: configuration) }
        }, observe: { [weak self] configuration, sink in
            guard let self else { return nil }
            let id = UUID()
            self.interactionQueue.async { [weak self] in
                self?.touchObservation.start(id, configuration: configuration, sink: sink)
            }
            return id
        })
    }

    func start() {
        guard !RuntimeEnvironment.isPreviewHost else { return }
        refreshInputPreferences()
        refreshRotationConfiguration()
        if configurationObservations.isEmpty {
            configurationObservations = [
                NotificationCenter.default.addObserver(forName: ConfigurationStore.inputWillChange, object: nil, queue: nil) { [weak self] notification in
                    guard notification.object as? ConfigurationStore === ConfigurationStore.shared else { return }
                    InputLiveComposition.scrollSuppressor.publishRotationEligibility(.init())
                    self?.cancelDial()
                },
                NotificationCenter.default.addObserver(forName: ConfigurationStore.inputDidChange, object: nil, queue: nil) { [weak self] notification in
                    guard notification.object as? ConfigurationStore === ConfigurationStore.shared else { return }
                    self?.refreshRotationConfiguration()
                }
            ]
        }
        InputLiveComposition.scrollSuppressor.onRotationInterruption = { [weak self] in self?.cancelDial() }
        shuttleFocusPermit.setEnabled(true)
        if foregroundObservation == nil {
            foregroundObservation = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                // Invalidate queued writes immediately, including a fast switch away and back.
                InputLiveComposition.scrollSuppressor.invalidateRotation(focusChanged: true)
                self.shuttleFocusPermit.setEnabled(false)
                self.shuttleFocusPermit.setEnabled(true)
                MainActor.assumeIsolated {
                    self.feedbackGeneration &+= 1
                    self.actionFailureFeedback?.hide()
                }
                // End the contact even if the user returns before another touch frame arrives.
                self.interactionQueue.async { [weak self] in
                    guard let self, (self.engine.hasShuttleContact || self.engine.hasDialContact) else { return }
                    self.apply(self.engine.cancel(.applicationChanged, resetContact: false))
                }
            }
        }
        TrackpadManager.shared.onFrame = { [weak self] frame in
            TriggerLatency.shared.mark(frame.trace, .interactionQueued)
            self?.interactionQueue.async { [weak self] in self?.handle(frame) }
        }
        TrackpadManager.shared.onSessionWillChange = { [weak self] in self?.invalidateInputSession() }
        TrackpadManager.shared.onSessionChanged = { [weak self] in self?.resetInputSession() }
        TrackpadManager.shared.start()
        InputLiveComposition.scrollSuppressor.onMouseDown = { [weak self] in
            self?.interactionQueue.async { [weak self] in self?.rejectCandidateClick() }
        }
        InputLiveComposition.scrollSuppressor.start()
    }

    private func refreshRotationConfiguration() {
        let snapshot = try? ConfigurationStore.shared.read()
        let eligibility = snapshot.flatMap { $0.loadError == nil ? ConfigurationResolver.nativeRotationEligibility($0.configuration) : nil } ?? .init()
        InputLiveComposition.scrollSuppressor.publishRotationEligibility(eligibility)
    }
    private func cancelDial() {
        interactionQueue.async { [weak self] in
            guard let self, self.engine.hasDialContact else { return }
            self.apply(self.engine.cancel(.interceptionUnavailable, resetContact: false))
        }
    }

    func refreshInputPreferences() {
        let enabled = PreferenceStore().bool(.threeFingerDragRelease) && !DebugMode.isEnabled
        let changed = (dragReleasePermit.capture() != nil) != enabled
        dragReleasePermit.setEnabled(enabled)
        if changed { interactionQueue.async { [weak self] in self?.dragRelease.setEnabled(false) } }
    }

    func setActionsEnabled(_ enabled: Bool) {
        InputLiveComposition.scrollSuppressor.setRotationEnabled(enabled)
        executionPermit.setEnabled(enabled)
        interactionQueue.async { [weak self] in
            guard let self, self.readinessGate.setEnabled(enabled) else { return }
            if !enabled { self.dragRelease.setEnabled(false); self.cancelInteraction(.executionDisabled) }
        }
    }
    /// Stop admission immediately, before the platform drains old callbacks.
    func invalidateInputSession() { InputLiveComposition.scrollSuppressor.setRotationEnabled(false); InputLiveComposition.scrollSuppressor.invalidateRotation(focusChanged: true); executionPermit.setEnabled(false); haptics.reset() }
    func resetInputSession() {
        haptics.reset()
        executionPermit.setEnabled(false)
        interactionQueue.async { [weak self] in
            guard let self else { return }
            self.readinessGate.reset(); self.dragRelease.reset(); self.touchObservation.resetInputSession(); self.cancelInteraction(.inputSessionReset)
        }
    }
    private func cancelInteraction(_ reason: GestureCancellationReason) {
        haptics.reset()
        apply(engine.cancel(reason)); pointerAnchor = nil
    }
    func stop() {
        configurationObservations.forEach(NotificationCenter.default.removeObserver)
        configurationObservations.removeAll()
        InputLiveComposition.scrollSuppressor.onRotationInterruption = nil
        if let foregroundObservation { NSWorkspace.shared.notificationCenter.removeObserver(foregroundObservation) }
        foregroundObservation = nil
        executionPermit.setEnabled(false)
        dragReleasePermit.setEnabled(false)
        interactionQueue.async { [weak self] in self?.dragRelease.reset(); self?.touchObservation.stopAll(); self?.readinessGate.reset(); self?.cancelInteraction(.shutdown) }
        InputLiveComposition.scrollSuppressor.stop()
        TrackpadManager.shared.stop()
        TrackpadManager.shared.onFrame = nil
        InputLiveComposition.scrollSuppressor.onMouseDown = nil
        haptics.reset()
    }

    private func handle(_ frame: TouchFrame) {
        TriggerLatency.shared.mark(frame.trace, .interactionStarted)
        touchObservation.process(frame)
        if frame.hasLiveContacts && !contactHasTouches {
            contactHasTouches = true
            dialContactTicket = InputLiveComposition.scrollSuppressor.captureRotationTicket()
        }
        defer {
            if !frame.hasLiveContacts || frame.isTimeout { contactHasTouches = false; dialContactTicket = nil }
        }
        let rotationAllowed = InputLiveComposition.scrollSuppressor.isRotationTicketValid(dialContactTicket)
        if engine.hasDialContact && !rotationAllowed { apply(engine.cancel(.interceptionUnavailable, resetContact: false)) }
        TriggerLatency.shared.mark(frame.trace, .observationDone)
        guard readinessGate.process(frame), executionPermit.capture() != nil else {
            TriggerLatency.shared.mark(frame.trace, .suppressed, outcome: "inputGate")
            dragRelease.setEnabled(false)
            _ = dragRelease.process(frame, claimedBySpira: true)
            return
        }
        if frame.fingers.count == 2 {
            if pointerAnchor == nil { pointerAnchor = NSEvent.mouseLocation }
        } else {
            pointerAnchor = nil
        }
        let ready = InputLiveComposition.scrollSuppressor.isRunning
        let application = FrontmostApplication.bundleIdentifier
        let wasOwned = engine.claimsNativeInput
        TriggerLatency.shared.mark(frame.trace, .engineBegin)
        let effects = engine.process(frame, interceptionReady: ready, application: application,
            observe: { TriggerLatency.shared.engine(frame.trace, $0) }, profile: {
                guard let profile = ConfigurationStore.shared.snapshot().resolvedProfile(for: application) else { return nil }
                var dial = profile.dial
                dial.isEnabled = dial.isEnabled && rotationAllowed
                return .init(context: profile.context, gestures: profile.gestures, dial: dial)
            })
        TriggerLatency.shared.mark(frame.trace, .engineEnd, contact: engine.contactID)
        apply(effects, trace: frame.trace)
        let ticket = executionPermit.capture(), preferenceTicket = dragReleasePermit.capture()
        dragRelease.setEnabled(ready && ticket != nil && preferenceTicket != nil)
        if dragRelease.process(frame, claimedBySpira: wasOwned || engine.claimsNativeInput), ready {
            InputLiveComposition.scrollSuppressor.releaseNativeDragIfUnclaimed(valid: {
                self.executionPermit.isValid(ticket) && self.dragReleasePermit.isValid(preferenceTicket)
            })
        }
    }

    private func rejectCandidateClick() { apply(engine.rejectCandidateClick()) }

    private func endFailedContact(_ contactID: UUID) {
        interactionQueue.async { [weak self] in
            guard let self else { return }
            self.apply(self.engine.executionFailed(contactID: contactID))
        }
    }

    private func apply(_ effects: [InteractionEffect], trace: InputTrace? = nil) {
        let profileContext = effects.compactMap { effect -> ProfileApplicationContext? in
            if case .finish(let completion) = effect { return completion.profileContext }; return nil
        }.last ?? engine.profileContext
        let contactID = engine.contactID
        for effect in effects {
            let focusTicket = actionFocusTicket
            switch effect {
            case .inputPolicy(let policy):
                InputLiveComposition.scrollSuppressor.setPolicy(policy)
            case .begin(let kind, let captureNativeWindow):
                TriggerLatency.shared.mark(trace, .ready, contact: contactID, route: kind == .dial ? "dial" : "edge")
                actionFocusTicket = shuttleFocusPermit.capture()
                haptics.reset()
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.feedbackGeneration &+= 1
                    self.contactFeedbackGeneration = self.feedbackGeneration
                    self.activeContactID = contactID
                }
                if !captureNativeWindow || actionContext == nil {
                    TriggerLatency.shared.mark(trace, .contextBegin)
                    actionContext = executionPermit.capture() == nil ? nil : ActionLiveComposition.captureContext(captureNativeWindow: captureNativeWindow)
                    TriggerLatency.shared.mark(trace, .contextEnd)
                }
            case .captureNativeWindowContext:
                TriggerLatency.shared.mark(trace, .contextBegin)
                actionContext = executionPermit.capture() == nil ? nil : ActionLiveComposition.captureContext(captureNativeWindow: true)
                TriggerLatency.shared.mark(trace, .contextEnd)
            case .trackPresentation(let track):
                let ticket = executionPermit.capture(), capture = actionContext?.windowCapture as? NativeWindowCapture
                TriggerLatency.shared.mark(trace, .presentationQueued)
                interactionUpdates.submit { [weak self] in
                    guard let self, self.retiredContactID != contactID,
                          self.executionPermit.isValid(ticket), profileContext?.matches(FrontmostApplication.bundleIdentifier) == true else { return }
                    if self.gestureFeedback == nil { self.gestureFeedback = GestureFeedbackController() }
                    TriggerLatency.shared.mark(trace, .presentationApplied)
                    self.gestureFeedback?.update(track, capture: capture, valid: { [weak self] in
                        self?.executionPermit.isValid(ticket) == true && self?.shuttleFocusPermit.isValid(focusTicket) == true && profileContext?.matches(FrontmostApplication.bundleIdentifier) == true
                    })
                    self.actionFailureFeedback?.hide()
                }
            case .tick(let deviceID, let count, let kind):
                guard let ticket = executionPermit.capture() else { continue }
                let deviceSession = TrackpadManager.shared.runtimeSnapshot.readiness.session
                let hardwareID = TrackpadManager.shared.hardwareID(for: deviceID)
                haptics.submit(count: count, rail: kind == .track, valid: { [weak self] in
                    self?.executionPermit.isValid(ticket) == true
                        && profileContext?.matches(FrontmostApplication.bundleIdentifier) == true
                        && TrackpadManager.shared.runtimeSnapshot.readiness.session == deviceSession
                        && TrackpadManager.shared.isDeviceConnected(deviceID)
                        && TrackpadManager.shared.hardwareID(for: deviceID) == hardwareID
                }, pulse: { [hapticHardware] in hapticHardware.pulse(hardwareID: hardwareID) },
                   fallback: { HapticHardwareAdapter.systemPulse() })
            case .show(let snapshot), .update(let snapshot):
                let rotationTicket = dialContactTicket
                guard let ticket = executionPermit.capture() else { continue }
                let presentation = makePresentation(snapshot)
                let pointer = pointerAnchor ?? NSEvent.mouseLocation
                let showing: Bool
                if case .show = effect { showing = true } else { showing = false }
                TriggerLatency.shared.mark(trace, .presentationQueued)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.executionPermit.isValid(ticket), profileContext?.matches(FrontmostApplication.bundleIdentifier) == true else { return }
                    TriggerLatency.shared.mark(trace, .presentationApplied)
                    guard InputLiveComposition.scrollSuppressor.isRotationTicketValid(rotationTicket) else { return }
                    if showing { self.gestureFeedback?.hide(); self.ring.show(presentation, pointer: pointer) }
                    else { self.ring.update(presentation) }
                }
            case .shuttle(let commands, let tier):
                let ticket = executionPermit.capture(), context = actionContext, focusTicket = actionFocusTicket
                // Tier changes are sparse. Preserve neutral/terminal ordering instead of coalescing them.
                DispatchQueue.main.async { [weak self] in
                    guard let self, let context, self.activeContactID == contactID, self.retiredContactID != contactID,
                          self.executionPermit.isValid(ticket), self.shuttleFocusPermit.isValid(focusTicket),
                          profileContext?.matches(FrontmostApplication.bundleIdentifier) == true else { return }
                    self.applyShuttleUpdate(commands, tier: tier, context: context, ticket: ticket, focusTicket: focusTicket, contactID: contactID)
                }
            case .continuous(let action, let delta, let mapping):
                let ticket = executionPermit.capture()
                guard executionPermit.isValid(ticket), profileContext?.matches(FrontmostApplication.bundleIdentifier) == true else { continue }
                applyScalarUpdate(action, context: actionContext, valueMapping: mapping, valid: { [weak self] in
                    self?.executionPermit.isValid(ticket) == true && self?.shuttleFocusPermit.isValid(focusTicket) == true && profileContext?.matches(FrontmostApplication.bundleIdentifier) == true
                }, delta: delta, contactID: contactID, trace: trace)
            case .finish(let completion):
                haptics.reset()
                let ticket = executionPermit.capture(), context = actionContext, rotationTicket = dialContactTicket
                TriggerLatency.shared.mark(trace, .decision, contact: contactID, route: completion.kind == .dial ? "dial" : "edge",
                    outcome: completion.cancellationReason != nil ? "cancelled" : completion.action != nil ? "action" : "noAction")
                actionContext = nil
                _ = interactionUpdates.takePending()
                TriggerLatency.shared.mark(trace, .mainQueued)
                DispatchQueue.main.async { [weak self] in
                    TriggerLatency.shared.mark(trace, .mainStarted)
                    self?.complete(completion, context: context, ticket: ticket, focusTicket: focusTicket, contactID: contactID, trace: trace, rotationTicket: rotationTicket)
                }
                // Queue UI retirement before the worker can queue its terminal receipt, but
                // never wait for the main queue to commit or cancel device changes.
                let commit = completion.commitContinuous && completion.cancellationReason == nil
                    && executionPermit.isValid(ticket)
                    && shuttleFocusPermit.isValid(focusTicket)
                    && completion.profileContext?.matches(FrontmostApplication.bundleIdentifier) == true
                    && ActionLiveComposition.policy == .run
                continuousDriver?.finish(commit: commit)
                continuousDriver = nil
            }
        }
    }

    @MainActor private func applyShuttleUpdate(_ commands: ShuttleCommands, tier: Int,
                                              context: ActionContext, ticket: UInt64?, focusTicket: UInt64?, contactID: UUID) {
        let requiredForeground = GestureBehaviorContract(route: .shuttleControl).requiredForegroundBundleIdentifier
        guard ActionLiveComposition.policy == .run,
              context.frontmostBundleIdentifier == requiredForeground,
              FrontmostApplication.bundleIdentifier == requiredForeground else { return }
        if shuttleSession == nil {
            let generation = feedbackGeneration
            let foreground = {
                context.frontmostBundleIdentifier == requiredForeground
                    && FrontmostApplication.bundleIdentifier == requiredForeground
                    && context.frontmostPID != nil && NSWorkspace.shared.frontmostApplication?.processIdentifier == context.frontmostPID
            }
            let allowed = { (action: SpiraAction) in
                foreground() && ExecutionPolicy.allowsScope(action.scope, capturedBundle: context.frontmostBundleIdentifier,
                    capturedPID: context.frontmostPID, foregroundBundle: FrontmostApplication.bundleIdentifier,
                    foregroundPID: NSWorkspace.shared.frontmostApplication?.processIdentifier)
            }
            shuttleSession = ShuttleActionSession(now: { ProcessInfo.processInfo.systemUptime }, schedule: { delay, callback in
                let work = DispatchWorkItem(block: callback)
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
                return { work.cancel() }
            }, valid: { [weak self] in
                self?.executionPermit.isValid(ticket) == true && self?.shuttleFocusPermit.isValid(focusTicket) == true && ActionLiveComposition.policy == .run && foreground()
            }, canStop: { [weak self] in self?.shuttleFocusPermit.isValid(focusTicket) == true && ActionLiveComposition.policy == .run && foreground() }, send: { command in
                let action = commands.action(for: command)
                guard allowed(action), case .keyboardShortcut(let shortcut) = action.configuration else { return .suppressed }
                return KeyboardShortcutExecutor.request(shortcut, targetPID: context.frontmostPID)
            }, failed: { [weak self] failure in
                guard let self, self.activeContactID == contactID, self.feedbackGeneration == generation else { return }
                self.retiredContactID = contactID
                self.shuttleFailure = (contactID, generation, focusTicket, failure)
                self.haptics.reset()
                if failure.phase == .command {
                    self.endFailedContact(contactID)
                }
            })
        }
        shuttleSession?.submit(tier)
    }

    private func applyScalarUpdate(_ action: SpiraAction, context: ActionContext?, valueMapping: ExtensionValueMapping? = nil,
                                   valid: @escaping () -> Bool, delta: Double, contactID: UUID, trace: InputTrace? = nil) {
        dispatchPrecondition(condition: .onQueue(interactionQueue))
        if continuousDriver == nil {
            let permitted = {
                valid() && ActionLiveComposition.policy == .run
                    && action.scope.allows(foreground: FrontmostApplication.bundleIdentifier)
                    && action.scope.allows(foreground: context?.frontmostBundleIdentifier)
                    && (action.scope == .universal || (context?.frontmostPID != nil
                        && context?.frontmostPID == NSWorkspace.shared.frontmostApplication?.processIdentifier))
            }
            continuousDriver = ContinuousActionDriver(worker: scalarWorker, minimumInterval: action.type == .volume ? 1.0 / 30.0 : 1.0 / 60.0, start: {
                ActionLiveComposition.executor.beginContinuous(action, context: context, valueMapping: valueMapping, valid: permitted)
            }, valid: permitted, feedback: { [weak self] feedback in
                guard let self, self.activeContactID == contactID, self.retiredContactID != contactID, permitted() else { return }
                let detail: String
                switch feedback {
                case .failed(.suppressed): return
                case .failed(let failure): detail = String(localized: self.startFailureDetail(failure, action: action))
                case .value(let value, let target):
                    let percentage = value.formatted(.percent.precision(.fractionLength(0)).locale(LocalizationContext.locale))
                    if case .display(let builtIn)? = target {
                        let label = String(localized: builtIn ? L10n.System.brightnessBuiltInDisplay : L10n.System.brightnessExternalDisplay)
                        detail = label + " · " + percentage
                    } else { detail = percentage }
                }
                if self.gestureFeedback == nil { self.gestureFeedback = GestureFeedbackController() }
                self.gestureFeedback?.setDetail(detail)
            }, completion: { [weak self] result in
                guard let self else { return }
                self.receiveContinuousCompletion(result, action: action, contactID: contactID)
            })
        }
        TriggerLatency.shared.mark(trace, .decision, contact: contactID, route: action.type.rawValue, outcome: "continuous")
        continuousDriver?.submit(delta, trace: trace)
    }

    private func startFailureDetail(_ failure: ActionExecutor.ContinuousStartFailure, action: SpiraAction) -> LocalizedStringResource {
        switch failure {
        case .suppressed: return L10n.System.scalarControlUnavailable
        case .actionDisabled: return L10n.System.actionDisabled
        case .localSetupRequired: return L10n.System.localSetupRequired
        case .control(let reason): return controlFailureDetail(reason, action: action)
        }
    }

    @MainActor private func receiveContinuousCompletion(_ result: ContinuousActionDriver.Completion,
                                                        action: SpiraAction, contactID: UUID) {
        let detail: LocalizedStringResource?
        switch result {
        case .committed: detail = nil
        case .cancelled(let rollback):
            switch rollback {
            case .failed: detail = L10n.System.scalarRestoreFailed
            case .restored: detail = nil
            case .unchanged: detail = nil
            case .skipped: detail = nil
            }
        case .failed(let failure, let rollback):
            if case .failed? = rollback { detail = L10n.System.scalarRestoreFailed }
            else if failure == .suppressed { detail = nil }
            else { detail = startFailureDetail(failure, action: action) }
        }

        if let detail, activeContactID == nil, retiredContactID == contactID,
           contactFeedbackGeneration == feedbackGeneration {
            showActionFailure(.action(action), detail: String(localized: detail), generation: feedbackGeneration)
        }
    }

    @MainActor private func showActionFailure(_ subject: ActionFeedbackSubject, detail: String, generation: UInt64) {
        guard generation == feedbackGeneration, gestureFeedback?.isShowing != true,
              ringController?.isShowing != true else { return }
        if actionFailureFeedback == nil { actionFailureFeedback = ActionFeedbackController() }
        actionFailureFeedback?.show(subject, detail: detail)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard self?.feedbackGeneration == generation else { return }
            self?.actionFailureFeedback?.hide()
        }
    }

    private func controlFailureDetail(_ reason: ContinuousActionSession.Failure, action: SpiraAction) -> LocalizedStringResource {
        switch reason {
        case .ownershipLost: return L10n.System.scalarControlChanged
        case .readUnavailable: return action.type == .brightness ? L10n.System.brightnessReadUnavailable : L10n.System.scalarReadUnavailable
        case .writeFailed: return action.type == .brightness ? L10n.System.brightnessWriteFailed : L10n.System.scalarControlFailed
        case .invalidInput: return L10n.System.scalarControlFailed
        case .controlUnsupported: return action.type == .brightness ? L10n.System.brightnessUnsupported : L10n.System.scalarControlUnavailable
        case .unsupportedAction: return L10n.System.scalarControlUnavailable
        case .targetUnavailable: return action.type == .brightness ? L10n.System.brightnessUnavailable : L10n.System.scalarControlUnavailable
        }
    }

    @MainActor private func complete(_ completion: InteractionCompletion, context: ActionContext?, ticket: UInt64?, focusTicket: UInt64?, contactID: UUID, trace: InputTrace? = nil, rotationTicket: ScrollSuppressor.RotationTicket? = nil) {
        guard activeContactID == nil || activeContactID == contactID else { return }
        shuttleSession?.finish(stop: completion.cancellationReason != .applicationChanged); shuttleSession = nil
        activeContactID = nil
        retiredContactID = contactID
        actionFailureFeedback?.hide(); gestureFeedback?.hide()
        if let pending = shuttleFailure, pending.contactID == contactID {
            shuttleFailure = nil
            // Hide gesture UI first; terminal-stop failure must survive normal completion cleanup.
            if executionPermit.isValid(ticket), shuttleFocusPermit.isValid(pending.focusTicket), context?.frontmostPID == NSWorkspace.shared.frontmostApplication?.processIdentifier,
               pending.failure.result.receipt.status != .suppressed, ActionLiveComposition.policy == .run {
                var detail: [String] = []
                if pending.failure.phase == .command { detail.append(String(localized: L10n.System.shuttleCommandFailed)) }
                if let error = pending.failure.result.errorMessage { detail.append(error) }
                if pending.failure.stopUnconfirmed { detail.append(String(localized: L10n.System.shuttleStopUnconfirmed)) }
                showActionFailure(.operation(title: L10n.Settings.shuttleOperation, icon: .systemSymbol("backward.end.fill")),
                    detail: detail.joined(separator: "\n"), generation: pending.generation)
            }
        }
        let generation = feedbackGeneration
        var context = context
        context?.latency = trace
        let execute = { [weak self] in
            guard let self, let action = completion.action, let context,
                  completion.cancellationReason == nil, self.executionPermit.isValid(ticket), self.shuttleFocusPermit.isValid(focusTicket),
                  completion.kind != .dial || InputLiveComposition.scrollSuppressor.isRotationTicketValid(rotationTicket),
                  completion.profileContext?.matches(context.frontmostBundleIdentifier) == true,
                  completion.profileContext?.matches(FrontmostApplication.bundleIdentifier) == true else { TriggerLatency.shared.mark(trace, completion.cancellationReason != nil ? .cancelled : completion.action == nil ? .noAction : .suppressed); return }
            ActionLiveComposition.executor.execute(action, context: context, valid: { [weak self] in
                (completion.kind != .dial || InputLiveComposition.scrollSuppressor.isRotationTicketValid(rotationTicket)) && self?.executionPermit.isValid(ticket) == true && self?.shuttleFocusPermit.isValid(focusTicket) == true && completion.profileContext?.matches(FrontmostApplication.bundleIdentifier) == true
            }) { [weak self] result in
                guard let self else { return }
                if let error = result.errorMessage {
                    self.showActionFailure(.action(action), detail: error, generation: generation)
                }
            }
        }
        InteractionCompletionDelivery.finish(dismiss: {
            if completion.kind == .dial {
                TriggerLatency.shared.mark(trace, .dismissBegin)
                ring.hide { TriggerLatency.shared.mark(trace, .dismissEnd) }
            }
        }, execute: execute)
    }

    private func makePresentation(_ snapshot: RingSnapshot) -> RingPresentation {
        RingPresentation(snapshot: snapshot, debugMode: DebugMode.isEnabled)
    }

}
