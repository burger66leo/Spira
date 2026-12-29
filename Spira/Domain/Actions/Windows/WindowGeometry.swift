import Foundation
import CoreGraphics
import SpiraExtensionKit

/// All runtime frames use the AX global coordinate system (primary display top = y 0).
/// Fractional formulas adapted from Rectangle v2.0.3; see Resources/Licenses/Rectangle.txt.
enum WindowGeometry {
    struct Display: Equatable {
        let id: UInt32
        let frame: CGRect
        let visibleFrame: CGRect
        let scale: CGFloat
    }

    static func valid(_ rect: CGRect) -> Bool {
        [rect.minX, rect.minY, rect.width, rect.height].allSatisfy(\.isFinite)
            && rect.width > 0 && rect.height > 0 && !rect.isNull
    }

    static func axFrame(_ cocoa: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: cocoa.minX, y: primaryTop - cocoa.maxY, width: cocoa.width, height: cocoa.height)
    }

    static func display(for window: CGRect, among displays: [Display]) -> Display? {
        guard valid(window) else { return nil }
        let usable = displays.filter { valid($0.frame) && valid($0.visibleFrame) && $0.scale.isFinite && $0.scale > 0 }
        // Stable display-id tie breaking, independent of NSScreen enumeration order.
        return usable.sorted { lhs, rhs in
            func area(_ display: Display) -> CGFloat {
                let intersection = window.intersection(display.frame)
                return intersection.isNull ? 0 : intersection.width * intersection.height
            }
            let left = area(lhs), right = area(rhs)
            if left != right { return left > right }
            func distance(_ display: Display) -> CGFloat {
                let x = max(display.frame.minX - window.midX, 0, window.midX - display.frame.maxX)
                let y = max(display.frame.minY - window.midY, 0, window.midY - display.frame.maxY)
                return x * x + y * y
            }
            let ld = distance(lhs), rd = distance(rhs)
            return ld == rd ? lhs.id < rhs.id : ld < rd
        }.first
    }

    static func frame(for command: ExtensionWindowCommand, display: Display, currentWindow: CGRect? = nil) -> CGRect? {
        let visible = display.visibleFrame
        guard valid(visible), display.scale.isFinite, display.scale > 0, command != .restore else { return nil }
        if command == .fillScreen { return visible }
        if command == .enterFullScreen { return valid(display.frame) ? display.frame : nil }
        if command == .exitFullScreen { return nil } // macOS owns the returning window frame.
        func centered(_ size: CGSize) -> CGRect {
            CGRect(x: round((visible.midX - size.width / 2) * display.scale) / display.scale,
                   y: round((visible.midY - size.height / 2) * display.scale) / display.scale,
                   width: size.width, height: size.height)
        }
        if command == .center {
            guard let currentWindow, valid(currentWindow) else { return nil }
            return centered(currentWindow.size)
        }
        guard let layout = command.layout else { return nil }
        return frame(for: layout, display: display)
    }

    static func frame(for layout: ExtensionWindowLayout, display: Display) -> CGRect? {
        guard layout.isValid, valid(display.visibleFrame), display.scale.isFinite, display.scale > 0 else { return nil }
        let area = display.visibleFrame.insetBy(dx: layout.margin, dy: layout.margin)
        guard valid(area), display.visibleFrame.contains(area) else { return nil }
        let width = floor(area.width * layout.width * display.scale + 0.0001) / display.scale
        let height = floor(area.height * layout.height * display.scale + 0.0001) / display.scale
        let x: CGFloat = switch layout.horizontal {
        case .left: area.minX
        case .center: round((area.midX - width / 2) * display.scale) / display.scale
        case .right: area.maxX - width
        }
        let y: CGFloat = switch layout.vertical {
        case .top: area.minY
        case .center: round((area.midY - height / 2) * display.scale) / display.scale
        case .bottom: area.maxY - height
        }
        let result = CGRect(x: max(area.minX, min(x, area.maxX - width)),
                            y: max(area.minY, min(y, area.maxY - height)), width: width, height: height)
        return valid(result) ? result : nil
    }

    static func frame(for request: NativeWindowRequest, display: Display, currentWindow: CGRect? = nil) -> CGRect? {
        switch request {
        case .command(let command): frame(for: command, display: display, currentWindow: currentWindow)
        case .layout(let layout): frame(for: layout, display: display)
        }
    }

    static func matches(_ actual: CGRect, _ expected: CGRect, tolerance: CGFloat = 1) -> Bool {
        valid(actual) && valid(expected) && abs(actual.minX - expected.minX) <= tolerance
            && abs(actual.minY - expected.minY) <= tolerance
            && abs(actual.width - expected.width) <= tolerance && abs(actual.height - expected.height) <= tolerance
    }

    static func constrainedOrigin(for request: NativeWindowRequest, target: CGRect, actualSize: CGSize, visible: CGRect) -> CGPoint {
        let layout: ExtensionWindowLayout?
        switch request {
        case .command(let command): layout = command.layout
        case .layout(let value): layout = value
        }
        guard let layout else { return constrainedOrigin(target: target, actualSize: actualSize, visible: visible) }
        let area = visible.insetBy(dx: layout.margin, dy: layout.margin)
        let x: CGFloat = switch layout.horizontal {
        case .left: area.minX
        case .center: area.midX - actualSize.width / 2
        case .right: area.maxX - actualSize.width
        }
        let y: CGFloat = switch layout.vertical {
        case .top: area.minY
        case .center: area.midY - actualSize.height / 2
        case .bottom: area.maxY - actualSize.height
        }
        return CGPoint(x: max(area.minX, min(x, area.maxX - actualSize.width)),
                       y: max(area.minY, min(y, area.maxY - actualSize.height)))
    }

    static func constrainedOrigin(target: CGRect, actualSize: CGSize, visible: CGRect) -> CGPoint {
        let rightAnchored = abs(target.maxX - visible.maxX) <= 1
        let bottomAnchored = abs(target.maxY - visible.maxY) <= 1
        let x = rightAnchored ? visible.maxX - actualSize.width : target.minX
        let y = bottomAnchored ? visible.maxY - actualSize.height : target.minY
        return CGPoint(x: max(visible.minX, min(x, visible.maxX - actualSize.width)),
                       y: max(visible.minY, min(y, visible.maxY - actualSize.height)))
    }
}

/// One captured-window operation, regardless of how its layout was authored.
enum NativeWindowRequest: Equatable, Sendable {
    case command(ExtensionWindowCommand), layout(ExtensionWindowLayout)
    var command: ExtensionWindowCommand? { if case .command(let value) = self { value } else { nil } }
    var isFullScreenTransition: Bool { command?.isFullScreenTransition == true }
}

extension ExtensionWindowCommand {
    var layout: ExtensionWindowLayout? {
        switch self {
        case .leftThird: .init(width: 1 / 3, horizontal: .left)
        case .leftHalf: .init(width: 0.5, horizontal: .left)
        case .leftTwoThirds: .init(width: 2 / 3, horizontal: .left)
        case .rightThird: .init(width: 1 / 3, horizontal: .right)
        case .rightHalf: .init(width: 0.5, horizontal: .right)
        case .rightTwoThirds: .init(width: 2 / 3, horizontal: .right)
        case .topHalf: .init(width: 1, height: 0.5, horizontal: .center, vertical: .top)
        case .bottomHalf: .init(width: 1, height: 0.5, horizontal: .center, vertical: .bottom)
        case .topLeftQuarter: .init(width: 0.5, height: 0.5, horizontal: .left, vertical: .top)
        case .topRightQuarter: .init(width: 0.5, height: 0.5, horizontal: .right, vertical: .top)
        case .bottomLeftQuarter: .init(width: 0.5, height: 0.5, horizontal: .left, vertical: .bottom)
        case .bottomRightQuarter: .init(width: 0.5, height: 0.5, horizontal: .right, vertical: .bottom)
        case .centerThird: .init(width: 1 / 3, horizontal: .center)
        case .centerHalf: .init(width: 0.5, horizontal: .center)
        case .fillScreen: .init(width: 1, horizontal: .center)
        case .center, .restore, .enterFullScreen, .exitFullScreen: nil
        }
    }
}
