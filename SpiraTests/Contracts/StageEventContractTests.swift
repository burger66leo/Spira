import XCTest
import SpiraExtensionKit

final class StageEventContractTests: XCTestCase {
    private func binding(actionID: String = "control.volume") -> GestureBinding {
        var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings.first { $0.id == "bottom" }!
        binding.interaction = .staged((0..<3).map { index in
            .init(negativeActionID: "window.leftHalf", positiveActionID: "window.rightHalf")
        }); binding.editingPolicy = .unrestricted
        binding.armingSeconds = 0
        return binding
    }
    private func frame(_ displacement: Double, _ time: Double, lift: Bool = false) -> TouchFrame {
        .init(deviceID: 1, time: time, fingers: [.init(id: 1, x: 0.5 + displacement, y: 0.01, state: lift ? 5 : 4)])
    }
    func testCommandStageEmitsOnlyOnEntryChangeNeutralAndReentry() throws {
        let session = TrackGestureSession(), binding = binding()
        _ = session.process(frame(0, 0), candidates: [.init(binding: binding, actions: SpiraConfiguration.demo.actions)!])
        func transition(_ displacement: Double, _ time: Double, _ expected: Int) {
            guard case .selection? = session.process(frame(displacement, time)) else { return XCTFail("Expected transition") }
            XCTAssertEqual(session.observationSnapshot.signedStage, expected)
        }
        transition(0.13, 0.01, 1)
        for (index, displacement) in [0.14, 0.17, 0.2, 0.2].enumerated() {
            XCTAssertNil(session.process(frame(displacement, 0.02 + Double(index) * 0.01)), "Same stage must not emit operations")
        }
        transition(0.4, 0.06, 3) // A fast jump selects only the destination, not intermediate commands.
        XCTAssertNil(session.process(frame(0.41, 0.07)))
        transition(0.03, 0.08, 0)
        XCTAssertNil(session.process(frame(0.02, 0.09)))
        transition(0.13, 0.10, 1)
        guard case .finished(_, false)? = session.process(frame(0.13, 0.11, lift: true)) else { return XCTFail("Release retains the final target") }
    }
    func testEngineKeepsStageFeedbackCurrentWithoutRepeatingOperations() {
        let binding = binding(), engine = InteractionEngine()
        let dial = ResolvedDial(configuration: .init(actionIDs: []), actions: [], isEnabled: false)
        func process(_ displacement: Double, _ time: Double) -> [InteractionEffect] {
            engine.process(frame(displacement, time),
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [.init(binding: binding, actions: SpiraConfiguration.demo.actions)!], dial: dial) })
        }
        _ = process(0, 0)
        XCTAssertEqual(process(0.13, 0.01).filter { if case .trackPresentation = $0 { return true }; return false }.count, 1)
        for (index, displacement) in [0.15, 0.18, 0.21].enumerated() {
            for effect in process(displacement, 0.02 + Double(index) * 0.01) {
                switch effect { case .begin, .tick, .continuous: XCTFail("No value operation within a command stage"); default: break }
            }
        }
        XCTAssertEqual(engine.observationSnapshot.current?.x, 0.71)
    }

    func testStageBoundaryHysteresisDoesNotRetriggerFromMinorJitter() {
        let binding = binding(), layout = GestureStageLayout(binding: binding)
        let boundary = layout.stages.first { $0.signedIndex == 2 }!.near
        let session = TrackGestureSession()
        _ = session.process(frame(0, 0), candidates: [.init(binding: binding, actions: SpiraConfiguration.demo.actions)!])
        _ = session.process(frame(0.13, 0.01))
        for (index, offset) in [0.001, -0.001, 0.002, -0.002].enumerated() {
            XCTAssertNil(session.process(frame(boundary + offset, 0.02 + Double(index) * 0.01)))
        }
    }

    func testFirstMovementSelectsStageAndReleaseCommitsOnce() {
        let session = TrackGestureSession()
        _ = session.process(frame(0, 0), candidates: [.init(binding: binding(), actions: SpiraConfiguration.demo.actions)!])
        guard case .selection(let action, _)? = session.process(frame(0.4, 0.05)) else {
            return XCTFail("Expected stage selection on the first eligible movement")
        }
        XCTAssertEqual(session.observationSnapshot.signedStage, 3)
        XCTAssertEqual(action?.id, "window.rightHalf")
        XCTAssertNil(session.process(frame(0.4, 0.1)))
        guard case .finished(let committed, false)? = session.process(frame(0.4, 0.15, lift: true)) else {
            return XCTFail("Expected release to commit the selected stage")
        }
        XCTAssertEqual(committed?.id, action?.id)
        XCTAssertNil(session.process(frame(0.4, 0.16, lift: true)))
    }
}
