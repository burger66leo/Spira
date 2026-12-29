import Foundation

/// Global Dial orientation; action identities and physical edge bindings do not change.
enum DialHandedness: String, CaseIterable, Codable {
    case right, left
    var rotationSign: Double { self == .right ? 1 : -1 }
}

enum RotationSettings {
    static let activationRadians = 4.0 * Double.pi / 180.0
    static let defaultSensitivity = 1.0
    static let referenceTravelRadians = 56.0 * Double.pi / 180.0
    static let minimumSensitivity = 56.0 / 176.0
    static let maximumSensitivity = 56.0 / 41.0

    /// One unit traverses the fixed visual arc; action count only determines bubble centers.
    static func travel(for rotation: Double, sensitivity: Double) -> Double {
        let distance = max(0, abs(rotation) - activationRadians)
        return (rotation < 0 ? 1 : -1) * distance * clamped(sensitivity) / referenceTravelRadians
    }
    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return defaultSensitivity }
        return min(max(value, minimumSensitivity), maximumSensitivity)
    }
}
