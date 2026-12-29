import Foundation

/// Constructs its own serial queue: arbitrary or concurrent schedulers cannot be injected.
final class ContinuousActionWorker {
    private let queue: DispatchQueue
    init(label: String) { queue = DispatchQueue(label: label, qos: .userInteractive) }
    func enqueue(after delay: TimeInterval = 0, _ operation: @escaping () -> Void) {
        if delay > 0 { queue.asyncAfter(deadline: .now() + delay, execute: operation) }
        else { queue.async(execute: operation) }
    }
    func assertCurrent() { dispatchPrecondition(condition: .onQueue(queue)) }
}

/// The lock owns the mailbox/lifecycle; the shared serial worker owns all session state.
final class ContinuousActionDriver {
    enum Feedback { case value(Float, target: ContinuousActionSession.ValueProvider.TargetDescription?), failed(ActionExecutor.ContinuousStartFailure) }
    enum Completion {
        case committed(Float)
        case cancelled(ContinuousActionSession.CancellationResult)
        case failed(ActionExecutor.ContinuousStartFailure, rollback: ContinuousActionSession.CancellationResult?)
    }
    private enum Phase { case active, finishing(commit: Bool), finished }
    private let lock = NSLock()
    private var phase = Phase.active
    private var pending: Double?
    private var pendingTrace: InputTrace?
    private var latestTrace: InputTrace?
    private var latest: Double?
    private var scheduled = false
    private var pendingFeedback: Feedback?
    private var feedbackScheduled = false
    private let minimumInterval: TimeInterval
    private let worker: ContinuousActionWorker
    private let start: () -> Result<ContinuousActionSession, ActionExecutor.ContinuousStartFailure>
    private let valid: () -> Bool
    private let feedback: @MainActor (Feedback) -> Void
    private let completion: @MainActor (Completion) -> Void
    // Worker-only state.
    private var session: ContinuousActionSession?
    private var attempted = false
    private var startFailure: ActionExecutor.ContinuousStartFailure?
    private var nextUpdateAt: TimeInterval = 0

    init(worker: ContinuousActionWorker, minimumInterval: TimeInterval = 1.0 / 30.0,
         start: @escaping () -> Result<ContinuousActionSession, ActionExecutor.ContinuousStartFailure>,
         valid: @escaping () -> Bool, feedback: @escaping @MainActor (Feedback) -> Void,
         completion: @escaping @MainActor (Completion) -> Void) {
        precondition(minimumInterval.isFinite && minimumInterval >= 0)
        self.minimumInterval = minimumInterval
        self.worker = worker; self.start = start; self.valid = valid
        self.feedback = feedback; self.completion = completion
    }

    func submit(_ delta: Double, trace: InputTrace? = nil) {
        lock.lock()
        guard case .active = phase else { lock.unlock(); return }
        TriggerLatency.shared.mark(pendingTrace, .scalarReplaced)
        TriggerLatency.shared.mark(trace, .scalarQueued)
        pendingTrace = trace; latestTrace = trace
        pending = delta; latest = delta
        let shouldSchedule = !scheduled
        scheduled = true
        lock.unlock()
        if shouldSchedule { worker.enqueue { [weak self] in self?.drain() } }
    }

    func finish(commit: Bool) {
        lock.lock()
        guard case .active = phase else { lock.unlock(); return }
        phase = .finishing(commit: commit)
        let final = latest, trace = latestTrace
        pendingTrace = nil; latestTrace = nil
        pending = nil; latest = nil
        lock.unlock()
        worker.enqueue { [self] in
            worker.assertCurrent()
            if commit, valid(), let final { apply(final, trace: trace) }
            let result: Completion
            if !commit || !valid() {
                TriggerLatency.shared.mark(trace, .rollback)
                result = .cancelled(session?.cancel(observe: { TriggerLatency.shared.device(trace, $0) }) ?? .unchanged)
            } else if let startFailure {
                result = .failed(startFailure, rollback: nil)
            } else if let session, session.isActive {
                TriggerLatency.shared.mark(trace, .commit)
                result = .committed(session.currentValue)
            } else if let session {
                result = .failed(session.failure.map { .control($0) } ?? .suppressed, rollback: session.cancel(observe: { TriggerLatency.shared.device(trace, $0) }))
            } else {
                result = .cancelled(.unchanged)
            }
            TriggerLatency.shared.mark(trace, .finished)
            session = nil
            lock.lock(); phase = .finished; scheduled = false; pendingFeedback = nil; lock.unlock()
            DispatchQueue.main.async { [completion] in completion(result) }
        }
    }

    private func canWrite() -> Bool {
        lock.lock()
        let allowed: Bool
        switch phase {
        case .active, .finishing(commit: true): allowed = true
        case .finishing(commit: false), .finished: allowed = false
        }
        lock.unlock()
        return allowed && valid()
    }

    private func drain() {
        worker.assertCurrent()
        lock.lock()
        guard case .active = phase else { lock.unlock(); return }
        let delay = nextUpdateAt - ProcessInfo.processInfo.systemUptime
        if delay > 0 {
            lock.unlock()
            worker.enqueue(after: delay) { [weak self] in self?.drain() }
            return
        }
        let delta = pending, trace = pendingTrace
        pending = nil; pendingTrace = nil
        lock.unlock()
        if let delta { apply(delta, trace: trace) }
        // Space device operations from completion, so a slow provider cannot create a backlog.
        nextUpdateAt = ProcessInfo.processInfo.systemUptime + minimumInterval
        lock.lock()
        let again: Bool
        if case .active = phase { again = pending != nil } else { again = false }
        scheduled = again
        lock.unlock()
        if again { worker.enqueue(after: minimumInterval) { [weak self] in self?.drain() } }
    }

    private func apply(_ delta: Double, trace: InputTrace? = nil) {
        TriggerLatency.shared.mark(trace, .scalarStarted)
        worker.assertCurrent()
        guard canWrite() else { return }
        if !attempted {
            attempted = true
            TriggerLatency.shared.mark(trace, .captureBegin)
            defer { TriggerLatency.shared.mark(trace, .captureEnd) }
            switch start() {
            case .success(let value): session = value
            case .failure(let reason): startFailure = reason
            }
        }
        let result: Feedback
        if let session {
            TriggerLatency.shared.mark(trace, .updateBegin)
            let accepted = session.update(normalizedDelta: delta, valid: canWrite, observe: { TriggerLatency.shared.device(trace, $0) })
            TriggerLatency.shared.mark(trace, .updateEnd, outcome: accepted ? "accepted" : "failed")
            result = accepted ? .value(session.currentValue, target: session.targetDescription) : .failed(session.failure.map { .control($0) } ?? .suppressed)
        } else { result = .failed(startFailure ?? .suppressed) }
        guard canWrite() else { return }
        lock.lock()
        pendingFeedback = result
        let shouldSchedule = !feedbackScheduled
        feedbackScheduled = true
        lock.unlock()
        if shouldSchedule {
            DispatchQueue.main.async { [weak self] in self?.deliverFeedback() }
        }
    }

    @MainActor private func deliverFeedback() {
        lock.lock()
        let result = pendingFeedback
        pendingFeedback = nil; feedbackScheduled = false
        lock.unlock()
        if let result { feedback(result) }
    }
}
