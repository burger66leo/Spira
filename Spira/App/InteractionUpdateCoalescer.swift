import Foundation

/// Latest-value mailbox; delivery is always on the main actor at the declared cadence.
final class InteractionUpdateCoalescer {
    private let lock = NSLock()
    private let interval: TimeInterval
    private var pending: (@MainActor () -> Void)?
    private var scheduled = false
    private var generation: UInt64 = 0

    init(interval: TimeInterval) {
        precondition(interval.isFinite && interval > 0)
        self.interval = interval
    }

    func submit(update: @escaping @MainActor () -> Void) {
        lock.lock()
        pending = update
        let shouldSchedule = !scheduled
        scheduled = true
        let ticket = generation
        lock.unlock()
        if shouldSchedule {
            DispatchQueue.main.asyncAfter(deadline: .now() + interval) { [weak self] in
                self?.deliver(generation: ticket)
            }
        }
    }

    /// Terminal events discard pending presentation; device completion is independent.
    func takePending() -> [@MainActor () -> Void] {
        lock.lock(); defer { lock.unlock() }
        return takeLocked()
    }

    private func takeLocked() -> [@MainActor () -> Void] {
        let updates = [pending].compactMap { $0 }
        pending = nil; scheduled = false
        generation &+= 1
        return updates
    }

    @MainActor private func deliver(generation ticket: UInt64) {
        let updates: [@MainActor () -> Void]
        lock.lock()
        guard scheduled, ticket == generation else { lock.unlock(); return }
        updates = takeLocked()
        lock.unlock()
        updates.forEach { $0() }
    }
}

/// Discrete execution ordering is independent of the lifetime of dismissal animations.
enum InteractionCompletionDelivery {
    @MainActor static func finish(dismiss: () -> Void, execute: () -> Void) {
        dismiss()
        execute()
    }
}
