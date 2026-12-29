import XCTest
import SpiraExtensionKit

final class WindowGeometryPresentationTests: XCTestCase {
    func testAxisProjectionMatchesFingerDirectionOnEverySurface() {
        XCTAssertEqual(GestureAxis.horizontal.screenDirections, [.negative, .positive])
        XCTAssertEqual(GestureAxis.vertical.screenDirections, [.positive, .negative])
        for axis in GestureAxis.allCases {
            let size = CGSize(width: 432, height: 432)
            let positive = TrackRailGeometry.point(0.8, in: size, axis: axis)
            let negative = TrackRailGeometry.point(0.2, in: size, axis: axis)
            XCTAssertGreaterThan(axis.gestureTranslation(CGSize(width: positive.x - negative.x, height: positive.y - negative.y)), 0)
        }
    }

    func testStageZonesCarryDirectionRatherThanDisplayText() {
        for axis in GestureAxis.allCases {
            // Geometry is pure; no provider executes while producing these zones.
            let binding = GestureBinding(id: "fixture", startRegion: axis == .vertical ? .left : .top,
                fingerCount: 1, triggerSize: .init(depth: 0.08, length: 0.8), axis: axis,
                interaction: .staged([.init(negativeActionID: "negative", positiveActionID: "positive")]), armingSeconds: 0,
                isEnabled: true, hapticEnabled: false, freezePointer: false)
            let selection = TrackpadPresentationSnapshot(gestures: [binding], selection: binding,
                dialActions: [], isDialSelected: false, isDialEnabled: false)
            let geometry = TrackpadSurfaceGeometry(snapshot: selection)
            let directions = geometry.zones.compactMap { zone -> GestureDirection? in
                if case .stage(let direction, _) = zone.title { return direction }
                return nil
            }
            XCTAssertEqual(Set(directions), Set(GestureDirection.allCases))
        }
    }

}
