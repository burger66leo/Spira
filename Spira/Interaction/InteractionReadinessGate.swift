import Foundation

/// Enabling execution during an existing contact never acquires that contact mid-gesture.
struct InteractionReadinessGate {
    private(set) var enabled = false
    private var devices: Set<UInt> = []
    private var waitingForRelease = false
    @discardableResult mutating func setEnabled(_ value: Bool) -> Bool {
        guard value != enabled else { return false }
        enabled = value; waitingForRelease = value && !devices.isEmpty
        return true
    }
    mutating func reset() { enabled = false; devices.removeAll(); waitingForRelease = false }
    mutating func process(_ frame: TouchFrame) -> Bool {
        if frame.fingers.contains(where: { $0.state != 5 }) { devices.insert(frame.deviceID) }
        else { devices.remove(frame.deviceID) }
        guard enabled else { return false }
        if waitingForRelease {
            if devices.isEmpty { waitingForRelease = false }
            return false
        }
        return true
    }
}
