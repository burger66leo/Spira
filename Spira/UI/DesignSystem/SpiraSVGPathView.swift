import SwiftUI
import SpiraExtensionKit

/// Native conversion only: admission, reflection and arc normalization belong to the SDK.
struct SpiraSVGGeometry {
    private let viewBox: SVGViewBox
    let paths: [(CGPath, SVGFillRule)]

    init(_ icon: ExtensionSVGIcon) {
        viewBox = icon.viewBox
        paths = icon.paths.map { item in
            let path = CGMutablePath()
            for command in item.commands {
                switch command {
                case .move(let p): path.move(to: CGPoint(x: p.x, y: p.y))
                case .line(let p): path.addLine(to: CGPoint(x: p.x, y: p.y))
                case .quadratic(let c, let p): path.addQuadCurve(to: CGPoint(x: p.x, y: p.y), control: CGPoint(x: c.x, y: c.y))
                case .cubic(let a, let b, let p):
                    path.addCurve(to: CGPoint(x: p.x, y: p.y), control1: CGPoint(x: a.x, y: a.y), control2: CGPoint(x: b.x, y: b.y))
                case .close: path.closeSubpath()
                }
            }
            return (path.copy()!, item.fillRule)
        }
    }

    /// Keep fills in SwiftUI's display list so opacity/glass compositing retains the glyph.
    func draw(in context: inout GraphicsContext, viewport: CGRect, foreground: Color) {
        guard viewport.width > 0, viewport.height > 0 else { return }
        let side = min(viewport.width, viewport.height)
        let fitted = CGRect(x: viewport.midX - side / 2, y: viewport.midY - side / 2, width: side, height: side)
        context.clip(to: Path(fitted))
        context.translateBy(x: fitted.minX, y: fitted.minY)
        context.scaleBy(x: side / viewBox.side, y: side / viewBox.side)
        context.translateBy(x: -viewBox.minX, y: -viewBox.minY)
        for (path, rule) in paths {
            context.fill(Path(path), with: .color(foreground), style: FillStyle(eoFill: rule == .evenodd))
        }
    }

    /// The caller supplies a downward-Y context (as SwiftUI Canvas does).
    /// Clip here even when the parent permits overflow: artwork never owns layout.
    func draw(in context: CGContext, viewport: CGRect, foreground: CGColor) {
        guard viewport.width > 0, viewport.height > 0 else { return }
        let side = min(viewport.width, viewport.height)
        let fitted = CGRect(x: viewport.midX - side / 2, y: viewport.midY - side / 2, width: side, height: side)
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: fitted)
        context.translateBy(x: fitted.minX, y: fitted.minY)
        context.scaleBy(x: side / viewBox.side, y: side / viewBox.side)
        context.translateBy(x: -viewBox.minX, y: -viewBox.minY)
        context.setFillColor(foreground)
        for (path, rule) in paths {
            context.addPath(path)
            context.drawPath(using: rule == .evenodd ? .eoFill : .fill)
        }
    }
}

struct SpiraSVGPathView: View {
    private let geometry: SpiraSVGGeometry
    let size: CGFloat
    let foreground: Color

    init(_ icon: ExtensionSVGIcon, size: CGFloat, foreground: Color) {
        geometry = SpiraSVGGeometry(icon); self.size = size; self.foreground = foreground
    }
    init(geometry: SpiraSVGGeometry, size: CGFloat, foreground: Color) {
        self.geometry = geometry; self.size = size; self.foreground = foreground
    }
    var body: some View {
        Canvas { context, dimensions in
            geometry.draw(in: &context, viewport: CGRect(origin: .zero, size: dimensions), foreground: foreground)
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
