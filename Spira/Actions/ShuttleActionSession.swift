import Foundation

/// Serial, latest-request-wins command transport. Issued tiers are estimates, not playback feedback.
/// Call all methods and scheduled callbacks on the same queue.
final class ShuttleActionSession {
    typealias Command = ShuttleCommand
    struct Failure: Equatable {
        enum Phase: Equatable { case command, completion }
        let phase: Phase
        let command: Command
        let result: ActionResult
        let cleanup: ActionResult?
        let stopUnconfirmed: Bool
    }
    typealias Schedule = (TimeInterval, @escaping () -> Void) -> (() -> Void)
    private let now: () -> TimeInterval
    private let schedule: Schedule
    private let valid: () -> Bool
    private let canStop: () -> Bool
    private let send: (Command) -> ActionResult
    private let failed: (Failure) -> Void
    private var cancelPending: (() -> Void)?
    private var generation = 0
    private var desired = 0
    private var issued: Int?
    private var nextDirectionAt = 0.0
    private var finished = false
    private var hasWritten = false
    static let restartDelay: TimeInterval = 0.100
    static let incrementDelay: TimeInterval = 0.040

    init(now: @escaping () -> TimeInterval, schedule: @escaping Schedule,
         valid: @escaping () -> Bool, canStop: @escaping () -> Bool,
         send: @escaping (Command) -> ActionResult, failed: @escaping (Failure) -> Void) {
        self.now = now; self.schedule = schedule; self.valid = valid
        self.canStop = canStop; self.send = send; self.failed = failed
    }

    func submit(_ tier: Int) {
        guard !finished else { return }
        guard (-3...3).contains(tier), valid() else { finish(); return }
        desired = tier
        invalidatePending()
        advance()
    }

    /// Release/cancel stops only the captured foreground target. Focus loss simply ends ownership.
    func finish(stop: Bool = true) {
        guard !finished else { return }
        finished = true; invalidatePending()
        if stop, hasWritten, issued != 0, canStop() {
            let result = send(.stop)
            if !accepted(result) {
                failed(.init(phase: .completion, command: .stop, result: result, cleanup: nil, stopUnconfirmed: true))
            }
        }
    }

    private func invalidatePending() {
        generation &+= 1; cancelPending?(); cancelPending = nil
    }
    private func emit(_ command: Command, tier: Int) -> Bool {
        guard valid() else { finish(); return false }
        let result = send(command)
        guard accepted(result) else {
            finished = true; invalidatePending()
            // Retire before cleanup/callback so reentrancy cannot restart this contact.
            let needsStop = hasWritten && issued != 0
            let cleanup = command != .stop && needsStop && canStop() ? send(.stop) : nil
            failed(.init(phase: .command, command: command, result: result, cleanup: cleanup,
                stopUnconfirmed: command == .stop || (needsStop && !(cleanup.map(accepted) ?? false))))
            return false
        }
        hasWritten = true; issued = tier
        return true
    }
    private func accepted(_ result: ActionResult) -> Bool {
        result.receipt.status == .requested || result.receipt.status == .success
    }
    private func advance() {
        guard !finished else { return }
        guard valid() else { finish(); return }
        if desired == 0 {
            if let issued, issued != 0, emit(.stop, tier: 0) { nextDirectionAt = now() + Self.restartDelay }
            return
        }
        // Establish a known baseline; never assume Resolve was stopped before contact.
        if issued == nil || (issued! * desired > 0 && abs(desired) < abs(issued!)) {
            guard emit(.stop, tier: 0) else { return }
            nextDirectionAt = now() + Self.restartDelay
        }
        guard issued != desired else { return }
        let reversing = (issued ?? 0) * desired < 0
        let delay = reversing ? 0 : max(0, nextDirectionAt - now())
        if delay > 0 {
            let token = generation
            cancelPending = schedule(delay) { [weak self] in
                guard let self, !self.finished, self.generation == token else { return }
                self.cancelPending = nil; self.advance()
            }
            return
        }
        let direction = desired < 0 ? -1 : 1
        let next = reversing || issued == 0 ? direction : (issued ?? 0) + direction
        guard emit(direction < 0 ? .reverse : .forward, tier: next) else { return }
        nextDirectionAt = now() + Self.incrementDelay
        if issued != desired { advance() }
    }
}
