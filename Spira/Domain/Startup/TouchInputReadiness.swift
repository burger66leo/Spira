import Foundation

struct TouchInputReadiness {
    private(set) var session: UInt64 = 0
    private(set) var touchSequence: UInt64 = 0
    private(set) var hasReceivedFrame = false
    private(set) var hasReceivedContact = false
    private(set) var lastContactTime: TimeInterval?
    private var sessionStartTime: TimeInterval = 0
    private var lastRecoveryTime: TimeInterval?
    mutating func beginSession(at time: TimeInterval) {
        session &+= 1
        hasReceivedFrame = false
        hasReceivedContact = false
        lastContactTime = nil
        sessionStartTime = time
    }
    mutating func receive(_ frame: TouchFrame) {
        hasReceivedFrame = true
        if frame.fingers.contains(where: { Finger.isActiveTouchState($0.state) && $0.state != 5 && $0.x.isFinite && $0.y.isFinite }) {
            hasReceivedContact = true
            touchSequence &+= 1
            lastContactTime = frame.time
        }
    }

    /// Called only after independent native input ends, using the same uptime clock as touch frames.
    mutating func claimRecovery(afterActivityAt activity: TimeInterval, now: TimeInterval) -> Bool {
        guard (0..<1).contains(now - activity),
              activity - (lastContactTime ?? sessionStartTime) >= 1,
              lastRecoveryTime.map({ now - $0 >= 30 }) ?? true else { return false }
        lastRecoveryTime = now
        return true
    }
}

struct TouchRuntimeSnapshot {
    let hardwareAvailable: Bool
    let deviceConnected: Bool
    let readiness: TouchInputReadiness
}

/// Framework enumeration creates fresh references even for unchanged hardware.
/// Compare hardware identities, retaining the count when an identity is unavailable.
struct TouchDeviceInventory: Equatable {
    let count: Int
    let hardwareIDs: Set<UInt64>

    init(_ deviceIDs: [UInt64?]) {
        count = deviceIDs.count
        hardwareIDs = Set(deviceIDs.compactMap { $0 })
    }
}
