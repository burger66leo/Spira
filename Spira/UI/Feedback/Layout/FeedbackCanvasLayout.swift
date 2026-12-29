import Foundation

/// Mask geometry is independent of the sampler and blur strength.
enum FeedbackFocusMask: Equatable {
    case none
    case roundedRectangle(protectedRect: CGRect, cornerRadius: CGFloat, fade: CGFloat)

    func offsetBy(dx: CGFloat, dy: CGFloat) -> Self {
        switch self {
        case .none: return self
        case let .roundedRectangle(rect, radius, fade):
            return .roundedRectangle(protectedRect: rect.offsetBy(dx: dx, dy: dy), cornerRadius: radius, fade: fade)
        }
    }
}

/// Foreground geometry, full-strength protection and the outer fade have separate bounds.
struct FeedbackCanvasLayout: Equatable {
    let contentSize: CGSize
    let canvasSize: CGSize
    let contentOrigin: CGPoint
    let focusRegion: CGRect?
    let focusMask: FeedbackFocusMask

    static func resolve(component: FeedbackComponentLayout, geometry: FeedbackBackdropGeometry) -> Self {
        let size = component.contentSize
        guard let base = component.focusReference else {
            return .init(contentSize: size, canvasSize: size, contentOrigin: .zero, focusRegion: nil, focusMask: .none)
        }
        let core = base.offsetBy(dx: geometry.offsetX, dy: geometry.offsetY).insetBy(dx: -geometry.horizontalExpansion, dy: -geometry.verticalExpansion)
        let region = core.insetBy(dx: -geometry.feather, dy: -geometry.feather)
        let origin = CGPoint(x: max(0, -region.minX, region.maxX - size.width) + 8,
                             y: max(0, -region.minY, region.maxY - size.height) + 8)
        let localCore = CGRect(x: geometry.feather, y: geometry.feather, width: core.width, height: core.height)
        let mask = FeedbackFocusMask.roundedRectangle(protectedRect: localCore,
            cornerRadius: min(CGFloat(geometry.cornerRadius), min(core.width, core.height) / 2), fade: geometry.feather)
        return .init(contentSize: size,
            canvasSize: CGSize(width: size.width + origin.x * 2, height: size.height + origin.y * 2),
            contentOrigin: origin, focusRegion: region.offsetBy(dx: origin.x, dy: origin.y), focusMask: mask)
    }

    /// Clip only the surrounding field; foreground coordinates remain unchanged on screen.
    func clipped(to clip: CGRect) -> Self {
        let bounds = CGRect(origin: .zero, size: canvasSize)
        let area = bounds.intersection(clip)
        guard !area.isNull, !area.isEmpty else { return self }
        let focus = focusRegion?.intersection(area)
        let validFocus = focus.flatMap { $0.isNull || $0.isEmpty ? nil : $0 }
        let mask = focusMask.offsetBy(dx: (focusRegion?.minX ?? 0) - (validFocus?.minX ?? 0),
                                      dy: (focusRegion?.minY ?? 0) - (validFocus?.minY ?? 0))
        return .init(contentSize: contentSize, canvasSize: area.size,
            contentOrigin: CGPoint(x: contentOrigin.x - area.minX, y: contentOrigin.y - area.minY),
            focusRegion: validFocus?.offsetBy(dx: -area.minX, dy: -area.minY), focusMask: mask)
    }

}
