import Foundation

enum ContactOwner { case ring, track, passthrough }

struct ContactRoute {
    let owner: ContactOwner?
    let startingGesture: ResolvedGesture?
    let transferredToRing: Bool
    let accepted: Bool
    var sendToRing: Bool { accepted && owner == .ring }
}

/// Contact ownership only. Recognizers, selection and effects live in InteractionEngine.
final class ContactRouter {
    private(set) var owner: ContactOwner?
    private var deviceID: UInt?
    private var allowsRingTransition = false
    var ownsTrack: Bool { owner == .track }

    func accepts(_ frame: TouchFrame) -> Bool { deviceID == nil || frame.deviceID == deviceID }

    func process(_ frame: TouchFrame, trackCanTransfer: Bool = false, gestures: () -> [ResolvedGesture]) -> ContactRoute {
        if !accepts(frame) {
            return .init(owner: owner, startingGesture: nil, transferredToRing: false, accepted: false)
        }
        if deviceID == nil && frame.hasLiveContacts { deviceID = frame.deviceID }
        var starting: ResolvedGesture?
        var transferred = false
        if frame.hasLiveContacts && !frame.isTimeout {
            if ((owner == .passthrough && allowsRingTransition) || (owner == .track && trackCanTransfer)) && frame.fingers.count == 2 {
                transferred = owner == .track
                owner = .ring
            }
            if owner == nil {
                allowsRingTransition = frame.fingers.count == 1
                if frame.fingers.count == 1 {
                    let matches = gestures().filter { $0.snapshot.isEnabled && $0.snapshot.fingerCount == 1 && $0.snapshot.acceptsStart(frame.fingers[0]) }
                    starting = matches.count == 1 ? matches.first : nil
                    owner = starting == nil ? .passthrough : .track
                } else { owner = frame.fingers.count == 2 ? .ring : .passthrough }
            }
        }
        let result = ContactRoute(owner: owner, startingGesture: starting, transferredToRing: transferred, accepted: true)
        if !frame.hasLiveContacts || frame.isTimeout { reset() }
        return result
    }

    func reset() { owner = nil; deviceID = nil; allowsRingTransition = false }
}
