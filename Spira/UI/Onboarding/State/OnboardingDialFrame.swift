import Foundation

/// One deterministic presentation clock, independent of hardware and onboarding readiness.
struct OnboardingDialFrame: Equatable {
    static let duration = 8.6
    let rotation: Double
    let visibility: Double

    init(time: Double, reducedMotion: Bool = false) {
        let phase = reducedMotion ? 5.4 : max(0, time.isFinite ? time : 0).truncatingRemainder(dividingBy: Self.duration)
        func ramp(_ start: Double, _ end: Double) -> Double {
            let value = min(1, max(0, (phase - start) / (end - start)))
            return value * value * (3 - 2 * value)
        }
        visibility = ramp(0.4, 0.9) * (1 - ramp(7.2, 8.1))
        let travel = 0.74 * ramp(0.8, 5.0) * (1 - ramp(5.8, 7.0))
        rotation = travel > 0 ? -(RotationSettings.activationRadians + travel * RotationSettings.referenceTravelRadians) : 0
    }
}
