import Foundation

/// Dial owns its composition and focus reference; the shared resolver owns effects.
enum DialFeedbackLayout {
    static let panelSide: CGFloat = 600
    static let center = CGPoint(x: panelSide / 2, y: panelSide / 2)
    static let labelWidth: CGFloat = 240
    static func labelFrame(appearance: RingAppearance, labelAbove: Bool) -> CGRect {
        CGRect(x: center.x - labelWidth / 2,
               y: center.y + (labelAbove ? -appearance.labelOffset : appearance.labelOffset) - 16,
               width: labelWidth, height: 32)
    }
    static var component: FeedbackComponentLayout { component(appearance: .balanced, labelAbove: false) }

    static func component(appearance: RingAppearance, labelAbove: Bool, handedness: DialHandedness = .right) -> FeedbackComponentLayout {
        // Reserve the full arc and pivot, independent of reveal and selection.
        let radius = appearance.radius
        let bubbleRadius = appearance.bubbleDiameter * 1.18 / 2
        let arc = CGRect(x: center.x - radius / 2 - bubbleRadius,
                         y: center.y - radius - bubbleRadius,
                         width: radius * 1.5 + bubbleRadius * 2,
                         height: radius + bubbleRadius * 2)
        let pointerRadius = radius + appearance.bubbleDiameter / 2 + 7
        let pointer = CGRect(x: center.x - pointerRadius / 2 - 3.5,
                             y: center.y - pointerRadius - 3.5,
                             width: pointerRadius * 1.5 + 7, height: pointerRadius + 7)
        let pivot = CGRect(x: center.x - 32, y: center.y - 32, width: 64, height: 64)
        let label = labelFrame(appearance: appearance, labelAbove: labelAbove)
        let bounds = arc.union(pointer).union(pivot).union(label)
        let visibleBounds = handedness == .left
            ? CGRect(x: panelSide - bounds.maxX, y: bounds.minY, width: bounds.width, height: bounds.height)
            : bounds
        return .init(contentSize: CGSize(width: panelSide, height: panelSide),
                     bodyFrame: visibleBounds, interactionAnchor: center,
                     focusReference: visibleBounds)
    }
}
