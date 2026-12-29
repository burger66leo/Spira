import Foundation
import simd

struct TrackpadMotionState {
    var tuning = TrackpadPresentationTuning.standard
    private(set) var current = SIMD2<Float>.zero
    private(set) var target = SIMD2<Float>.zero
    private(set) var velocity = SIMD2<Float>.zero
    private var dragging = false

    mutating func point(_ value: CGPoint?, reduceMotion: Bool) {
        dragging = value != nil && !reduceMotion
        target = reduceMotion ? .zero : SIMD2(Float(min(1, max(-1, value?.x ?? 0))), Float(min(1, max(-1, value?.y ?? 0))))
        if reduceMotion { current = .zero; velocity = .zero }
        // Keep velocity on release so the return continues from the current motion.
    }
    @discardableResult mutating func advance(seconds: Double) -> Bool {
        guard seconds.isFinite, seconds > 0 else { return current != target || velocity != .zero }
        let dt = Float(min(0.25, seconds))
        let frequency = dragging ? TrackpadPresentationTuning.dragFrequency : TrackpadPresentationTuning.returnFrequency
        // Exact critically damped spring step: stable across frame rates, with no repeated bouncing.
        let displacement = current - target
        let coefficient = velocity + frequency * displacement
        let decay = exp(-frequency * dt)
        current = target + (displacement + coefficient * dt) * decay
        velocity = (velocity - frequency * coefficient * dt) * decay
        for axis in 0..<2 {
            let bounded = min(1, max(-1, current[axis]))
            if bounded != current[axis] { current[axis] = bounded; velocity[axis] = 0 }
        }
        if simd_length(target - current) < 0.0002 && simd_length(velocity) < 0.002 {
            current = target; velocity = .zero
            return false
        }
        return true
    }
    var pitch: Float { tuning.pitch + current.y * TrackpadPresentationTuning.maximumTilt }
    var roll: Float { tuning.roll - current.x * TrackpadPresentationTuning.maximumTilt }
    var translation: SIMD3<Float> { [current.x * TrackpadPresentationTuning.maximumTranslation, 0, 0] }
}
