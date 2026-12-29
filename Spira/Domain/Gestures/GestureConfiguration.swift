import Foundation

/// Values captured once per two-finger contact. Gesture logic never reads settings storage.
struct GestureConfiguration {
    let rotationSensitivity: Double
    var dialHandedness: DialHandedness = .right
    static let standard = GestureConfiguration(rotationSensitivity: RotationSettings.defaultSensitivity)
}
