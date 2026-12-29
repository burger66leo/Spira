import Foundation

enum TrackMotionEvent {
    case moved(displacement: Double)
    case tapped
    case ended
    case cancelled(GestureCancellationReason)
}

/// Recognizes one-finger motion. It knows geometry, never actions or platform policy.
final class TrackGestureRecognizer {
    private(set) var state: TrackGestureState = .idle
    private(set) var candidateReady = false
    private(set) var start: CGPoint?
    private(set) var current: CGPoint?
    private(set) var armingProgress = 0.0
    private var binding: ResolvedGestureBinding?
    private var fingerID: Int32?
    private var deviceID: UInt?
    private var firstTime = 0.0
    private var lastTime = 0.0
    private var armed = false

    func reset() {
        state = .idle; candidateReady = false
        binding = nil; fingerID = nil; deviceID = nil; start = nil; current = nil; armingProgress = 0; armed = false
    }

    func cancel(_ reason: GestureCancellationReason) -> TrackMotionEvent? {
        guard state == .recognizing || state == .active else { return nil }
        state = .cancelled; candidateReady = false
        return .cancelled(reason)
    }

    func process(_ frame: TouchFrame, binding: ResolvedGestureBinding? = nil) -> TrackMotionEvent? {
        guard frame.time.isFinite, frame.fingers.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return cancel(.inputSessionReset) }
        if state == .idle {
            guard frame.hasLiveContacts, frame.fingers.count == 1, let binding,
                  binding.isEnabled, binding.fingerCount == 1,
                  binding.acceptsStart(frame.fingers[0]) else { return nil }
            let finger = frame.fingers[0]
            self.binding = binding; fingerID = finger.id; deviceID = frame.deviceID
            start = CGPoint(x: finger.x, y: finger.y); current = start
            firstTime = frame.time; lastTime = frame.time
            armed = binding.armingSeconds == 0
            state = .recognizing
        }
        guard frame.deviceID == deviceID, let binding = self.binding, let start else { return nil }
        guard state == .recognizing || state == .active else { return nil }
        if frame.isTimeout { return cancel(.timeout) }
        guard frame.time >= lastTime, frame.time - lastTime < 0.20 else { return cancel(.frameGap) }
        if frame.fingers.count > 1 { return cancel(.extraFinger) }
        let trigger = binding.triggerConfiguration
        let hold = binding.armingSeconds
        armingProgress = hold == 0 ? 1 : min(1, max(0, (frame.time - firstTime) / hold))
        if trigger.activation == .tap {
            if let finger = frame.fingers.first {
                guard finger.id == fingerID else { return cancel(.contactChanged) }
                current = CGPoint(x: finger.x, y: finger.y)
                if hypot(finger.x - start.x, finger.y - start.y) > trigger.tapMovementTolerance { return cancel(.tapMoved) }
                if !binding.activationRect.contains(finger) { return cancel(.outsideTrigger) }
            }
            if frame.time - firstTime > trigger.tapMaximumDuration { return cancel(.tapExpired) }
            if !frame.hasLiveContacts {
                guard armingProgress >= 1 else { return cancel(.releasedBeforeArming) }
                state = .ended; candidateReady = false
                return .tapped
            }
            lastTime = frame.time
            return nil
        }
        if !frame.hasLiveContacts {
            if !armed && trigger.reference == .contact { return cancel(.releasedBeforeArming) }
            state = .ended; candidateReady = false
            return .ended
        }
        guard frame.fingers[0].id == fingerID else { return cancel(.contactChanged) }
        lastTime = frame.time
        let finger = frame.fingers[0]
        current = CGPoint(x: finger.x, y: finger.y)
        if !armed {
            // Authored hold-to-arm gestures retain their stationary contact contract.
            if hypot(finger.x - start.x, finger.y - start.y) > 0.025 { return cancel(.movedBeforeArming) }
            guard frame.time - firstTime >= hold else { return nil }
            armed = true
            return nil
        }
        let dx = finger.x - start.x, dy = finger.y - start.y
        let travel = binding.axis == .horizontal ? dx : dy
        let origin = binding.resolvedTrigger.origin(contact: start)
        let major = (binding.axis == .horizontal ? finger.x - origin.x : finger.y - origin.y)
        let minor = binding.axis == .horizontal ? dy : dx
        if state == .recognizing {
            if abs(minor) > 0.07 && abs(minor) > abs(travel) * 1.2 { return cancel(.wrongAxis) }
            if abs(travel) >= 0.012 && abs(travel) >= abs(minor) * 1.8 { candidateReady = true }
            guard abs(travel) > 0.001 else { return nil }
            guard abs(major) >= binding.motionThreshold else { return nil }
            guard abs(travel) >= abs(minor) * 1.5 else {
                if hypot(major, minor) > 0.12 { return cancel(.wrongDirection) }
                return nil
            }
            state = .active; candidateReady = true
        }
        return .moved(displacement: major)
    }
}
