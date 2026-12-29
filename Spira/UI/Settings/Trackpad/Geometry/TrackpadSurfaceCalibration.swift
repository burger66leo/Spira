import Foundation
import simd

/// Measured coplanar glass boundary, excluding the chassis and bevel.
/// Runtime imports USD +Z as +Y and USD +Y as -Z. Then rotate the asset 180°
/// around Y so the thicker rear edge faces the diagram's top; annotations use this corrected basis.
struct TrackpadSurfaceCalibration {
    var center: SIMD3<Float>
    var right: SIMD3<Float>
    var up: SIMD3<Float>
    var normal: SIMD3<Float>
    var width: Float
    var depth: Float

    static let glassCornerRadius: Double = 0.00865

    static let assetYawCorrection: Float = .pi

    static let magicTrackpad = TrackpadSurfaceCalibration(
        center: [0, 0.006584628, 0], right: [1, 0, 0],
        up: [0, 0.05761298, -0.998339], normal: [0, 0.998339, 0.05761298],
        width: 0.1596654, depth: 0.11475657)

    func point(_ point: CGPoint, lift: Float = 0.00025) -> SIMD3<Float> {
        center + right * (Float(point.x) - 0.5) * width
            + up * (Float(point.y) - 0.5) * depth + normal * lift
    }

}
