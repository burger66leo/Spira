import CoreGraphics
import Foundation

/// Fixed 11 o'clock → 3 o'clock arc around the pointer.
/// Visual positions are independent of the gesture's physical rotation angle.
enum BubbleLayout {
    static let panelSide = DialFeedbackLayout.panelSide
    static let collapsedRadius: CGFloat = 24
    static let neutralDegrees = -120.0
    static let center = DialFeedbackLayout.center

    static func origin(pointer: CGPoint) -> CGPoint {
        CGPoint(x: pointer.x - panelSide / 2, y: pointer.y - panelSide / 2)
    }

    static func labelAbove(pointer: CGPoint, visibleFrame: CGRect) -> Bool {
        pointer.y - visibleFrame.minY < 110
    }

    static func angle(for position: Double, actionCount: Int = DialSelection.maxStep) -> Double {
        neutralDegrees + position * 120.0 / Double(max(1, actionCount))
    }

    static func point(for position: Double, reveal: Double, appearance: RingAppearance = .balanced,
                      actionCount: Int = DialSelection.maxStep, handedness: DialHandedness = .right) -> CGPoint {
        let amount = min(1, max(0, reveal))
        let radius = collapsedRadius + (appearance.radius - collapsedRadius) * amount
        return oriented(point(radius: radius, angle: angle(for: position, actionCount: actionCount)), handedness: handedness)
    }

    /// Pointer motion depends only on normalized arc travel, never item count.
    static func pointerPoint(forTravel travel: Double, reveal: Double,
                             appearance: RingAppearance = .balanced, handedness: DialHandedness = .right) -> CGPoint {
        let amount = min(1, max(0, reveal))
        let radius = collapsedRadius + 3 + (appearance.radius + appearance.bubbleDiameter / 2 + 7 - collapsedRadius - 3) * amount
        return oriented(point(radius: radius, angle: neutralDegrees + min(max(travel, 0), 1) * 120), handedness: handedness)
    }

    static func dismissedPoint(for position: Double, reveal: Double,
                               closingPosition: Int?, progress: Double, appearance: RingAppearance = .balanced,
                               actionCount: Int = DialSelection.maxStep, handedness: DialHandedness = .right) -> CGPoint {
        let start = point(for: position, reveal: reveal, appearance: appearance, actionCount: actionCount, handedness: handedness)
        guard closingPosition == Int(position) else { return start }
        let amount = min(1, max(0, progress))
        return CGPoint(x: start.x + (center.x - start.x) * amount,
                       y: start.y + (center.y - start.y) * amount)
    }

    private static func oriented(_ point: CGPoint, handedness: DialHandedness) -> CGPoint {
        CGPoint(x: handedness == .left ? panelSide - point.x : point.x, y: point.y)
    }

    private static func point(radius: CGFloat, angle: Double) -> CGPoint {
        let radians = angle * .pi / 180
        return CGPoint(x: panelSide / 2 + radius * cos(radians),
                       y: panelSide / 2 + radius * sin(radians))
    }
}
