import Foundation

/// Native three-finger release assistance, inspired by 3FDragUnstuck (MIT).
/// A real empty hardware frame is required; timeout/recovery never synthesizes release.
struct ThreeFingerDragRelease {
    private struct Contact {
        var peak = 0
        var eligible: Bool
        var time: Double
    }
    private var contacts: [UInt: Contact] = [:]
    private var enabled = false
    private var lastRelease: Double?

    mutating func setEnabled(_ value: Bool) {
        guard enabled != value else { return }
        enabled = value
        // A preference or readiness change never acquires an existing contact.
        for device in Array(contacts.keys) { contacts[device]?.eligible = false }
    }

    mutating func reset() {
        contacts.removeAll(); enabled = false; lastRelease = nil
    }

    mutating func process(_ frame: TouchFrame, claimedBySpira: Bool) -> Bool {
        guard frame.time.isFinite else { reset(); return false }
        let count = frame.rawContactCount ?? frame.fingers.count
        var contact = contacts[frame.deviceID] ?? Contact(eligible: enabled, time: frame.time)
        let gap = frame.time - contact.time
        contact.time = frame.time
        contact.eligible = contact.eligible && enabled && !claimedBySpira
            && !frame.isTimeout && gap >= 0 && gap < 0.30 && count >= 0 && count <= 3
        if frame.isTimeout {
            // Retain rejection until real release, even if callbacks resume mid-contact.
            contacts[frame.deviceID] = contact
            return false
        }
        if count != 0 {
            contact.peak = max(contact.peak, count)
            contacts[frame.deviceID] = contact
            return false
        }
        contacts.removeValue(forKey: frame.deviceID)
        guard contact.eligible, contact.peak == 3,
              lastRelease.map({ frame.time - $0 >= 0.08 }) ?? true else { return false }
        lastRelease = frame.time
        return true
    }
}
