import AppKit
import SwiftUI

/// The host chooses what is sampled; controls never choose a blur implementation.
struct FeedbackSurface<Content: View>: View {
    let plan: FeedbackPresentationPlan
    var context: FeedbackSampling = .window
    private var layout: FeedbackCanvasLayout { plan.canvas }
    private var radius: Double { plan.backdrop.radius }
    var reveal: CGFloat = 1
    var dismissalProgress: CGFloat = 0
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            if let region = layout.focusRegion, context != .none {
                if context == .window {
                    FocusBlurSurface(reveal: reveal, dismissalProgress: dismissalProgress,
                                     blurRadius: CGFloat(radius), region: region, mask: layout.focusMask, strength: plan.backdrop.strength)
                        .frame(width: layout.canvasSize.width, height: layout.canvasSize.height)
                } else if context == .systemMaterial {
                    EmbeddedFocusBlurSurface(radius: radius, mask: layout.focusMask, strength: plan.backdrop.strength)
                        .frame(width: region.width, height: region.height)
                        .position(x: region.midX, y: region.midY)
                        .opacity(Double(reveal * (1 - dismissalProgress)))
                }
            }
            if let region = layout.focusRegion, context != .none, plan.backdrop.shade > 0 {
                FeedbackFocusShade(mask: layout.focusMask, shade: plan.backdrop.shade, strength: 1)
                    .frame(width: region.width, height: region.height)
                    .position(x: region.midX, y: region.midY)
                    .opacity(Double(reveal * (1 - dismissalProgress)))
                    .allowsHitTesting(false)
            }
            content().frame(width: layout.contentSize.width, height: layout.contentSize.height)
                .position(x: layout.contentOrigin.x + layout.contentSize.width / 2,
                          y: layout.contentOrigin.y + layout.contentSize.height / 2)
        }
        .frame(width: layout.canvasSize.width, height: layout.canvasSize.height)
        .environment(\.colorScheme, FloatingFeedbackStyle.colorScheme)
    }
}

/// Uses the blur's exact mask so the dimming field fades with its focus region.
private struct FeedbackFocusShade: NSViewRepresentable {
    let mask: FeedbackFocusMask
    let shade: Double
    let strength: Double
    func makeNSView(context: Context) -> FeedbackFocusShadeHost {
        let view = FeedbackFocusShadeHost()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.withAlphaComponent(shade).cgColor
        view.layer?.mask = FeedbackFocusMaskRenderer.make(mask, strength: strength)
        view.maskSpecification = mask
        view.strength = strength
        return view
    }
    func updateNSView(_ view: FeedbackFocusShadeHost, context: Context) {
        view.layer?.backgroundColor = NSColor.black.withAlphaComponent(shade).cgColor
        if view.maskSpecification != mask || view.strength != strength {
            view.layer?.mask = FeedbackFocusMaskRenderer.make(mask, strength: strength)
            view.maskSpecification = mask; view.strength = strength
            view.needsLayout = true
        }
    }
}

private final class FeedbackFocusShadeHost: NSView {
    var strength = 1.0
    var maskSpecification: FeedbackFocusMask = .none
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.mask?.frame = bounds
        CATransaction.commit()
    }
}

/// Public AppKit backdrop samples the Canvas scene within its own window.
private struct EmbeddedFocusBlurSurface: NSViewRepresentable {
    let radius: Double
    let mask: FeedbackFocusMask
    let strength: Double
    func makeNSView(context: Context) -> EmbeddedFocusBlurHost {
        let view = EmbeddedFocusBlurHost()
        view.appearance = NSAppearance(named: .darkAqua)
        view.material = .hudWindow
        view.blendingMode = .withinWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.mask = FeedbackFocusMaskRenderer.make(mask, strength: strength)
        view.strength = strength
        view.maskSpecification = mask
        return view
    }
    func updateNSView(_ view: EmbeddedFocusBlurHost, context: Context) {
        view.isHidden = radius <= 0
        if view.maskSpecification != mask || view.strength != strength {
            view.layer?.mask = FeedbackFocusMaskRenderer.make(mask, strength: strength)
            view.strength = strength
            view.maskSpecification = mask
            view.needsLayout = true
        }
    }
}

private final class EmbeddedFocusBlurHost: NSVisualEffectView {
    var strength = 1.0
    var maskSpecification: FeedbackFocusMask = .none
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.mask?.frame = bounds
        CATransaction.commit()
    }
}

/// Views render the measured frames rather than reverse-calculating stack offsets.
extension View {
    func feedbackFrame(_ rect: CGRect) -> some View {
        frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
    }
}
