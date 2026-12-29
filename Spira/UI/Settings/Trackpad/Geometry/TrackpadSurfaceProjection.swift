import Foundation
import QuartzCore

/// One projective transform maps a flat SwiftUI surface to the model's four projected corners.
/// Corner order: top-left, top-right, bottom-right, bottom-left, in viewport points.
enum TrackpadSurfaceProjection {
    static func transform(size: CGSize, corners: [CGPoint]) -> CATransform3D? {
        guard corners.count == 4, corners.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return nil }
        let p = corners
        let dx1 = p[1].x - p[2].x, dx2 = p[3].x - p[2].x
        let dy1 = p[1].y - p[2].y, dy2 = p[3].y - p[2].y
        let dx3 = p[0].x - p[1].x + p[2].x - p[3].x
        let dy3 = p[0].y - p[1].y + p[2].y - p[3].y
        let denominator = dx1 * dy2 - dx2 * dy1
        guard denominator.isFinite, abs(denominator) > 0.000001 else { return nil }
        let g = (dx3 * dy2 - dx2 * dy3) / denominator
        let h = (dx1 * dy3 - dx3 * dy1) / denominator
        var matrix = CATransform3DIdentity
        matrix.m11 = (p[1].x - p[0].x + g * p[1].x) / size.width
        matrix.m21 = (p[3].x - p[0].x + h * p[3].x) / size.height
        matrix.m41 = p[0].x
        matrix.m12 = (p[1].y - p[0].y + g * p[1].y) / size.width
        matrix.m22 = (p[3].y - p[0].y + h * p[3].y) / size.height
        matrix.m42 = p[0].y
        matrix.m14 = g / size.width
        matrix.m24 = h / size.height
        return matrix
    }
}
