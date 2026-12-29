import XCTest

final class RingSessionTests: XCTestCase {
    private var fiveActionDial: ResolvedDial {
        var config = SpiraConfiguration.demo
        let ids = ["default.finder", "default.terminal", "default.screenshot", "window.leftThird", "window.leftHalf"]
        let actions = ids.compactMap { id in config.actions.first { $0.id == id } }
        config.profiles[0].storeDial(.init(actionIDs: ids, localActions: actions))
        return config.resolvedDial(for: nil)
    }

    func testSelectedActionUsesConfiguredProfile() {
        let config = SpiraConfiguration.demo
        let session = RingSession(dial: config.resolvedDial(for: nil))
        session.update(progress: -0.4, selectedIndex: 1)
        XCTAssertEqual(session.selectedItem?.action.id, "default.terminal")
    }

    func testRemovedActionDoesNotReappear() {
        var config = SpiraConfiguration.demo
        config.profiles[0].fixtureDial { $0.actionIDs = ["default.finder"]; $0 = InteractionOwnership.finish($0) }
        let session = RingSession(dial: config.resolvedDial(for: nil))
        XCTAssertEqual(session.items.count, 1)
        session.update(progress: -1, selectedIndex: 1)
        XCTAssertNil(session.selectedItem)
    }

    func testVisualMovementIsIndependentOfActionCount() {
        let initial = SpiraConfiguration.demo
        let availableActions = fiveActionDial.actions
        XCTAssertEqual(availableActions.count, 5)
        for sensitivity in [RotationSettings.minimumSensitivity, 1, RotationSettings.maximumSensitivity] {
            for degrees in [0.0, 3, 8, 20, 40, 80, -20] {
                var expected: CGPoint?
                for count in 1...5 {
                    var config = initial
                    let actions = Array(availableActions.prefix(count))
                    config.profiles[0].storeDial(.init(actionIDs: actions.map(\.id), localActions: actions))
                    let session = RingSession(dial: config.resolvedDial(for: nil), sensitivity: sensitivity)
                    session.select(progress: -degrees * .pi / 180)
                    let point = BubbleLayout.pointerPoint(forTravel: session.dialTravel, reveal: 1)
                    if let expected {
                        XCTAssertEqual(point.x, expected.x, accuracy: 0.0001)
                        XCTAssertEqual(point.y, expected.y, accuracy: 0.0001)
                    } else { expected = point }
                }
            }
        }
    }

}
