import XCTest
import simd

final class TrackpadMotionGeometryTests: XCTestCase {
    func testCameraFitContainsTheWholeAssetAcrossWindowSizesAndPointerPoses() throws {
        let pivot = TrackpadSurfaceCalibration.magicTrackpad.center
        let points = TrackpadCameraFit.corners(minimum: [-0.082, 0, -0.059], maximum: [0.082, 0.012, 0.059])
        let tuning = TrackpadPresentationTuning.standard
        for size in [CGSize(width: 560, height: 400), CGSize(width: 700, height: 500), CGSize(width: 980, height: 700)] {
            let distance = try XCTUnwrap(TrackpadCameraFit.distance(points: points, pivot: pivot, tuning: tuning))
            let tangent = tan(TrackpadPresentationTuning.fieldOfViewDegrees * .pi / 360)
            for x in -10...10 {
                for y in -10...10 {
                    let rotation = simd_quatf(angle: tuning.yaw, axis: [0, 1, 0])
                        * simd_quatf(angle: tuning.roll - Float(x) / 10 * TrackpadPresentationTuning.maximumTilt, axis: [0, 0, 1])
                        * simd_quatf(angle: tuning.pitch + Float(y) / 10 * TrackpadPresentationTuning.maximumTilt, axis: [1, 0, 0])
                    for point in points {
                        let relative = rotation.act(point - pivot) + SIMD3(Float(x) / 10 * TrackpadPresentationTuning.maximumTranslation, 0, 0)
                        let depth = distance - simd_dot(relative, TrackpadCameraFit.cameraDirection)
                        let px = abs(relative.x / (depth * tangent)) * Float(size.height) / 2
                        let py = abs(simd_dot(relative, TrackpadCameraFit.cameraUp) / (depth * tangent)) * Float(size.height) / 2
                        XCTAssertLessThanOrEqual(px, Float(size.width / 2))
                        XCTAssertLessThanOrEqual(py, Float(size.height / 2))
                    }
                }
            }
        }
    }
    func testSwiftUICanvasGrowsWithWindowAndFitsTallOrWideLayouts() {
        let minimum = TrackpadCanvasLayout.size(in: CGSize(width: 624, height: 600))
        let larger = TrackpadCanvasLayout.size(in: CGSize(width: 1020, height: 800))
        XCTAssertGreaterThan(larger.width, minimum.width * 1.5)
        for available in [CGSize(width: 624, height: 900), CGSize(width: 1500, height: 500), .zero] {
            let fitted = TrackpadCanvasLayout.size(in: available)
            XCTAssertLessThanOrEqual(fitted.width, available.width)
            XCTAssertLessThanOrEqual(fitted.height, available.height)
            XCTAssertEqual(fitted.width, fitted.height * TrackpadCanvasLayout.aspectRatio, accuracy: 0.001)
        }
        XCTAssertEqual(TrackpadCanvasLayout.size(in: CGSize(width: CGFloat.nan, height: 700)), .zero)
        XCTAssertNil(TrackpadCameraFit.distance(points: [], pivot: .zero, tuning: .standard))
    }
    func testCalibratedPointsLieOnSlopedGlassAndPreserveDirections() {
        let surface = TrackpadSurfaceCalibration.magicTrackpad
        let center = surface.point(CGPoint(x: 0.5, y: 0.5), lift: 0)
        let top = surface.point(CGPoint(x: 0.5, y: 1), lift: 0)
        let bottom = surface.point(CGPoint(x: 0.5, y: 0), lift: 0)
        XCTAssertLessThan(top.z, bottom.z)
        XCTAssertGreaterThan(top.y, bottom.y)
        XCTAssertEqual(center.y, 0.006584628, accuracy: 0.000001)
        for u in [0.0, 0.5, 1.0] {
            for v in [0.0, 0.5, 1.0] {
                let p = surface.point(CGPoint(x: u, y: v), lift: 0)
                XCTAssertEqual(simd_dot(p - center, surface.normal), 0, accuracy: 0.000001)
            }
        }
        XCTAssertGreaterThan(surface.point(CGPoint(x: 1, y: 0.5)).x, center.x)
    }
    func testCorrectedAssetPlaneMatchesAnnotationsAndThickEdgeFacesTop() {
        let rotation = simd_quatf(angle: TrackpadSurfaceCalibration.assetYawCorrection, axis: [0, 1, 0])
        // Measured vertices on the exported glass face, after USD's Z-up -> Y-up conversion.
        let thickEdge = rotation.act(SIMD3<Float>(0, 0.0093900915, 0.0486141108))
        let thinEdge = rotation.act(SIMD3<Float>(0, 0.0037791645, -0.0486141108))
        XCTAssertLessThan(thickEdge.z, thinEdge.z)
        XCTAssertGreaterThan(thickEdge.y, thinEdge.y)
        let surface = TrackpadSurfaceCalibration.magicTrackpad
        for point in [thickEdge, thinEdge] {
            XCTAssertEqual(simd_dot(point - surface.center, surface.normal), 0, accuracy: 0.000001)
        }
    }
    func testButtonExpansionIsMonotonicAndDoesNotRestartForConfigurationUpdates() {
        var expansion = TrackpadExpansionState()
        expansion.select("left", reduceMotion: false)
        XCTAssertEqual(expansion.progress, 0)
        var previous = 0.0
        for _ in 0..<20 {
            expansion.advance(seconds: 1.0 / 60)
            XCTAssertGreaterThanOrEqual(expansion.progress, previous)
            previous = expansion.progress
            expansion.select("left", reduceMotion: false)
            XCTAssertEqual(expansion.progress, previous)
        }
        XCTAssertEqual(expansion.progress, 1)
        expansion.select("right", reduceMotion: false)
        XCTAssertEqual(expansion.progress, 0)
        expansion.select("right", reduceMotion: true)
        XCTAssertEqual(expansion.progress, 1)
    }
    func testCancellationReversesRevealAndReduceMotionCompletesImmediately() {
        var state = TrackpadExpansionState()
        state.select("top", reduceMotion: false)
        state.advance(seconds: TrackpadExpansionState.duration / 2)
        let partial = state.progress
        state.select(nil, reduceMotion: false)
        XCTAssertEqual(state.progress, partial)
        state.advance(seconds: TrackpadExpansionState.duration / 2)
        XCTAssertLessThan(state.progress, partial)
        state.advance(seconds: TrackpadExpansionState.duration / 2)
        XCTAssertEqual(state.progress, 0)
        state.select("top", reduceMotion: true)
        XCTAssertEqual(state.progress, 1)
        state.select(nil, reduceMotion: true)
        XCTAssertEqual(state.progress, 0)
    }
    func testTuningChangesStaticPoseWithoutStartingMotion() {
        var motion = TrackpadMotionState()
        motion.tuning.pitchDegrees = 22
        motion.tuning.yawDegrees = -18
        motion.tuning.rollDegrees = 7
        motion.tuning.offsetXMillimeters = 4
        XCTAssertEqual(motion.pitch, Float(22) * .pi / 180, accuracy: 0.000001)
        XCTAssertEqual(motion.roll, Float(7) * .pi / 180, accuracy: 0.000001)
        XCTAssertEqual(motion.tuning.offset.x, 0.004, accuracy: 0.000001)
        XCTAssertEqual(motion.current, .zero)
        XCTAssertEqual(motion.target, .zero)
    }
    func testReleasePreservesVelocityAndReturnsWithoutRepeatedOvershoot() {
        var motion = TrackpadMotionState()
        motion.point(CGPoint(x: 0.8, y: -0.6), reduceMotion: false)
        for _ in 0..<6 { motion.advance(seconds: 1.0 / 60) }
        let position = motion.current, velocity = motion.velocity
        motion.point(nil, reduceMotion: false)
        XCTAssertEqual(motion.current, position)
        XCTAssertEqual(motion.velocity, velocity)
        for _ in 0..<180 {
            motion.advance(seconds: 1.0 / 60)
            XCTAssertGreaterThanOrEqual(motion.current.x, 0)
            XCTAssertLessThanOrEqual(motion.current.y, 0)
            XCTAssertLessThanOrEqual(abs(motion.current.x), 1)
        }
        XCTAssertEqual(motion.current, .zero)
        XCTAssertEqual(motion.velocity, .zero)
    }
    func testSpringTrajectoryIsConsistentAtThirtySixtyAndOneTwentyFPS() {
        func trajectory(_ fps: Int) -> TrackpadMotionState {
            var motion = TrackpadMotionState()
            motion.point(CGPoint(x: 0.7, y: -0.5), reduceMotion: false)
            for _ in 0..<(fps / 5) { motion.advance(seconds: 1 / Double(fps)) }
            motion.point(nil, reduceMotion: false)
            for _ in 0..<(fps / 5) { motion.advance(seconds: 1 / Double(fps)) }
            return motion
        }
        let reference = trajectory(60)
        for fps in [30, 120] {
            let result = trajectory(fps)
            XCTAssertEqual(result.current.x, reference.current.x, accuracy: 0.00001)
            XCTAssertEqual(result.current.y, reference.current.y, accuracy: 0.00001)
            XCTAssertEqual(result.velocity.x, reference.velocity.x, accuracy: 0.0001)
        }
    }
    func testMotionClampsSettlesAndReduceMotionResetsImmediately() {
        var motion = TrackpadMotionState()
        motion.point(CGPoint(x: 8, y: -9), reduceMotion: false)
        XCTAssertEqual(motion.target, SIMD2<Float>(1, -1))
        for _ in 0..<200 { motion.advance(seconds: 1.0 / 60) }
        XCTAssertEqual(motion.current, motion.target)
        XCTAssertLessThanOrEqual(abs(motion.pitch - TrackpadPresentationTuning.standard.pitch), TrackpadPresentationTuning.maximumTilt + 0.000001)
        XCTAssertLessThanOrEqual(abs(motion.translation.x), TrackpadPresentationTuning.maximumTranslation)
        motion.point(nil, reduceMotion: false)
        for _ in 0..<200 { motion.advance(seconds: 1.0 / 60) }
        XCTAssertEqual(motion.current, .zero)
        motion.point(CGPoint(x: 1, y: 1), reduceMotion: true)
        XCTAssertEqual(motion.current, .zero)
        XCTAssertEqual(motion.target, .zero)
        XCTAssertFalse(motion.advance(seconds: -1))
    }
}
