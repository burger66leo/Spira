import Foundation

/// Invalidates UI/action work already queued when setup or permission loss pauses execution.
final class InteractionExecutionPermit {
    private let lock = NSLock()
    private var enabled = false
    private var generation: UInt64 = 0
    func setEnabled(_ value: Bool) {
        lock.lock(); defer { lock.unlock() }
        if value != enabled { generation &+= 1; enabled = value }
    }
    func capture() -> UInt64? {
        lock.lock(); defer { lock.unlock() }
        return enabled ? generation : nil
    }
    func isValid(_ ticket: UInt64?) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return enabled && ticket == generation
    }
}
