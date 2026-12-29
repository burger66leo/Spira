import Foundation
import simd

extension TrackpadSurfaceCalibration {
    func normalizedPoint(_ point: SIMD3<Float>) -> CGPoint? {
        let delta = point - center
        let u = 0.5 + simd_dot(delta, right) / width
        let v = 0.5 + simd_dot(delta, up) / depth
        guard u.isFinite, v.isFinite, (0...1).contains(u), (0...1).contains(v) else { return nil }
        return CGPoint(x: Double(u), y: Double(v))
    }
}
