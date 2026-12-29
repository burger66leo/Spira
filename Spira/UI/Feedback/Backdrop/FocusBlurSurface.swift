import AppKit
import SwiftUI

/// Behind-window Gaussian blur without NSVisualEffectView's material tint.
/// CABackdropLayer and CAFilter are private; this optional surface is isolated
/// from SwiftUI controls and gesture state.
struct FocusBlurSurface: NSViewRepresentable, Animatable {
    var reveal: CGFloat
    var dismissalProgress: CGFloat
    var blurRadius: CGFloat
    /// Nil follows the host bounds; Dial supplies its established focus region.
    var region: CGRect? = nil
    var mask: FeedbackFocusMask = .none
    var strength: Double = 1

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(reveal, dismissalProgress) }
        set {
            reveal = newValue.first
            dismissalProgress = newValue.second
        }
    }

    func makeNSView(context: Context) -> FocusBlurHostView {
        FocusBlurHostView(frame: CGRect(x: 0, y: 0,
            width: max(1, region?.maxX ?? 1), height: max(1, region?.maxY ?? 1)))
    }

    func updateNSView(_ view: FocusBlurHostView, context: Context) {
        view.update(reveal: reveal, dismissalProgress: dismissalProgress,
                    blurRadius: blurRadius, region: region, mask: mask, strength: strength)
    }
}

final class FocusBlurHostView: NSView {
    private var backdrop: CABackdropLayer?
    private var blurFilter: CAFilter?
    private var region: CGRect?
    private var mask: FeedbackFocusMask = .none
    private var strength: Double = 1
    private var appliedRadius: CGFloat?
    private var appliedOpacity: Float?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        guard NSClassFromString("CABackdropLayer") != nil,
              let blur = CAFilter(type: "gaussianBlur") else { return }
        let backdrop = CABackdropLayer()
        backdrop.frame = bounds
        backdrop.windowServerAware = true
        backdrop.allowsSubstituteColor = true
        backdrop.scale = 0.25
        backdrop.bleedAmount = 15
        blur.setValue(true, forKey: "inputNormalizeEdges")
        backdrop.filters = [blur]

        backdrop.mask = FeedbackFocusMaskRenderer.make(.none)
        backdrop.mask?.frame = backdrop.bounds

        layer?.addSublayer(backdrop)
        self.backdrop = backdrop
        blurFilter = blur
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdrop?.frame = region ?? bounds
        backdrop?.mask?.frame = backdrop?.bounds ?? .zero
        CATransaction.commit()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(reveal: CGFloat, dismissalProgress: CGFloat, blurRadius: CGFloat, region: CGRect?, mask: FeedbackFocusMask = .none, strength: Double = 1) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if self.mask != mask || self.strength != strength {
            self.mask = mask
            self.strength = strength
            backdrop?.mask = FeedbackFocusMaskRenderer.make(mask, strength: strength)
            needsLayout = true
        }
        if self.region != region {
            self.region = region
            needsLayout = true
        }
        let radius = min(max(blurRadius, 0), CGFloat(AppPreference.maximumBackgroundBlur))
        if appliedRadius != radius {
            blurFilter?.setValue(Double(radius), forKey: "inputRadius")
            appliedRadius = radius
        }
        let opacity: Float = radius == 0 ? 0 : Float(min(1, max(0, reveal))
            * (1 - min(1, max(0, dismissalProgress))))
        if appliedOpacity != opacity {
            backdrop?.opacity = opacity
            appliedOpacity = opacity
        }
    }
}
