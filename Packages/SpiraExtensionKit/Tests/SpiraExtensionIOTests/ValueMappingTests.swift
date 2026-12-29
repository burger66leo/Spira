import SpiraExtensionIO
import Foundation
import XCTest
@testable import SpiraExtensionKit

final class ValueMappingTests: XCTestCase {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }
    func testBoundsRoundTripAndDefaultBounds() throws {
        let mapping = ExtensionValueMapping(minimum: 0.2, maximum: 0.6)
        XCTAssertTrue(mapping.diagnostics().isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(ExtensionValueMapping.self, from: JSONEncoder().encode(mapping)), mapping)
        XCTAssertEqual(try JSONDecoder().decode(ExtensionValueMapping.self, from: Data("{}".utf8)), .init())
    }
    func testRetiredMappingAndPolicyFieldsAreRejected() {
        for json in [#"{"mode":"continuous"}"#, #"{"mode":"stepped","stepCount":11}"#,
                     #"{"levels":[0,1]}"#, #"{"stepCount":3}"#, #"{"maximum":null}"#, #"{"extra":1}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionValueMapping.self, from: Data(json.utf8)))
        }
        for json in [#"{"editableFields":["mode"]}"#, #"{"editableFields":["levels"]}"#,
                     #"{"editableFields":[],"constraints":{"allowedModes":["continuous"]}}"#,
                     #"{"editableFields":[],"constraints":{"allowedStepCounts":[3]}}"#,
                     #"{"editableFields":[],"constraints":{"allowsCustomLevels":true}}"#,
                     #"{"editableFields":[],"constraints":null}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionValueMappingPolicy.self, from: Data(json.utf8)))
        }
        for json in [#"{"actionID":"volume","valueMapping":null}"#,
                     #"{"actionID":"volume","valueMappingPolicy":null}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionContinuousControl.self, from: Data(json.utf8)))
        }
    }
    func testInvalidRangesReportFieldPaths() {
        for mapping in [ExtensionValueMapping(minimum: .nan), .init(maximum: .infinity),
                        .init(minimum: 0.7, maximum: 0.3), .init(minimum: 0.5, maximum: 0.5), .init(maximum: 1.1)] {
            XCTAssertFalse(mapping.diagnostics(path: "control.mapping").isEmpty)
            XCTAssertTrue(mapping.diagnostics(path: "control.mapping").allSatisfy { $0.path.hasPrefix("control.mapping.") })
        }
    }
    func testBoundsConstraintsAndLockedRangePreserveNoOps() {
        let original = ExtensionValueMapping(minimum: 0.2, maximum: 0.6)
        let locked = ExtensionValueMappingPolicy(editableFields: [])
        XCTAssertTrue(locked.allowsChanges(from: original, to: original))
        XCTAssertEqual(locked.diagnostics(from: original, to: .init(minimum: 0.1, maximum: 0.6)).map(\.code), ["value_mapping_locked"])
        let bounded = ExtensionValueMappingPolicy(constraints: .init(minimum: 0.1, maximum: 0.8))
        XCTAssertTrue(bounded.allowsChanges(from: original, to: .init(minimum: 0.1, maximum: 0.8)))
        XCTAssertFalse(bounded.allowsChanges(from: original, to: .init(minimum: 0.05, maximum: 0.8)))
        for constraints in [ExtensionValueMappingConstraints(minimum: .nan), .init(minimum: 0.6, maximum: 0.4), .init(minimum: 1), .init(maximum: 0)] {
            XCTAssertFalse(constraints.diagnostics().isEmpty)
        }
    }
    func testDiscoveryContainsOnlyRangeAndRecommendations() throws {
        let mapping = ExtensionValueMapping(minimum: 0.2, maximum: 0.6)
        let preset = ExtensionValueMappingPreset(id: "quiet", title: ["en": "Quiet"], valueMapping: .init(minimum: 0.1, maximum: 0.4))
        let policy = ExtensionValueMappingPolicy(constraints: .init(minimum: 0.1, maximum: 0.8))
        let description = GesturePreferenceRegistry.mapping(mapping, policy: policy, presets: [preset])
        XCTAssertTrue(description.range.canEdit)
        XCTAssertTrue(description.recommendations[0].state.canEdit)
        XCTAssertEqual(GesturePreferenceRegistry.mapping(mapping, policy: .init(editableFields: [])).range.reason, .templateFixed)
        XCTAssertEqual(GesturePreferenceRegistry.mappingState(from: mapping, to: .init(maximum: 0), policy: policy).reason, .invalidValue)
        XCTAssertEqual(GesturePreferenceRegistry.mappingState(from: mapping, to: .init(), policy: policy).reason, .constrained)
        let receipt = GesturePreferenceRegistry.describe(mode: "continuous", values: ["speed": .number(1)], mapping: mapping, policy: policy, calibration: .volume)
        XCTAssertEqual(receipt.version, 3)
        XCTAssertEqual(try JSONDecoder().decode(GesturePreferenceDiscovery.self, from: JSONEncoder().encode(receipt)), receipt)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(description)) as? [String: Any])
        XCTAssertNil(object["modes"]); XCTAssertNil(object["distributions"]); XCTAssertNil(object["levels"])
        var retired = try JSONSerialization.jsonObject(with: JSONEncoder().encode(receipt)) as! [String: Any]
        retired["version"] = 1
        XCTAssertThrowsError(try JSONDecoder().decode(GesturePreferenceDiscovery.self, from: JSONSerialization.data(withJSONObject: retired)))
    }
    func testTuningDiscoveryPreservesActivationAndCalibration() {
        let volume = GestureTuningDescription(calibration: .volume)
        XCTAssertEqual(volume.recommendation(.slow).fullRangeDistance, 2)
        XCTAssertEqual(GestureTuningDescription(calibration: .standard).recommendation(.slow).fullRangeDistance, 1)
        XCTAssertEqual(volume.recommendation(.standard).speed, 1)
        XCTAssertEqual(volume.recommendation(.fast).speed, 2)
        XCTAssertFalse(GestureParameterRegistry.definitions.contains { $0.id.rawValue == "activationDistance" })
        XCTAssertNil(volume.matching(speed: .nan))
        XCTAssertEqual(GesturePreferenceRegistry.parameterState(.speed, value: .number(1), mode: "staged").reason, .notApplicable)
    }
    func testPackageExamplesContainOnlySmoothControlsAndRejectRetiredVersions() throws {
        XCTAssertThrowsError(try ExtensionPackageLoader.load(from: root.appendingPathComponent("Extensions/Examples/value-controls")))
    }
    func testPackageRejectsOrphanMappingPolicyAndInvalidRecommendations() throws {
        let folder = root.appendingPathComponent("Packages/SpiraExtensionKit/Examples/Volume")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("manifest.json"))) as? [String: Any])
        json["formatVersion"] = 17; json["apiVersion"] = 17; json["scope"] = ["kind": "universal"]
        let manifest = try JSONDecoder().decode(ExtensionManifest.self, from: JSONSerialization.data(withJSONObject: json))
        let templates = try manifest.gestures.map { try JSONDecoder().decode(ExtensionGesture.self, from: Data(contentsOf: folder.appendingPathComponent($0))) }
        var package = ExtensionPackage(manifest: manifest, gestures: templates)
        guard case .continuous(var control) = package.gestures[0].edge.interaction.operation else { return XCTFail("Expected continuous control") }
        control.valueMapping = nil
        package.gestures[0].edge.interaction = .continuous(control)
        XCTAssertTrue(ExtensionPackageValidator.validate(package).contains { $0.code == "missing_value_mapping" })
        control.valueMapping = .init(minimum: 0.1, maximum: 0.6)
        control.valueMappingPolicy = .init(editableFields: [.range, .range])
        package.gestures[0].edge.interaction = .continuous(control)
        XCTAssertTrue(ExtensionPackageValidator.validate(package).contains { $0.code == "duplicate_editable_field" })
        let bad = ExtensionValueMappingPreset(id: "quiet", title: ["en": "Quiet"], valueMapping: .init())
        XCTAssertTrue(ExtensionValueMappingValidation.diagnostics(mapping: .init(minimum: 0.1, maximum: 0.6), policy: .init(constraints: .init(minimum: 0.1, maximum: 0.6)), presets: [bad], path: "control").contains { $0.code == "value_mapping_constraint" })
    }
    func testDiscoverySchemasMatchAuthorSchemas() throws {
        let document = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("Schemas/extension-gesture.schema.json"))) as? [String: Any])
        let definitions = try XCTUnwrap(document["$defs"] as? [String: Any])
        for (key, schema) in [("valueMapping", ExtensionValueMapping.schema), ("valueMappingPolicy", ExtensionValueMappingPolicy.schema), ("valueMappingPresets", ExtensionValueMappingPreset.schema)] {
            XCTAssertEqual(try JSONSerialization.data(withJSONObject: definitions[key]!, options: [.sortedKeys]), try JSONSerialization.data(withJSONObject: schema, options: [.sortedKeys]))
        }
    }
}

private extension ExtensionGesture {
    var edge: ExtensionEdgeDefinition {
        get { guard case .edge(let edge) = definition else { preconditionFailure("Expected Edge fixture") }; return edge }
        set { definition = .edge(newValue) }
    }
}
