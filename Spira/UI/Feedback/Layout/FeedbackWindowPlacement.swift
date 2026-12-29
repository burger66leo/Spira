import Foundation

/// Coordinates entering the host are AppKit screen coordinates; clip uses top-left canvas coordinates.
struct FeedbackWindowPlacement: Equatable {
    enum Anchor {
        case interaction(CGPoint, keepForegroundVisible: Bool)
        case contentCenter(CGPoint)
        case notification(CGPoint)
    }
    let frame: CGRect
    let canvasClip: CGRect

    static func resolve(plan: FeedbackPresentationPlan, anchor: Anchor, visibleFrame: CGRect) -> Self {
        let layout = plan.canvas
        let size = plan.component.contentSize
        var foreground: CGRect
        switch anchor {
        case let .interaction(point, clamp):
            let pivot = plan.component.interactionAnchor
            foreground = CGRect(x: point.x - pivot.x, y: point.y - (size.height - pivot.y), width: size.width, height: size.height)
            if clamp, visibleFrame.width >= size.width, visibleFrame.height >= size.height {
                foreground.origin.x = min(max(foreground.minX, visibleFrame.minX), visibleFrame.maxX - size.width)
                foreground.origin.y = min(max(foreground.minY, visibleFrame.minY), visibleFrame.maxY - size.height)
            }
        case let .notification(point):
            foreground = notificationFrame(point, size: size, visibleFrame: visibleFrame)
        case let .contentCenter(point):
            foreground = CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height)
        }
        let full = CGRect(x: foreground.minX - layout.contentOrigin.x, y: foreground.minY - layout.contentOrigin.y,
                          width: layout.canvasSize.width, height: layout.canvasSize.height)
        let frame = full.intersection(visibleFrame)
        guard !frame.isNull, !frame.isEmpty else { return .init(frame: .zero, canvasClip: .zero) }
        let clip = CGRect(x: frame.minX - full.minX, y: full.maxY - frame.maxY, width: frame.width, height: frame.height)
        return .init(frame: frame, canvasClip: clip)
    }

    /// Notifications intentionally appear beside the pointer, independent of gesture anchoring.
    static func notificationFrame(_ pointer: CGPoint, size: CGSize, visibleFrame: CGRect) -> CGRect {
        CGRect(x: min(max(pointer.x + 24, visibleFrame.minX), max(visibleFrame.minX, visibleFrame.maxX - size.width)),
               y: min(max(pointer.y + 26, visibleFrame.minY), max(visibleFrame.minY, visibleFrame.maxY - size.height)), width: size.width, height: size.height)
    }
}
