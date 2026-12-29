import AppKit
import SwiftUI

/// One native marker owns interrupted spring motion, size and alpha together.
struct GestureStageMarker: NSViewRepresentable {
    let position: CGPoint
    let selected: Bool
    let waiting: Bool
    let reduceMotion: Bool
    let response: Double
    let damping: Double

    func makeNSView(context: Context) -> GestureStageMarkerHost { GestureStageMarkerHost() }
    func updateNSView(_ view: GestureStageMarkerHost, context: Context) {
        view.update(position: position, selected: selected, waiting: waiting,
                    reduceMotion: reduceMotion, response: response, damping: damping)
    }
}

final class GestureStageMarkerHost: NSView {
    private let marker = CALayer()
    private var placed = false
    private var railSize = CGSize.zero
    private var lastWaiting: Bool?
    private var lastSelected: Bool?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.isGeometryFlipped = true
        marker.borderWidth = 1
        layer?.addSublayer(marker)
    }
    required init?(coder: NSCoder) { nil }

    func update(position: CGPoint, selected: Bool, waiting: Bool, reduceMotion: Bool, response: Double, damping: Double) {
        let diameter: CGFloat = selected ? TrackRailGeometry.stageSlotSize : TrackRailGeometry.neutralMarkerSize
        let targetBounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        let oldPosition = marker.presentation()?.position ?? marker.position
        let oldBounds = marker.presentation()?.bounds ?? marker.bounds
        let oldRadius = marker.presentation()?.cornerRadius ?? marker.cornerRadius
        let oldFill = marker.presentation()?.backgroundColor ?? marker.backgroundColor
        let oldBorder = marker.presentation()?.borderColor ?? marker.borderColor
        let recoloring = lastWaiting != waiting || lastSelected != selected
        let moving = marker.position != position
        let resizing = marker.bounds != targetBounds
        let animate = placed && railSize == bounds.size && !reduceMotion
        if reduceMotion { marker.removeAllAnimations() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        marker.position = position
        marker.bounds = targetBounds
        marker.cornerRadius = diameter / 2
        marker.borderWidth = selected ? 1 : 0
        marker.backgroundColor = NSColor.white.withAlphaComponent(selected ? (waiting ? 0.06 : 0.10) : 0.28).cgColor
        marker.borderColor = NSColor.white.withAlphaComponent(selected ? (waiting ? 0.10 : 0.18) : 0.12).cgColor
        CATransaction.commit()
        if animate {
            if recoloring {
                fade("backgroundColor", from: oldFill, to: marker.backgroundColor)
                fade("borderColor", from: oldBorder, to: marker.borderColor)
            }
            if moving { spring("position", from: NSValue(point: oldPosition), to: NSValue(point: position), response: response, damping: damping) }
            if resizing {
                spring("bounds", from: NSValue(rect: oldBounds), to: NSValue(rect: targetBounds), response: response, damping: damping)
                spring("cornerRadius", from: oldRadius, to: diameter / 2, response: response, damping: damping)
            }
        } else if moving || resizing { marker.removeAllAnimations() }
        placed = true; railSize = bounds.size
        lastWaiting = waiting; lastSelected = selected
    }

    private func fade(_ key: String, from: CGColor?, to: CGColor?) {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = from; animation.toValue = to
        animation.duration = 0.16
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        marker.add(animation, forKey: key)
    }

    private func spring(_ key: String, from: Any, to: Any, response: Double, damping: Double) {
        let animation = CASpringAnimation(keyPath: key)
        let frequency = 2 * Double.pi / max(0.12, response)
        animation.mass = 1
        animation.stiffness = frequency * frequency
        animation.damping = 2 * max(0.5, damping) * frequency
        animation.fromValue = from; animation.toValue = to
        animation.duration = animation.settlingDuration
        marker.add(animation, forKey: key)
    }
}
