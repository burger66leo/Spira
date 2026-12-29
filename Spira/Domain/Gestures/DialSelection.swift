import Foundation

/// One continuous phase advances from Cancel to five clockwise actions.
enum DialSelection {
    static let slotCount = 6
    static let maxStep = slotCount - 1

    /// Convert a position on the fixed arc into bubble-center coordinates.
    /// This conversion changes selection boundaries, never visual movement speed.
    static func phase(for travel: Double, actionCount: Int) -> Double {
        travel * Double(max(0, actionCount))
    }

    static func step(for phase: Double, actionCount: Int = maxStep) -> Int {
        min(actionCount, max(0, Int(floor(phase + 0.5))))
    }

    static func slot(for step: Int, actionCount: Int = maxStep) -> Int {
        min(max(step, 0), actionCount)
    }

    static func actionIndex(for step: Int, actionCount: Int = maxStep) -> Int? {
        let slot = slot(for: step, actionCount: actionCount)
        if slot == 0 { return nil }
        return slot - 1
    }

    static func position(forAction index: Int) -> Int {
        index + 1
    }

}
