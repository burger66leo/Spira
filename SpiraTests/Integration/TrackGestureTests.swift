import XCTest

final class TrackGestureTests: XCTestCase {
    private let gestures = SpiraConfiguration.demo.resolvedGestures(for: nil)

    private func deferredContinuousCandidate(_ configuration: ActionConfiguration = .volume) -> ResolvedGesture {
        var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings.first { $0.id == "bottom" }!
        binding.interaction = .continuous(.init(actionID: "fixture.control")); binding.editingPolicy = .unrestricted
        binding.tuning = .init()
        let action = SpiraAction(id: "fixture.control", name: "Control", icon: "speaker", configuration: configuration)
        return .init(binding: binding, actions: [action])!
    }

    private func frame(x: Double, y: Double, time: Double, state: Int32 = 4) -> TouchFrame {
        TouchFrame(deviceID: 1, time: time, fingers: [Finger(id: 1, x: x, y: y, state: state)])
    }

    func testFastTopSwipeCountsAllZonesAndCommitsBoundAction() {
        let recognizer = TrackGestureSession()
        XCTAssertNil(recognizer.process(frame(x: 0.5, y: 0.995, time: 0), candidates: gestures))
        guard case .selection(let action, let crossed)? = recognizer.process(frame(x: 0.08, y: 0.995, time: 0.01)) else {
            return XCTFail("Expected selection")
        }
        XCTAssertEqual(action?.id, "window.leftThird")
        XCTAssertEqual(crossed, 3)
        guard case .finished(let committed, _)? = recognizer.process(frame(x: 0.08, y: 0.995, time: 0.02, state: 5)) else {
            return XCTFail("Expected finish")
        }
        XCTAssertEqual(committed?.id, "window.leftThird")
    }

    func testReturningToNeutralCancelsDiscreteAction() {
        let recognizer = TrackGestureSession()
        _ = recognizer.process(frame(x: 0.5, y: 0.995, time: 0), candidates: gestures)
        _ = recognizer.process(frame(x: 0.65, y: 0.995, time: 0.01))
        guard case .selection(nil, _)? = recognizer.process(frame(x: 0.51, y: 0.995, time: 0.02)) else {
            return XCTFail("Expected neutral")
        }
        guard case .finished(nil, false)? = recognizer.process(frame(x: 0.51, y: 0.995, time: 0.03, state: 5)) else {
            return XCTFail("Expected cancellation")
        }
    }

    func testDeferredRecognizerUsesSyntheticVolumeAction() {
        let recognizer = TrackGestureSession()
        _ = recognizer.process(frame(x: 0.5, y: 0.01, time: 0), candidates: [deferredContinuousCandidate()])
        // Cross the fixed center start band before expecting an active control.
        guard case .continuous(let action, let delta, _)? = recognizer.process(frame(x: 0.62, y: 0.01, time: 0.01)) else {
            return XCTFail("Expected continuous control")
        }
        XCTAssertEqual(action.id, "fixture.control")
        XCTAssertEqual(delta, 0.02, accuracy: 0.001)
        guard case .finished(nil, true)? = recognizer.process(frame(x: 0.62, y: 0.01, time: 0.02, state: 5)) else {
            return XCTFail("Expected continuous commit")
        }
    }

    func testDeferredContinuousFixtureCanBindBrightness() {
        let candidate = deferredContinuousCandidate(.brightness)
        let recognizer = TrackGestureSession()
        _ = recognizer.process(frame(x: 0.5, y: 0.01, time: 0), candidates: [candidate])
        guard case .continuous(let action, _, _)? = recognizer.process(frame(x: 0.62, y: 0.01, time: 0.01)) else {
            return XCTFail("Expected brightness update")
        }
        XCTAssertEqual(action.type, .brightness)
    }

    func testCenterGestureRequiresHold() {
        var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        binding.armingSeconds = 0.18
        binding.configureCustomFixture(stageCount: 2)
        binding.id = "legacy-center"
        binding.startRegion = .center
        binding.triggerSize = .init(depth: 0.4, length: 0.4)
        binding.isEnabled = true
        binding.configureCustomFixture(actionIDs: ["default.finder", "default.chatgpt"], negative: true)
        binding.configureCustomFixture(actionIDs: ["default.finder", "default.chatgpt"], negative: false)
        let candidate = ResolvedGesture(binding: binding, actions: SpiraConfiguration.demo.actions)!
        let recognizer = TrackGestureSession()
        _ = recognizer.process(frame(x: 0.5, y: 0.5, time: 0), candidates: [candidate])
        XCTAssertNil(recognizer.process(frame(x: 0.51, y: 0.5, time: 0.1)))
        XCTAssertNil(recognizer.process(frame(x: 0.51, y: 0.5, time: 0.2)))
        guard case .selection(let action, _)? = recognizer.process(frame(x: 0.63, y: 0.5, time: 0.21)) else {
            return XCTFail("Expected selection after hold")
        }
        XCTAssertEqual(action?.id, "default.finder")
    }

    func testZonesDivideEachDirectionEquallyAndKeepCancelArea() {
        var binding = gestures[0].binding
        XCTAssertEqual(binding.fixedAxisOrigin, 0.5, accuracy: 0.000001)
        for count in 1...3 {
            binding.configureCustomFixture(stageCount: count)
            for negative in [true, false] {
                let boundaries = binding.stageThresholds(negative: negative)
                let end = 0.5
                XCTAssertEqual(boundaries.first!, 0.10, accuracy: 0.0001)
                let edges = boundaries + [end]
                for index in 0..<count {
                    XCTAssertEqual(edges[index + 1] - edges[index], (end - 0.10) / Double(count), accuracy: 0.0001)
                }
            }
        }
    }

    func testEveryZoneCountCanCancelWithoutReturningToExactStart() {
        for count in 1...3 {
            var binding = gestures[0].binding
            binding.configureCustomFixture(stageCount: count)
            binding.configureCustomFixture(actionIDs: Array(repeating: "window.rightHalf", count: count), negative: false)
            let candidate = ResolvedGesture(binding: binding, actions: SpiraConfiguration.demo.actions)!
            let recognizer = TrackGestureSession()
            _ = recognizer.process(frame(x: 0.5, y: 0.995, time: 0), candidates: [candidate])
            guard case .selection(let action, _)? = recognizer.process(frame(x: 0.95, y: 0.995, time: 0.01)) else {
                XCTFail("Expected outer zone for \(count) zones"); continue
            }
            XCTAssertNotNil(action)
            guard case .selection(nil, _)? = recognizer.process(frame(x: 0.59, y: 0.995, time: 0.02)) else {
                XCTFail("Expected broad cancel zone for \(count) zones"); continue
            }
            guard case .finished(nil, false)? = recognizer.process(frame(x: 0.59, y: 0.995, time: 0.03, state: 5)) else {
                XCTFail("Expected cancellation"); continue
            }
        }
    }

    func testTwoFingerContactRoutesToRing() {
        let manager = ContactRouter()
        let pair = TouchFrame(deviceID: 1, time: 0, fingers: [
            Finger(id: 1, x: 0.42, y: 0.5), Finger(id: 2, x: 0.58, y: 0.5)
        ])
        XCTAssertTrue(manager.process(pair, gestures: { gestures }).sendToRing)
    }

    func testDeferredContinuousSensitivityUsesConfiguredTravelDistance() {
        let source = deferredContinuousCandidate()
        var binding = source.binding
        binding.tuning = .init(fullRangeDistance: 0.275)
        let recognizer = TrackGestureSession()
        _ = recognizer.process(frame(x: 0.5, y: 0.01, time: 0),
            candidates: [.init(binding: binding, actions: source.actions)!])
        guard case .continuous(_, let delta, _)? = recognizer.process(frame(x: 0.62, y: 0.01, time: 0.01)) else {
            return XCTFail("Expected continuous update")
        }
        XCTAssertEqual(delta, 0.04, accuracy: 0.001)
    }

    func testIncompleteActionsCannotBeSelectedForExecution() {
        var actions = SpiraConfiguration.demo.actions
        // The first near-to-far region binds the two-thirds action.
        actions[actions.firstIndex { $0.id == "window.rightTwoThirds" }!].name = ""
        let candidate = ResolvedGesture(binding: gestures[0].binding, actions: actions)!
        let recognizer = TrackGestureSession()
        _ = recognizer.process(frame(x: 0.5, y: 0.995, time: 0), candidates: [candidate])
        guard case .selection(nil, _)? = recognizer.process(frame(x: 0.61, y: 0.995, time: 0.01)) else {
            return XCTFail("Incomplete slot must remain empty")
        }
        guard case .finished(nil, false)? = recognizer.process(frame(x: 0.61, y: 0.995, time: 0.02, state: 5)) else {
            return XCTFail("No command may execute on lift")
        }
    }

}
