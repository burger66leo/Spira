import Foundation
import XCTest
import SpiraExtensionKit

final class AuthorInputBoundaryTests: XCTestCase {
    func testSemanticPayloadRoundTripsWithoutPhysicalPreferences() throws {
        let interaction = InteractionDefinition.staged([.init(negativeActionID: "left", positiveActionID: "right")])
        let edge = ExtensionEdgeDefinition(category: "windows", interaction: interaction)
        XCTAssertEqual(try JSONDecoder().decode(ExtensionEdgeDefinition.self, from: JSONEncoder().encode(edge)), edge)
        let volume = ExtensionContinuousControl(actionID: "volume")
        XCTAssertEqual(try JSONDecoder().decode(ExtensionContinuousControl.self, from: JSONEncoder().encode(volume)), volume)
    }
    func testRemovedFieldsRejectWithCurrentTagsAndExactPaths() throws {
        let edge: [String: Any] = ["category": "windows", "interaction": ["mode": "staged", "presentation": "regions", "stages": [["negativeActionID": "left", "positiveActionID": "right"]]]]
        for field in ["defaults", "tuning", "armingSeconds", "hapticEnabled", "freezePointer", "neutralDistance", "regionDepth", "regionSpan", "regionCenter", "fingerCount"] {
            for value: Any in [NSNull(), 0.2, ["armingSeconds": 0.2]] {
                var wire = edge; wire[field] = value
                XCTAssertThrowsError(try JSONDecoder().decode(ExtensionEdgeDefinition.self, from: JSONSerialization.data(withJSONObject: wire))) { error in
                    XCTAssertEqual((error as? ExtensionDiagnostic)?.code, "unknown_field")
                    XCTAssertEqual((error as? ExtensionDiagnostic)?.path, field)
                }
            }
        }
        for value: Any in [0.1, 2, NSNull(), "0.55"] {
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionStage.self, from: JSONSerialization.data(withJSONObject: ["negativeActionID": "left", "positiveActionID": "right", "threshold": value])))
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionContinuousControl.self, from: JSONSerialization.data(withJSONObject: ["actionID": "volume", "fullRangeDistance": value])))
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionShuttleControl.self, from: JSONSerialization.data(withJSONObject: ["reverseActionID": "j", "stopActionID": "k", "forwardActionID": "l", "fullRangeDistance": value])))
        }
    }
    func testLocalParameterBoundsRemainStrict() {
        for (id, range) in [(GestureParameterID.armingSeconds, GestureParameterRegistry.armingRange), (.neutralDistance, GestureParameterRegistry.continuousNeutralRange), (.speed, GestureParameterRegistry.speedRange)] {
            for value in [range.lowerBound, range.upperBound] {
                XCTAssertTrue(GestureParameterRegistry.validate(.init(values: [id: .number(value)]), mode: "continuous").isEmpty)
            }
            for value in [range.lowerBound - 0.001, range.upperBound + 0.001, .nan, .infinity, -.infinity] {
                XCTAssertEqual(GestureParameterRegistry.validate(.init(values: [id: .number(value)]), mode: "continuous").first?.path, "/parameters/" + id.rawValue)
            }
        }
    }
}
