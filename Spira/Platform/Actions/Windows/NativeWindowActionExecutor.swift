import AppKit
import SpiraExtensionKit

/// A gesture's capture is resolved once; release never recaptures a different window.
final class NativeWindowCapture: ActionWindowCapture {
    let id = UUID()
    private let lock = NSLock()
    private var target: NativeWindowTarget?
    private var resolved = false
    func resolve(_ value: NativeWindowTarget?) { lock.lock(); target = value; resolved = true; lock.unlock() }
    var isResolved: Bool { lock.lock(); defer { lock.unlock() }; return resolved }
    func read() -> NativeWindowTarget? { lock.lock(); defer { lock.unlock() }; return target }
}

final class NativeWindowActionExecutor {
    static let shared = NativeWindowActionExecutor(engine: NativeWindowEngine(access: .live), observeLifecycle: true)
    private let queue = DispatchQueue(label: "tw.com.prizm.spira.windows", qos: .userInitiated)
    private let lock = NSLock()
    private var busy = false
    private var capturing: UUID?
    private let engine: NativeWindowEngine
    private var termination: NSObjectProtocol?
    private var timer: DispatchSourceTimer?
    private let notificationCenter: NotificationCenter
    private let deliver: (@escaping () -> Void) -> Void

    init(engine: NativeWindowEngine, observeLifecycle: Bool = false,
         notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
         deliver: @escaping (@escaping () -> Void) -> Void = { work in DispatchQueue.main.async(execute: work) }) {
        self.engine = engine; self.notificationCenter = notificationCenter; self.deliver = deliver
        guard observeLifecycle else { return }
        termination = notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: nil) { [weak self] event in
            guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.queue.async { [weak self] in self?.engine.purge(pid: app.processIdentifier) }
        }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 30, repeating: 30)
        timer.setEventHandler { [weak self] in
            guard let self, self.reserve() else { return }
            self.engine.purgeClosed(); self.release()
        }
        timer.resume(); self.timer = timer
    }
    private func reserve(capture: UUID? = nil) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !busy else { return false }; busy = true; capturing = capture; return true
    }
    private func reserveExecution(for capture: NativeWindowCapture) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if busy {
            // One committed command can continue its own in-flight context capture.
            guard capturing == capture.id else { return false }
        } else { busy = true }
        capturing = nil
        return true
    }
    private func release(capture: UUID? = nil) {
        lock.lock(); defer { lock.unlock() }
        if let capture, capturing != capture { return }
        busy = false; capturing = nil
    }

    func capture(pid: pid_t, debugModeEnabled: Bool) -> NativeWindowCapture {
        let capture = NativeWindowCapture()
        guard !RuntimeEnvironment.isPreviewHost, !debugModeEnabled, reserve(capture: capture.id) else {
            capture.resolve(nil); return capture
        }
        queue.async { [self] in
            capture.resolve(engine.capture(pid: pid)); release(capture: capture.id)
        }
        return capture
    }

    /// One preview at a time; a release can continue its own preview reservation.
    @MainActor func preview(_ request: NativeWindowRequest, capture: NativeWindowCapture,
                            valid: @escaping () -> Bool, debugModeEnabled: Bool,
                            displays: [WindowGeometry.Display]? = nil, completion: @escaping (NativeWindowPreviewResult) -> Void) {
        guard !RuntimeEnvironment.isPreviewHost, !debugModeEnabled, valid() else { completion(.unavailable); return }
        guard capture.isResolved, reserve(capture: capture.id) else { completion(.deferred); return }
        let deadline = engine.clock() + NativeWindowEngine.previewTimeout
        let displays = displays ?? NativeWindowAccess.displays()
        queue.async { [self] in
            let result = capture.read().map { target in
                engine.preview(request, target: target, displays: displays, deadline: deadline, valid: valid)
            } ?? .unavailable
            release(capture: capture.id)
            deliver {
                completion(!valid() ? .unavailable : (self.engine.clock() >= deadline ? .expired : result))
            }
        }
    }

    @MainActor func execute(_ request: NativeWindowRequest, context: ActionContext,
                            valid: @escaping () -> Bool,
                            displays: [WindowGeometry.Display]? = nil, completion: @escaping (ActionResult) -> Void) {
        guard valid() else { completion(.suppressed); return }
        guard !RuntimeEnvironment.isPreviewHost, let capture = context.windowCapture as? NativeWindowCapture, reserveExecution(for: capture) else {
            completion(.unavailable(String(localized: L10n.System.windowUnavailable))); return
        }
        let deadline = engine.clock() + NativeWindowEngine.executionTimeout(request)
        let displays = displays ?? NativeWindowAccess.displays()
        TriggerLatency.shared.mark(context.latency, .workerQueued)
        queue.async { [self] in
            TriggerLatency.shared.mark(context.latency, .workerStarted)
            TriggerLatency.shared.mark(context.latency, .updateBegin)
            let result: NativeWindowEngine.Outcome
            if let target = capture.read() {
                result = engine.execute(request, target: target, displays: displays, deadline: deadline,
                    valid: valid)
            } else { result = .unavailable }
            release()
            TriggerLatency.shared.mark(context.latency, .updateEnd)
            let outcome = engine.clock() >= deadline ? NativeWindowEngine.Outcome.expired : result
            if outcome == .success { TriggerLatency.shared.mark(context.latency, .stateObserved) }
            deliver { completion(Self.result(outcome)) }
        }
    }
    deinit {
        timer?.setEventHandler {}; timer?.cancel()
        if let termination { notificationCenter.removeObserver(termination) }
    }

    static func result(_ outcome: NativeWindowEngine.Outcome) -> ActionResult {
        switch outcome {
        case .success: return .success
        case .unavailable: return .providerDiagnostic(status: .unavailable, code: "window.unavailable", message: String(localized: L10n.System.windowUnavailable))
        case .targetChanged: return .providerDiagnostic(status: .unavailable, code: "window.targetChanged", message: String(localized: L10n.System.targetChanged))
        case .unsupported: return .providerDiagnostic(status: .unavailable, code: "window.unsupported", message: String(localized: L10n.System.windowUnsupported))
        case .noHistory: return .providerDiagnostic(status: .unavailable, code: "window.noHistory", message: String(localized: L10n.System.windowNoHistory))
        case .constrained: return .providerDiagnostic(status: .failed, code: "window.constrained", message: String(localized: L10n.System.windowConstrained))
        case .failed: return .providerDiagnostic(status: .failed, code: "window.writeFailed", message: String(localized: L10n.System.windowFailed))
        case .expired: return .providerDiagnostic(status: .failed, code: "window.unverified", message: String(localized: L10n.System.windowFailed))
        }
    }
}
