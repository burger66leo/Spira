import Foundation
import simd

struct TrackpadPresentationTuning: Equatable {
    var pitchDegrees = -20.0
    var yawDegrees = 0.0
    var rollDegrees = -20.0
    var offsetXMillimeters = 0.0
    var offsetYMillimeters = 0.0
    var offsetZMillimeters = 0.0
    /// Decorative gap inside the measured glass rim; saved gesture coordinates are unchanged.
    var edgeInsetMillimeters = 0.5
    static let fieldOfViewDegrees: Float = 22
    static let standard = TrackpadPresentationTuning()
    static let maximumTilt: Float = 8 * .pi / 180
    static let maximumTranslation: Float = 0.0045
    static let dragFrequency: Float = 26
    static let returnFrequency: Float = 12
    var pitch: Float { Float(pitchDegrees) * .pi / 180 }
    var yaw: Float { Float(yawDegrees) * .pi / 180 }
    var roll: Float { Float(rollDegrees) * .pi / 180 }
    var offset: SIMD3<Float> {
        SIMD3(Float(offsetXMillimeters), Float(offsetYMillimeters), Float(offsetZMillimeters)) / 1000
    }
}

/// One fixed camera framing contains the asset and pointer motion at the UI stage aspect ratio.
/// Screen-space annotations retain their own metrics; they are never scaled with the model.
enum TrackpadCameraFit {
    static let cameraDirection = simd_normalize(SIMD3<Float>(0, 1, 0.015))
    static let cameraUp = simd_normalize(SIMD3<Float>(0, -0.015, 1))

    static func corners(minimum: SIMD3<Float>, maximum: SIMD3<Float>) -> [SIMD3<Float>] {
        [minimum.x, maximum.x].flatMap { x in
            [minimum.y, maximum.y].flatMap { y in
                [minimum.z, maximum.z].map { SIMD3(x, y, $0) }
            }
        }
    }

    static func distance(points: [SIMD3<Float>], pivot: SIMD3<Float>, tuning: TrackpadPresentationTuning) -> Float? {
        guard !points.isEmpty, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }),
              tuning.pitch.isFinite, tuning.roll.isFinite, tuning.yaw.isFinite,
              tuning.offset.x.isFinite, tuning.offset.y.isFinite, tuning.offset.z.isFinite else { return nil }
        let tangent = tan(TrackpadPresentationTuning.fieldOfViewDegrees * .pi / 360)
        let vertical = tangent
        let horizontal = tangent * Float(TrackpadCanvasLayout.aspectRatio)
        let radius = points.map { simd_length($0 - pivot) }.max() ?? 0
        // Five samples per axis, plus a rotation-distance bound between samples.
        // Each angle is at most 2° from a sample; the bound covers both rotations.
        let slack = 4 * radius * sin(TrackpadPresentationTuning.maximumTilt / 8)
        var required: Float = 0
        for pitchStep in -2...2 {
            for rollStep in -2...2 {
                let rotation = simd_quatf(angle: tuning.yaw, axis: [0, 1, 0])
                    * simd_quatf(angle: tuning.roll + Float(rollStep) * TrackpadPresentationTuning.maximumTilt / 2, axis: [0, 0, 1])
                    * simd_quatf(angle: tuning.pitch + Float(pitchStep) * TrackpadPresentationTuning.maximumTilt / 2, axis: [1, 0, 0])
                for point in points {
                    let relative = rotation.act(point - pivot) + tuning.offset
                    let width = abs(relative.x) + slack + TrackpadPresentationTuning.maximumTranslation
                    let height = abs(simd_dot(relative, cameraUp)) + slack
                    let depth = simd_dot(relative, cameraDirection) + slack
                    required = max(required, depth + max(width / horizontal, height / vertical))
                }
            }
        }
        return max(0.01, required)
    }
}
