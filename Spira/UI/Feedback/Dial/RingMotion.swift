import Foundation

/// Shared visual timing and visibility math; components own animation of their fields.
enum RingMotion {
    static let revealDelay = 0.017
    static let springResponse = 0.32
    static let springDamping = 0.88
    static let settleDuration = 0.10
    static let collapseDuration = 0.22
    static let finalBubbleDelay = 0.34
    static let finalBubbleDuration = 0.08
    static let completionDelay = 0.44

    static func contentOpacity(reveal: Double) -> Double {
        min(1, max(0, (reveal - 0.18) / 0.82))
    }
    static func dismissalOpacity(_ progress: Double) -> Double {
        min(1, max(0, 1 - progress * 3))
    }
    static func pointerOpacity(reveal: Double, dismissal: Double) -> Double {
        min(1, max(0, (reveal - 0.45) / 0.55)) * dismissalOpacity(dismissal)
    }
}
