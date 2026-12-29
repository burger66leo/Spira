import Foundation
import XCTest
@testable import SpiraExtensionKit

final class GestureParameterTests: XCTestCase {
    func testTypedPatchRoundTripAndUnknownFieldsFail() throws {
        let patch = GestureParameterPatch(values: [.speed: .number(0.55), .hapticEnabled: .boolean(false)])
        let data = try JSONEncoder().encode(patch)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["speed", "hapticEnabled"])
        XCTAssertEqual(try JSONDecoder().decode(GestureParameterPatch.self, from: data), patch)
        XCTAssertThrowsError(try JSONDecoder().decode(GestureParameterPatch.self, from: Data("{\"unknown\":1}".utf8))) {
            XCTAssertEqual(($0 as? ExtensionDiagnostic)?.code, "unknown_parameter")
        }
    }
    func testRegistryValidatesTypeRangeAndApplicability() {
        let fixtures: [(GestureParameterID, GestureParameterValue, String, String)] = [
            (.speed, .boolean(true), "continuous", "parameter_type_mismatch"),
            (.speed, .number(1), "staged", "parameter_not_applicable"),
            (.speed, .number(0.2), "continuous", "parameter_out_of_range"),
            (.armingSeconds, .number(.nan), "staged", "parameter_out_of_range"),
            (.isEnabled, .number(1), "staged", "parameter_type_mismatch")
        ]
        for (id, value, mode, code) in fixtures {
            let errors = GestureParameterRegistry.validate(.init(values: [id: value]), mode: mode)
            XCTAssertEqual(errors.first?.code, code)
            XCTAssertEqual(errors.first?.path, "/parameters/" + id.rawValue)
        }
        XCTAssertTrue(GestureParameterRegistry.validate(.init(values: [.isEnabled: .boolean(false)]), mode: "staged").isEmpty)
        XCTAssertTrue(GestureParameterRegistry.applicable(to: "continuous").contains { $0.id == .speed })
    }
    func testGeneratedSchemaMatchesDeclaredParametersAndBounds() throws {
        for mode in ["continuous", "staged"] {
            let definitions = GestureParameterRegistry.applicable(to: mode)
            let schema = GestureParameterRegistry.schema(mode: mode)
            let properties = try XCTUnwrap(schema["properties"] as? [String: [String: Any]])
            XCTAssertEqual(Set(properties.keys), Set(definitions.map { $0.id.rawValue }))
            for definition in definitions {
                XCTAssertEqual(properties[definition.id.rawValue]?["minimum"] as? Double, definition.minimum)
                XCTAssertEqual(properties[definition.id.rawValue]?["type"] as? String, definition.type)
            }
            XCTAssertEqual(schema["additionalProperties"] as? Bool, false)
        }
    }
    func testTargetDefaultsPreviewToFalseAndRejectsUndeclaredKeys() throws {
        let target = try JSONDecoder().decode(GestureControlTarget.self, from: Data("{\"profileID\":\"default\",\"edge\":\"bottom\"}".utf8))
        XCTAssertFalse(target.preview)
        XCTAssertThrowsError(try JSONDecoder().decode(GestureControlTarget.self, from: Data("{\"profileID\":\"default\",\"edge\":\"bottom\",\"axis\":\"vertical\"}".utf8)))
    }
}
