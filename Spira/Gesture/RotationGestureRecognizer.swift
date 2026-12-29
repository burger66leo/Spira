import Foundation

/// Pure geometry. All coordinates are trackpad normalized; UI and actions live elsewhere.
final class RotationGestureRecognizer {
    private(set) var state: GestureState = .idle
    private(set) var angularVelocity = 0.0
    private var deviceID: UInt?
    private var previous: [Int32: Finger] = [:]
    private var accumulated = 0.0
    private var lastTime = 0.0
    private var rotationFrames = 0
    private var tangentialTravel = 0.0
    private var radialTravel = 0.0
    private var radialDominantFrames = 0
    private var pinchRadialTravel = 0.0
    private var pinchTangentialTravel = 0.0
    private var startCentroid = (x: 0.0, y: 0.0)
    private var candidateReady = false
    static let activation = RotationSettings.activationRadians
    private let maxFrameGap = 0.20

    func reset() {
        state = .idle
        deviceID = nil
        previous = [:]
        accumulated = 0
        rotationFrames = 0
        tangentialTravel = 0
        radialTravel = 0
        radialDominantFrames = 0
        pinchRadialTravel = 0
        pinchTangentialTravel = 0
        candidateReady = false
        angularVelocity = 0
    }

    @discardableResult
    func cancel(_ reason: GestureCancellationReason) -> GestureEvent? {
        guard state != .idle && state != .rejected else { return nil }
        state = .rejected
        candidateReady = false
        return .cancelled(reason)
    }

    func process(_ frame: TouchFrame) -> GestureEvent? {
        if let deviceID, deviceID != frame.deviceID { return nil }
        if frame.isTimeout {
            let event = cancel(.timeout)
            if frame.fingers.isEmpty { reset() }
            return event
        }
        switch state {
        case .tracking, .active:
            if frame.time < lastTime || frame.time - lastTime >= maxFrameGap {
                let event = cancel(.frameGap)
                if !frame.hasLiveContacts { reset() }
                return event
            }
        default: break
        }
        let fingers = frame.fingers
        if !frame.hasLiveContacts {
            let event: GestureEvent?
            if case .active = state { event = .ended }
            else if candidateReady { event = .candidateReady(false) }
            else { event = nil }
            reset()
            return event
        }
        guard fingers.count == 2 else {
            if fingers.count > 2 { return cancel(.extraFinger) }
            if case .active = state {
                state = .rejected
                candidateReady = false
                return .ended // partial lift finishes once, then waits for full release
            }
            return cancel(.contactChanged)
        }
        deviceID = frame.deviceID
        let current = Dictionary(uniqueKeysWithValues: fingers.map { ($0.id, $0) })
        if case .rejected = state { return nil }
        if previous.count == 2 {
            guard previous[fingers[0].id] != nil, previous[fingers[1].id] != nil else {
                return cancel(.contactChanged)
            }
        }
        guard let a = previous[fingers[0].id], let b = previous[fingers[1].id] else {
            state = .tracking
            startCentroid = ((fingers[0].x + fingers[1].x) / 2, (fingers[0].y + fingers[1].y) / 2)
            previous = current
            lastTime = frame.time
            return nil
        }
        let da = (fingers[0].x - a.x, fingers[0].y - a.y)
        let db = (fingers[1].x - b.x, fingers[1].y - b.y)
        let ma = hypot(da.0, da.1), mb = hypot(db.0, db.1)
        let oldVector = (b.x - a.x, b.y - a.y)
        let newVector = (fingers[1].x - fingers[0].x, fingers[1].y - fingers[0].y)
        guard hypot(oldVector.0, oldVector.1) > 0.055,
              hypot(newVector.0, newVector.1) > 0.055 else { return nil }
        let cross = oldVector.0 * newVector.1 - oldVector.1 * newVector.0
        let dot = oldVector.0 * newVector.0 + oldVector.1 * newVector.1
        let delta = atan2(cross, dot)
        defer { previous = current; lastTime = frame.time }
        guard abs(delta) < 0.30 else { return nil } // reject abrupt contact reassignment
        angularVelocity = delta / max(frame.time - lastTime, 0.001)
        let spread = hypot(oldVector.0, oldVector.1)
        let radial = abs((oldVector.0 * (newVector.0 - oldVector.0) + oldVector.1 * (newVector.1 - oldVector.1)) / spread)
        let tangential = abs((oldVector.0 * (newVector.1 - oldVector.1) - oldVector.1 * (newVector.0 - oldVector.0)) / spread)
        // Use recent radial evidence so an initial twist cannot hide a later pinch.
        // Keep checking after activation, when suppression would otherwise persist.
        if radial > tangential * 1.4 {
            radialDominantFrames += 1
            pinchRadialTravel += radial
            pinchTangentialTravel += tangential
        } else if max(ma, mb) > 0.0003 {
            radialDominantFrames = 0
            pinchRadialTravel = 0
            pinchTangentialTravel = 0
        }
        if radialDominantFrames >= 2 && pinchRadialTravel > 0.025 && pinchTangentialTravel < pinchRadialTravel * 0.7 {
            return cancel(.pinch)
        }
        if case .tracking = state {
            if fingers.contains(where: { $0.state == 5 }) {
                return cancel(.click)
            }
            let centroid = ((fingers[0].x + fingers[1].x) / 2, (fingers[0].y + fingers[1].y) / 2)
            let translation = hypot(centroid.0 - startCentroid.x, centroid.1 - startCentroid.y)
            if translation > 0.11 { return cancel(.scroll) }
            // A rotation can pivot around one resting finger. Only compare
            // directions when both fingers have moved enough to measure them.
            let movementFloor = 0.0003
            guard max(ma, mb) > movementFloor else { return nil }
            let anchored = min(ma, mb) < max(ma, mb) * 0.25
            let similarity = ma > movementFloor && mb > movementFloor
                ? (da.0 * db.0 + da.1 * db.1) / (ma * mb) : 0
            let relativeMotion = hypot(da.0 - db.0, da.1 - db.1)
            let commonMotion = hypot(da.0 + db.0, da.1 + db.1)
            radialTravel += radial
            guard (anchored || similarity < 0.35), relativeMotion > commonMotion * 0.8 else {
                accumulated *= 0.8 // parallel scroll must not build toward activation
                rotationFrames = 0
                if candidateReady && similarity > 0.6 && translation > 0.03 {
                    return cancel(.scroll)
                }
                return nil
            }
            guard tangential > radial * 1.35 else {
                accumulated *= 0.8
                rotationFrames = 0
                return nil
            }
            tangentialTravel += tangential
            if abs(delta) > 0.0015 { rotationFrames += 1 }
            if !candidateReady, rotationFrames >= 2,
               abs(accumulated + delta) > 0.03, tangentialTravel > 0.005,
               translation < 0.05 {
                candidateReady = true
                accumulated += delta
                return .candidateReady(true)
            }
        }
        accumulated += delta
        if case .tracking = state {
            let centroid = ((fingers[0].x + fingers[1].x) / 2, (fingers[0].y + fingers[1].y) / 2)
            guard abs(accumulated) >= Self.activation, rotationFrames >= 3,
                  tangentialTravel >= 0.012, tangentialTravel > radialTravel * 1.4,
                  hypot(centroid.0 - startCentroid.x, centroid.1 - startCentroid.y) < 0.09 else { return nil }
            state = .active(progress: accumulated)
            return .activated(progress: accumulated)
        }
        state = .active(progress: accumulated)
        return .changed(progress: accumulated)
    }
}
