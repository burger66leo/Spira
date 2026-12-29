import XCTest

final class ConfigurationValidationTests: XCTestCase {
    func testConfigurationJSONRoundTripAndVersionGate() throws {
        let config = SpiraConfiguration.demo
        let data = try JSONEncoder().encode(config)
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: data), config)
        var future = config
        future.schemaVersion = SpiraConfiguration.currentSchemaVersion + 1
        XCTAssertThrowsError(try ConfigurationValidator.validate(future))
        XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONEncoder().encode(future)))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let profiles = try XCTUnwrap(json["profiles"] as? [[String: Any]])
        XCTAssertTrue(profiles.allSatisfy { $0["actions"] == nil })
        let gestures = try XCTUnwrap((profiles[0]["edges"] as? [String: [String: Any]])?.values.compactMap { $0["settings"] as? [String: Any] })
        XCTAssertNil(gestures[0]["behavior"])
        XCTAssertNotNil(gestures[0]["interaction"])
        XCTAssertNil(gestures[0]["thresholds"])
        XCTAssertNil(gestures[0]["continuousActionID"])
    }

    func testDevelopmentBaselineAcceptsOnlyCurrentSchema() throws {
        XCTAssertEqual(SpiraConfiguration.currentSchemaVersion, 10)
        for version in [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 17, 25, 26] {
            var config = SpiraConfiguration.demo
            config.schemaVersion = version
            XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONEncoder().encode(config)))
            XCTAssertThrowsError(try ConfigurationValidator.validate(config))
        }
    }

    func testCurrentSchemaRejectsRetiredGlobalActionLibraryInNativeDocuments() throws {
        let configuration = SpiraConfiguration.demo
        let data = try JSONEncoder().encode(configuration)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["schemaVersion"] as? Int, 10)
        object["actions"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(configuration.actions))
        let retired = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: retired))
    }

    func testGestureConflictAcrossGlobalAndAppIsRejected() {
        var config = SpiraConfiguration.withSampleAppDials
        var overlap = config.defaultProfile.gestureBindings.first { $0.id == "top" }!
        overlap.id = "safari.customTop"
        config.profiles[1].storeGesture(overlap)
        XCTAssertThrowsError(try ConfigurationValidator.validate(config))
        config.profiles[1].fixtureGesture(0) { $0.id = "top" }
        config.fixtureConstructOwners()
        XCTAssertNoThrow(try ConfigurationValidator.validate(config))
    }

    func testInvalidInputCapabilitiesAndGeometryAreRejected() {
        var config = SpiraConfiguration.demo
        config.profiles[0].fixtureGesture(0) { $0.fingerCount = 2 }
        XCTAssertThrowsError(try ConfigurationValidator.validate(config))
        config = .demo
        config.profiles[0].fixtureDial { $0.actionIDs = ["control.volume"] }
        XCTAssertThrowsError(try ConfigurationValidator.validate(config))
        config = .demo
        config.profiles[0].fixtureGesture(0) { binding in binding.configureCustomFixture {
            if case .staged(var stages) = $0.operation {
                stages[0].positiveActionID = "control.volume"
                $0.operation = .staged(stages)
            }
        } }
        XCTAssertThrowsError(try ConfigurationValidator.validate(config))
        config = .demo
        config.profiles[0].fixtureGesture(0) { $0.triggerSize.depth = .nan }
        XCTAssertThrowsError(try ConfigurationValidator.validate(config))
        config = .demo
        config.profiles[0].fixtureGesture(0) { $0.triggerSize = .init(depth: -1, length: 0.5) }
        XCTAssertThrowsError(try ConfigurationValidator.validate(config))
    }
}

final class ConfigurationIssueTests: XCTestCase {
    func testInvalidSavedValuesCarryTypedIssuesBeforePresentation() {
        let action = SpiraConfiguration.demo.actions[0]
        XCTAssertThrowsError(try ConfigurationValidator.validateSavedActionPresets([
            .init(name: "", action: action)
        ])) { error in
            XCTAssertEqual(error as? ConfigurationError, .localized(.invalidActionPreset))
            XCTAssertEqual(error.localizedDescription, String(localized: L10n.Settings.invalidActionPreset))
        }
    }
}
