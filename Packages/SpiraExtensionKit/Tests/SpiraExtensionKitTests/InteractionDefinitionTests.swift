import Foundation
import XCTest
@testable import SpiraExtensionKit

final class InteractionDefinitionTests: XCTestCase {
    private var commands: InteractionDefinition {
        .staged([.init(negativeActionID: "a", positiveActionID: "b")])
    }
    func testOneContractRoundTripsAllFourRecipesWithoutHistoricalDiscriminator() throws {
        for definition in [commands, .continuous(.init(actionID: "volume")),
                           .shuttle(.init(reverseActionID: "j", stopActionID: "k", forwardActionID: "l")), .rotary(["a", "b"])] {
            let data = try JSONEncoder().encode(definition)
            XCTAssertEqual(try JSONDecoder().decode(InteractionDefinition.self, from: data), definition)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertNil(json["type"])
            XCTAssertNotNil(json["mode"]); XCTAssertNil(json["behavior"])
            XCTAssertNil(json["execution"]); XCTAssertNotNil(json["presentation"])
        }
        XCTAssertThrowsError(try JSONDecoder().decode(InteractionDefinition.self,
            from: Data(#"{"type":"staged","stages":[]}"#.utf8)))
    }
    func testPresentationDoesNotChangeMappingTimingOrExecution() throws {
        var rail = commands; rail.presentation = .rail
        XCTAssertEqual(rail.operation, commands.operation)
        XCTAssertEqual(rail.mapping, commands.mapping); XCTAssertEqual(rail.update, commands.update)
        XCTAssertEqual(rail.release, commands.release); XCTAssertEqual(rail.execution, commands.execution)
        XCTAssertFalse(rail.behaviorContract().usesStageLayout)
        XCTAssertTrue(commands.behaviorContract().usesStageLayout)
        XCTAssertEqual(rail.behaviorContract().commitPolicy, .releaseSelection)
        let remapped = rail.remappingActions(["a": "local-a"])
        XCTAssertEqual(remapped.presentation, .rail); XCTAssertEqual(remapped.actionIDs, ["local-a", "b"])
        XCTAssertEqual(rail.replacingOperation(.staged([])).presentation, .rail)
    }
    func testInvalidCrossProductAndUnknownFieldsRejectRatherThanDefault() throws {
        let data = try JSONEncoder().encode(commands)
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for (key, value): (String, Any) in [("execution", "scalar"), ("mapping", "rotary"), ("presentation", "ring"),
                                          ("behavior", ["update": "immediate", "release": "stop"]), ("onRelease", "script")] {
            var object = original; object[key] = value
            XCTAssertThrowsError(try JSONDecoder().decode(InteractionDefinition.self, from: JSONSerialization.data(withJSONObject: object)))
        }
    }
    func testSharedSegmentationNeutralBoundariesHysteresisAndDirectReversal() {
        func select(_ value: Double, _ previous: Int = 0) -> Int {
            InteractionSegmentation.selected(displacement: value, previous: previous, neutral: 0.1,
                negativeBoundaries: [0.1, 0.3, 0.5], positiveBoundaries: [0.1, 0.3, 0.5], hysteresis: 0.01)
        }
        XCTAssertEqual(select(0), 0); XCTAssertEqual(select(0.09, 3), 0)
        XCTAssertEqual(select(0.30, 1), 1); XCTAssertEqual(select(0.32, 1), 2)
        XCTAssertEqual(select(0.30, 2), 2); XCTAssertEqual(select(0.28, 2), 1)
        XCTAssertEqual(select(-0.8, 3), -3)
        XCTAssertEqual(select(.nan), 0); XCTAssertEqual(select(.infinity), 0)
        XCTAssertEqual(select(-0.8, Int.min), -3)
    }
    func testSelectionTransitionsDeduplicateAndSkipIntermediateExecution() {
        var state = InteractionSelectionState()
        XCTAssertNil(state.update(0))
        XCTAssertEqual(state.update(1)?.previous, 0)
        let jump = state.update(3)
        XCTAssertEqual(jump?.selected, 3); XCTAssertEqual(jump?.crossed, 2)
        XCTAssertNil(state.update(3))
        XCTAssertEqual(state.update(0)?.selected, 0)
        XCTAssertEqual(state.update(-2)?.previous, 0)
        _ = state.update(Int.min)
        XCTAssertEqual(state.update(Int.max)?.crossed, Int.max)
    }
    func testInvalidSpatialInputsFailClosed() {
        for boundaries in [[Double.nan], [0.3, 0.2], [0.05], []] {
            XCTAssertEqual(InteractionSegmentation.selected(displacement: 0.8, previous: 0, neutral: 0.1,
                negativeBoundaries: boundaries, positiveBoundaries: boundaries, hysteresis: 0.01), 0)
        }
    }
    func testClearedNativeControlsRoundTripWithoutWeakeningSourceValidation() throws {
        for interaction in [
            InteractionDefinition.continuous(.init(actionID: nil)),
            .staged([.init(negativeActionID: "", positiveActionID: "")])
        ] {
            let data = try JSONEncoder().encode(interaction)
            XCTAssertEqual(try JSONDecoder().decode(InteractionDefinition.self, from: data), interaction)
        }
        let raw = Data(#"{"mode":"continuous","presentation":"rail","control":{}}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(InteractionDefinition.self, from: raw), .continuous(.init()))
        XCTAssertThrowsError(try JSONDecoder().decode(InteractionDefinition.self, from:
            Data(#"{"mapping":"continuous","behavior":{"update":"continuous","release":"retainValue"},"execution":"scalar","presentation":"rail","control":{"fullRangeDistance":0.55}}"#.utf8)))
    }

}
