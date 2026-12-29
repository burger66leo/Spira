import AppKit

/// Shared mask construction for native blur, embedded material and dimming.
enum FeedbackFocusMaskRenderer {
    static func make(_ specification: FeedbackFocusMask, strength: Double = 1) -> CALayer {
        switch specification {
        case .none: return CALayer()
        case let .roundedRectangle(rect, radius, fade):
            return FocusMaskLayer(protectedRect: rect, cornerRadius: radius, fade: fade, strength: strength)
        }
    }

    static func image(mask: FeedbackFocusMask, size: CGSize, strength: Double) -> CGImage? {
        let scale = min(1, 1024 / max(1, size.width, size.height))
        let width = max(1, Int(ceil(size.width * scale))), height = max(1, Int(ceil(size.height * scale)))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let layer = make(mask, strength: strength)
        layer.contentsScale = scale
        context.scaleBy(x: scale, y: scale)
        layer.frame = CGRect(origin: .zero, size: size)
        layer.displayIfNeeded()
        layer.render(in: context)
        return context.makeImage()
    }

}

/// Draw nested rounded contours from transparent exterior to opaque protected core.
/// Copy blending avoids seams or accumulated alpha between adjacent contours.
private final class FocusMaskLayer: CALayer {
    private let protectedRect: CGRect
    private let protectedCornerRadius: CGFloat
    private let fade: CGFloat
    private let strength: Double

    init(protectedRect: CGRect, cornerRadius: CGFloat, fade: CGFloat, strength: Double) {
        self.protectedRect = protectedRect
        self.protectedCornerRadius = cornerRadius
        self.fade = fade
        self.strength = strength
        super.init()
        contentsScale = 2
        needsDisplayOnBoundsChange = true
        setNeedsDisplay()
    }
    override init(layer: Any) {
        let source = layer as! FocusMaskLayer
        protectedRect = source.protectedRect
        protectedCornerRadius = source.protectedCornerRadius
        fade = source.fade
        strength = source.strength
        super.init(layer: layer)
    }
    required init?(coder: NSCoder) { nil }

    override func draw(in context: CGContext) {
        context.clear(bounds)
        context.setBlendMode(.copy)
        for step in stride(from: 64, through: 0, by: -1) {
            let fraction = CGFloat(step) / 64
            let distance = fade * fraction
            let alpha = strength * pow(1 - fraction * fraction * (3 - 2 * fraction), 1.4)
            let rect = protectedRect.insetBy(dx: -distance, dy: -distance)
            context.setFillColor(CGColor(gray: 1, alpha: alpha))
            context.addPath(CGPath(roundedRect: rect, cornerWidth: protectedCornerRadius + distance,
                                   cornerHeight: protectedCornerRadius + distance, transform: nil))
            context.fillPath()
        }
    }
}
