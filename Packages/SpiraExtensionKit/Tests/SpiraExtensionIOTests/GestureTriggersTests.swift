import SpiraExtensionIO
import XCTest
@testable import SpiraExtensionKit

final class GestureTriggersTests: XCTestCase {
    func testDefaultsAndWholeEdgeRoundTrip() throws {
        let defaults = try JSONDecoder().decode(GestureTriggerConfiguration.self, from: Data("{}".utf8))
        XCTAssertEqual(defaults, .init())
        XCTAssertTrue(defaults.diagnostics().isEmpty)
        let edge = GestureTriggerConfiguration(coverage: .wholeEdge, reference: .contact)
        XCTAssertEqual(try JSONDecoder().decode(GestureTriggerConfiguration.self, from: JSONEncoder().encode(edge)), edge)
        XCTAssertTrue(edge.diagnostics().isEmpty)
        XCTAssertFalse(GestureTriggerConfiguration(coverage: .wholeEdge).diagnostics().isEmpty)
    }
    func testTapTargetAndZoneValidation() {
        XCTAssertFalse(GestureTriggerConfiguration(activation: .tap).diagnostics().isEmpty)
        XCTAssertTrue(GestureTriggerConfiguration(activation: .tap, tapActionID: "builtin.volume").diagnostics().isEmpty)
        let zones = [GestureTriggerZone(id: "low", lower: 0, upper: 0.5, actionID: "one"),
                     GestureTriggerZone(id: "high", lower: 0.5, upper: 1, actionID: "two")]
        XCTAssertTrue(GestureTriggerConfiguration(coverage: .wholeEdge, activation: .tap, tapZones: zones).diagnostics().isEmpty)
        XCTAssertFalse(GestureTriggerConfiguration(activation: .tap, tapActionID: "one", tapZones: zones).diagnostics().isEmpty)
        var overlapping = zones; overlapping[1].lower = 0.4
        XCTAssertFalse(GestureTriggerConfiguration(activation: .tap, tapZones: overlapping).diagnostics().isEmpty)
        var duplicate = zones; duplicate[1].id = "low"
        XCTAssertFalse(GestureTriggerConfiguration(activation: .tap, tapZones: duplicate).diagnostics().isEmpty)
        var reversed = zones; reversed[0].lower = 0.6
        XCTAssertFalse(GestureTriggerConfiguration(activation: .tap, tapZones: reversed).diagnostics().isEmpty)
        XCTAssertFalse(GestureTriggerConfiguration(reference: .contact, activation: .tap, tapZones: zones).diagnostics().isEmpty)
    }
    func testNumericLimitsAndStrictDecode() {
        for value in [Double.nan, .infinity, 0, 0.41] {
            XCTAssertFalse(GestureTriggerConfiguration(cornerInset: value).diagnostics().isEmpty)
        }
        for json in ["{\"typo\":true}", "{\"coverage\":null}", "{\"tapZones\":null}", "{\"tapActionID\":null}",
                     "{\"tapZones\":[{\"id\":\"one\",\"lower\":0,\"upper\":1,\"actionID\":\"one\",\"extra\":1}]}"] {
            XCTAssertThrowsError(try JSONDecoder().decode(GestureTriggerConfiguration.self, from: Data(json.utf8)))
        }
    }
    func testTargetAndGeometryContract() throws {
        let trigger = GestureTriggerConfiguration(coverage: .wholeEdge, reference: .contact)
        let target = GestureControlTarget(profileID: "default", edge: "left", trigger: trigger)
        XCTAssertEqual(try JSONDecoder().decode(GestureControlTarget.self, from: JSONEncoder().encode(target)).trigger, trigger)
        XCTAssertThrowsError(try JSONDecoder().decode(GestureControlTarget.self, from: Data("{\"profileID\":\"default\",\"edge\":\"left\",\"trigger\":null}".utf8)))
        let geometry = GestureTriggerGeometryDescription(x: 0, y: 0.12, width: 0.08, height: 0.76, reference: .contact,
                                                        originX: 0, originY: 0.5, dynamicOrigin: true, excludedCornerFraction: 0.12)
        let decoded = try JSONDecoder().decode(GestureTriggerGeometryDescription.self, from: JSONEncoder().encode(geometry))
        XCTAssertTrue(decoded.dynamicOrigin)
        XCTAssertEqual(decoded.excludedCornerFraction, 0.12)
        XCTAssertNotNil(GestureTriggerConfiguration.schema["properties"])
    }
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }
    func testCurrentPackageExamplesAndEarlierVersionGates() throws {
        XCTAssertThrowsError(try ExtensionPackageLoader.load(from: root.appendingPathComponent("Extensions/Examples/edge-triggers")))
    }

    func testCurrentAuthorTriggerSchemaMatchesDiscovery() throws {
        let document = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("Schemas/extension-gesture.schema.json"))) as? [String: Any])
        let definitions = try XCTUnwrap(document["$defs"] as? [String: Any])
        XCTAssertNil(definitions["triggerConfiguration"])
        let properties = try XCTUnwrap(document["properties"] as? [String: Any])
        XCTAssertNil(properties["trigger"])
        XCTAssertNotNil(properties["definition"])
    }

}

extension GestureTriggersTests {
    func testTapRecommendationCannotRequireHoldBeyondMaximumDuration() throws {
        let folder = root.appendingPathComponent("Extensions/Examples/edge-triggers")
        var metadata = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("manifest.json"))) as? [String: Any])
        metadata["formatVersion"] = 17; metadata["apiVersion"] = 17
        metadata["scope"] = ["kind": "universal"]
        metadata["guide"] = ["en": "Try the supported edge gestures."]
        let manifest = try JSONDecoder().decode(ExtensionManifest.self, from: JSONSerialization.data(withJSONObject: metadata))
        for path in manifest.gestures {
            let bytes = try Data(contentsOf: folder.appendingPathComponent(path))
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            if (object["definition"] as? [String: Any])?["trigger"] != nil {
                XCTAssertThrowsError(try JSONDecoder().decode(ExtensionGesture.self, from: bytes))
            }
        }
    }
}

private extension ExtensionGesture {
    var edge: ExtensionEdgeDefinition {
        get { guard case .edge(let edge) = definition else { preconditionFailure("Expected Edge fixture") }; return edge }
        set { definition = .edge(newValue) }
    }
}
