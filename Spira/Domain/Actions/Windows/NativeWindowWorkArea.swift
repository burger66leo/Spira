import Foundation
import CoreGraphics

/// Adapted from Rectangle v2.0.3 StageUtil and its 190-point stageSize default.
/// Keep a stable reservation while recent apps are configured to remain visible.
enum NativeWindowWorkArea {
    enum Side { case left, right }
    static let reservationWidth: CGFloat = 190
    static func side(dockOrientation: String?, rightToLeft: Bool) -> Side {
        switch dockOrientation {
        case "left": .right
        case "right": .left
        default: rightToLeft ? .right : .left
        }
    }
    static func frame(_ visible: CGRect, stageEnabled: Bool, stripShown: Bool, side: Side) -> CGRect {
        guard stageEnabled, stripShown, visible.width > reservationWidth * 2 else { return visible }
        var result = visible
        result.size.width -= reservationWidth
        if side == .left { result.origin.x += reservationWidth }
        return result
    }
}
