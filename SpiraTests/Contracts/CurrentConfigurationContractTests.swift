import XCTest
import SpiraExtensionKit

/// Current-only contract: rejection is explicit and never rewrites an existing document.
final class CurrentConfigurationContractTests: XCTestCase {

    func testFrozenSchema5NativeAndPortableBaselinesRejectWithoutRebuilding() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("SpiraTests/Fixtures/Configuration")
        XCTAssertEqual(SpiraConfiguration.currentSchemaVersion, 10)
        for name in ["schema-5-package-14-prepublic.json", "portable-5-prepublic.json", "schema-8-package-16-prepublic.json", "portable-8-prepublic.json"] {
            let source = root.appendingPathComponent(name)
            let original = try Data(contentsOf: source)
            XCTAssertThrowsError(try ConfigurationRecovery.candidate(original))
            let isolated = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: isolated, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: isolated) }
            let live = isolated.appendingPathComponent("config.json")
            try original.write(to: live)
            let store = ConfigurationStore(fileURL: live)
            XCTAssertNotNil(store.loadError)
            XCTAssertThrowsError(try store.commit(.demo, previous: store.snapshot()))
            XCTAssertEqual(try Data(contentsOf: live), original)
            XCTAssertFalse(FileManager.default.fileExists(atPath: store.recoveryBackupDirectory.path))
            // Only the explicit recovery operation may replace the rejected bytes.
            try store.recover(.demo, expectedDiskRevision: ConfigurationSnapshot.revision(for: original))
            let backups = try FileManager.default.contentsOfDirectory(at: store.recoveryBackupDirectory, includingPropertiesForKeys: nil)
            let metadataURL = try XCTUnwrap(backups.first { $0.lastPathComponent.hasSuffix(".metadata.json") })
            let metadata = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: metadataURL)) as? [String: Any])
            let raw = try XCTUnwrap(metadata["rawFileName"] as? String)
            XCTAssertEqual(try Data(contentsOf: store.recoveryBackupDirectory.appendingPathComponent(raw)), original)
            XCTAssertEqual(metadata["sha256"] as? String, ConfigurationSnapshot.revision(for: original))
            XCTAssertEqual(metadata["byteCount"] as? Int, original.count)
            XCTAssertNil(store.loadError)
            XCTAssertEqual(try ConfigurationRecovery.candidate(Data(contentsOf: live)), .demo)
            XCTAssertEqual(try Data(contentsOf: source), original)
        }
    }

    func testSchema6AppearanceLayersAreRejectedAndOriginalIsPreservedBeforeReviewedRebuild() throws {
        func oldShape(_ value: Any) -> Any {
            if let object = value as? [String: Any] {
                return object.mapValues { value in oldShape(value) }
                    .reduce(into: [String: Any]()) { result, pair in
                        result[pair.key] = pair.key == "appearance" ? ["baseline": pair.value, "overrides": [:]] : pair.value
                    }
            }
            if let array = value as? [Any] { return array.map(oldShape) }
            return value
        }
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(SpiraConfiguration.demo)) as? [String: Any])
        object["schemaVersion"] = 6
        // Only personal owners use the retired layer shape; source packages are unchanged.
        object["profiles"] = oldShape(try XCTUnwrap(object["profiles"]))
        let original = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("config.json")
        try original.write(to: file)
        let store = ConfigurationStore(fileURL: file)
        XCTAssertNotNil(store.loadError)
        XCTAssertThrowsError(try store.commit(.demo, previous: store.snapshot()))
        XCTAssertEqual(try Data(contentsOf: file), original)
        try store.recover(.demo, expectedDiskRevision: ConfigurationSnapshot.revision(for: original))
        let files = try FileManager.default.contentsOfDirectory(at: store.recoveryBackupDirectory, includingPropertiesForKeys: nil)
        XCTAssertTrue(try files.contains { try Data(contentsOf: $0) == original })
        XCTAssertEqual(try ConfigurationRecovery.candidate(Data(contentsOf: file)), .demo)
    }

    func testLegacyTemplateReferenceIsRejectedWithoutConversion() throws {
        let configuration = SpiraConfiguration.demo
        let data = try JSONEncoder().encode(configuration)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var profiles = try XCTUnwrap(object["profiles"] as? [[String: Any]])
        var edges = try XCTUnwrap(profiles[0]["edges"] as? [String: [String: Any]])
        var settings = try XCTUnwrap(edges["bottom"]?["settings"] as? [String: Any])
        settings["behavior"] = ["type": "template", "use": ["reference": ["providerID": "app.spira.windows", "templateID": "split", "version": 1], "parameters": [:]]]
        edges["bottom"]?["settings"] = settings; profiles[0]["edges"] = edges; object["profiles"] = profiles
        let legacy = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(try ConfigurationRecovery.candidate(legacy))
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: data), configuration)
    }

    func testSnapshotSourceDoesNotControlExecutionOrEditingPermissions() throws {
        var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        let execution = binding.interaction
        binding.origin = .init(packageID: "removed.package", packageVersion: "1.0.0", contentKind: .gesture, contentID: "old")
        XCTAssertNotNil(binding.resolvedGesture())
        XCTAssertTrue(binding.hasAuthoringConstraints)
        binding.editingPolicy = .unrestricted
        XCTAssertEqual(binding.origin?.packageID, "removed.package")
        XCTAssertFalse(binding.hasAuthoringConstraints)
        XCTAssertEqual(binding.interaction, execution)
        XCTAssertTrue(InteractionEditingCapabilities(binding: binding).commands)
        XCTAssertNotNil(GestureOperation.continuous.preparing(binding))
    }

    func testRetiredPersonalTemplatesAreRejectedInNativeDocuments() throws {
        let configuration = SpiraConfiguration.demo
        let data = try JSONEncoder().encode(configuration)
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        root["savedTemplates"] = [["id": "old.personal"]]
        let rejected = try JSONSerialization.data(withJSONObject: root)
        XCTAssertThrowsError(try ConfigurationRecovery.candidate(rejected))
    }

    func testSchemaThreeHasOneOverrideOwnerAndRejectsHistoricalProfileFields() throws {
        let before = SpiraConfiguration.demo
        let data = try JSONEncoder().encode(before)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var profiles = try XCTUnwrap(json["profiles"] as? [[String: Any]])
        let profile = profiles[0]
        XCTAssertNil(profile["gestureBindings"]); XCTAssertNil(profile["disabledGestureRegions"])
        XCTAssertNil(profile["isDialEnabled"])
        let edges = try XCTUnwrap(profile["edges"] as? [String: [String: Any]])
        XCTAssertEqual(Set(edges.keys), Set(GestureStartRegion.edges.map(\.rawValue)))
        XCTAssertEqual(edges["top"]?["mode"] as? String, "custom")
        let top = try XCTUnwrap(edges["top"]?["settings"] as? [String: Any])
        XCTAssertNil(top["isEnabled"])
        for key in ["gestureBindings", "disabledGestureRegions", "isDialEnabled"] {
            profiles[0] = profile; profiles[0][key] = false; json["profiles"] = profiles
            XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONSerialization.data(withJSONObject: json)))
        }
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: data), before)
    }
    func testCommonResolutionDoesNotChangeNativeStorageForWindowsAndDial() throws {
        var configuration = SpiraConfiguration.demo
        let definition = try XCTUnwrap((try! GestureSourceAdapter.definitions(from: AppPackageResources.windows, locale: "en")).first)
        let top = try XCTUnwrap(configuration.defaultProfile.gestureBindings.first { $0.startRegion == .top })
        let edits = GestureSourceEdits(configuration: configuration, profileID: AppProfile.defaultID,
            gestures: configuration.defaultProfile.gestureBindings, definitions: AppPackageResources.initialGestures)
        configuration = try XCTUnwrap(edits.applyGesture(definition.reference, to: top))
        try ConfigurationValidator.validate(configuration)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let before = try encoder.encode(configuration)
        let profile = try XCTUnwrap(configuration.resolvedProfile(for: nil))
        XCTAssertTrue(profile.gestures.contains { if case .commandSelection = $0.resolved.behavior { return true }; return false })
        XCTAssertFalse(profile.gestures.contains { if case .valueAdjustment = $0.resolved.behavior { return true }; return false })
        XCTAssertFalse(profile.gestures.contains { if case .shuttle = $0.resolved.behavior { return true }; return false })
        let dial = profile.dial.resolved()
        guard case .commandSelection(.rotaryMenu) = dial.behavior else { return XCTFail("Missing Dial adapter") }
        XCTAssertEqual(try encoder.encode(configuration), before)
        let decoded = try JSONDecoder().decode(SpiraConfiguration.self, from: before)
        XCTAssertEqual(try encoder.encode(decoded), before)
        XCTAssertEqual(decoded.schemaVersion, SpiraConfiguration.currentSchemaVersion)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: before) as? [String: Any])
        for runtimeOnly in ["resolvedBinding", "placement", "input", "execution"] { XCTAssertNil(fields[runtimeOnly]) }
    }

    func testProfileOwnsEveryModeTransitionAndRetainsCustomData() throws {
        func command(_ mode: ProfileGestureMode) -> GestureConfigurationCommand {
            switch mode {
            case .inherit: .inherit(profileID: "safari", edge: .top)
            case .custom: .enable(profileID: "safari", edge: .top)
            case .disabled: .disable(profileID: "safari", edge: .top)
            }
        }
        for initial in ProfileGestureMode.allCases {
            for destination in ProfileGestureMode.allCases {
                var configuration = SpiraConfiguration.withSampleAppDials
                configuration = try command(initial).applying(to: configuration)
                let firstIDs = configuration.profiles[1].edges[.top]?.settings?.localActions.map(\.id)
                configuration = try command(destination).applying(to: configuration)
                XCTAssertEqual(configuration.profiles[1].gestureMode(for: .top), destination)
                if initial != .inherit && destination != .inherit {
                    XCTAssertEqual(configuration.profiles[1].edges[.top]?.settings?.localActions.map(\.id), firstIDs)
                }
                let before = configuration
                configuration = try command(destination).applying(to: configuration)
                XCTAssertEqual(configuration, before)
                try ConfigurationValidator.validate(configuration)
            }
        }
    }
    func testProfileModeRejectsGlobalAndInvalidEdgeSourcesWithoutMutation() {
        let configuration = SpiraConfiguration.withSampleAppDials
        for command: GestureConfigurationCommand in [
            .inherit(profileID: AppProfile.defaultID, edge: .top),
            .enable(profileID: "safari", edge: .center),
            .enable(profileID: "missing", edge: .top)
        ] { XCTAssertThrowsError(try command.applying(to: configuration)) }
    }

    func testSingleAppIdentityAndNativeRoundTrip() throws {
        let configuration = SpiraConfiguration.withSampleAppDials
        XCTAssertEqual(configuration.profile(for: "com.apple.Safari")?.id, "safari")
        XCTAssertEqual(configuration.resolvedProfile(for: "com.apple.Safari")?.context.bundleIdentifier, "com.apple.Safari")
        XCTAssertEqual(configuration.profile(for: "org.example.other")?.id, AppProfile.defaultID)
    }
    func testProfileApplicationIdentityRequiredAndRetiredScopeRejected() throws {
        let data = try JSONEncoder().encode(SpiraConfiguration.withSampleAppDials.profiles[1])
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        fields.removeValue(forKey: "bundleIdentifier")
        XCTAssertThrowsError(try JSONDecoder().decode(AppProfile.self, from: JSONSerialization.data(withJSONObject: fields)))
        fields["bundleIdentifier"] = NSNull()
        fields["applicationScope"] = ["mode": "all", "bundleIdentifiers": []]
        XCTAssertThrowsError(try JSONDecoder().decode(AppProfile.self, from: JSONSerialization.data(withJSONObject: fields)))
        var configuration = SpiraConfiguration.withSampleAppDials
        configuration.profiles[0].bundleIdentifier = "com.apple.Safari"
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
        configuration = .withSampleAppDials; configuration.profiles[1].bundleIdentifier = nil
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
    }
    func testDuplicateAppProfilesRejectEvenWhenDisabledAndSelectionFailsClosed() throws {
        var configuration = SpiraConfiguration.withSampleAppDials
        configuration.profiles[2].bundleIdentifier = "com.apple.Safari"
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
        XCTAssertNil(configuration.resolvedProfile(for: "com.apple.Safari"))
        configuration.profiles.reverse()
        XCTAssertNil(configuration.resolvedProfile(for: "com.apple.Safari"))
        configuration.profiles[0].isEnabled = false
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
    }
    func testInheritanceTracksGlobalChangesAndDisabledEdgesNeverFallBack() throws {
        var configuration = SpiraConfiguration.withSampleAppDials
        configuration.profiles[1].fixtureDisabledEdges([.top])
        let safari = configuration.profiles[1]
        XCTAssertEqual(safari.gestureMode(for: .top), .disabled)
        XCTAssertEqual(safari.gestureMode(for: .bottom), .inherit)
        XCTAssertFalse(configuration.resolvedGestures(for: "com.apple.Safari").contains { $0.binding.startRegion == .top })
        configuration.profiles[0].fixtureGesture(3) { $0.armingSeconds = 0.24 }
        XCTAssertEqual(configuration.effectiveGestures(for: safari).first { $0.startRegion == .bottom }?.armingSeconds, 0.24)
        try ConfigurationValidator.validate(configuration)
        configuration.profiles[1].fixtureGestures([configuration.defaultProfile.gestureBindings[0]])
        configuration.fixtureConstructOwners()
        try ConfigurationValidator.validate(configuration)
        XCTAssertFalse(configuration.resolvedGestures(for: "com.apple.Safari").contains { $0.binding.startRegion == .top })
        configuration.profiles[1].fixtureGesture(0) { $0.isEnabled = false }
        XCTAssertEqual(configuration.profiles[1].gestureMode(for: .top), .disabled)
        XCTAssertNoThrow(try ConfigurationValidator.validate(configuration))
        configuration.profiles[1].fixtureGestures([]); configuration.profiles[1].fixtureDisabledEdges([.top, .top])
        XCTAssertEqual(configuration.profiles[1].disabledGestureRegions, [.top])

        XCTAssertNoThrow(try ConfigurationValidator.validate(configuration))
    }
    func testDefaultEnablementControlsFallbackButNotInheritedData() {
        var configuration = SpiraConfiguration.withSampleAppDials
        configuration.profiles[0].isEnabled = false
        XCTAssertNil(configuration.resolvedProfile(for: "org.example.other"))
        XCTAssertEqual(configuration.resolvedProfile(for: "com.apple.Safari")?.gestures.count, 4)
        configuration.profiles[1].isEnabled = false
        XCTAssertNil(configuration.resolvedProfile(for: "com.apple.Safari"))
    }
    func testFrozenProfileContextOnlyAllowsItsOwnRoutingGroup() {
        let configuration = SpiraConfiguration.withSampleAppDials
        let global = configuration.profileContext(configuration.defaultProfile)
        let safari = configuration.profileContext(configuration.profiles[1])
        XCTAssertTrue(global.matches(nil)); XCTAssertTrue(global.matches("org.example.other"))
        XCTAssertFalse(global.matches("com.apple.Safari"))
        XCTAssertTrue(safari.matches("com.apple.Safari")); XCTAssertFalse(safari.matches(nil))
        XCTAssertFalse(safari.matches("com.apple.finder"))
    }
    func testOnlyCurrentNativeVersionIsReadable() throws {
        let native = try JSONEncoder().encode(SpiraConfiguration.demo)
        for version in Array(0..<SpiraConfiguration.currentSchemaVersion) + [SpiraConfiguration.currentSchemaVersion + 1] {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: native) as? [String: Any])
            object["schemaVersion"] = version
            let rejected = try JSONSerialization.data(withJSONObject: object)
            XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: rejected))
        }
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: native), .demo)
    }
    func testRetiredScalarOverridesAndWindowActionsRejectInEveryReader() throws {
        for version in [SpiraConfiguration.currentSchemaVersion] {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(SpiraConfiguration.demo)) as? [String: Any])
            object["schemaVersion"] = version
            var profiles = object["profiles"] as! [[String: Any]]
            var dial = (profiles[0]["dial"] as! [String: Any])["settings"] as! [String: Any]
            var actions = dial["localActions"] as! [[String: Any]]
            actions[0]["configuration"] = ["type": "windowLayout", "layout": "leftHalf"]
            dial["localActions"] = actions; profiles[0]["dial"] = ["mode": "custom", "settings": dial]; object["profiles"] = profiles
            XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONSerialization.data(withJSONObject: object)))
        }
        for field in ["scalarMode", "stagedScalar", "stageParameters"] {
            XCTAssertThrowsError(try JSONDecoder().decode(GestureBinding.self,
                from: JSONSerialization.data(withJSONObject: [field: NSNull()])))
        }
    }

    func testRetiredFieldsCannotBeSmuggledIntoCurrentSettings() throws {
        // Reusing the number 1 does not revive the original profile-local action format.
        let retired = Data(#"{"schemaVersion":2,"profiles":[{"id":"default","name":"Default","actions":[],"dialActionIDs":[],"isEnabled":true,"edges":{"top":{"mode":"inherit"},"left":{"mode":"inherit"},"right":{"mode":"inherit"},"bottom":{"mode":"inherit"}},"dial":{"mode":"inherit"}}]}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: retired))
        var profile = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(SpiraConfiguration.demo.defaultProfile)) as? [String: Any])
        profile["identity"] = ["allApplications": [:]]
        XCTAssertThrowsError(try JSONDecoder().decode(AppProfile.self, from: JSONSerialization.data(withJSONObject: profile)))
        var binding = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(SpiraConfiguration.demo.defaultProfile.gestureBindings[0])) as? [String: Any])
        binding["name"] = "Old stored gesture name"
        XCTAssertThrowsError(try JSONDecoder().decode(GestureBinding.self, from: JSONSerialization.data(withJSONObject: binding)))
        binding.removeValue(forKey: "name"); binding.removeValue(forKey: "behavior"); binding["mode"] = "continuous"
        XCTAssertThrowsError(try JSONDecoder().decode(GestureBinding.self, from: JSONSerialization.data(withJSONObject: binding)))
    }
}

extension CurrentConfigurationContractTests {
    func testUnknownAndInactivePayloadFieldsRejectInNativeAndSDKReaders() throws {
        let actions = [
            #"{"type":"volume","future":1}"#,
            #"{"type":"volume","shortcutName":"ignored"}"#,
            #"{"type":"raycastCommand","needsLocalSetup":true,"deeplink":"ignored"}"#
        ]
        for json in actions {
            let data = Data(json.utf8)
            XCTAssertThrowsError(try JSONDecoder().decode(ActionConfiguration.self, from: data))
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: data))
        }
        let interactions = [
            #"{"mode":"continuous","presentation":"rail","control":{"actionID":"a","fullRangeDistance":0.55},"future":1}"#,
            #"{"mode":"continuous","presentation":"rail","stages":[],"control":{"actionID":"a","fullRangeDistance":0.55}}"#,
            #"{"mode":"continuous","presentation":"rail","control":{"actionID":"a","fullRangeDistance":0.55,"future":1}}"#,
            #"{"mode":"staged","presentation":"regions","stages":[{"threshold":0.1,"negativeActionID":"a","positiveActionID":"a","future":1}]}"#
        ]
        for json in interactions {
            let data = Data(json.utf8)
            XCTAssertThrowsError(try JSONDecoder().decode(InteractionDefinition.self, from: data))
            XCTAssertThrowsError(try JSONDecoder().decode(InteractionDefinition.self, from: data))
        }
    }

    func testNestedUnknownFieldsRejectInNativeDocumentsIncludingInactiveActions() throws {
        var configuration = SpiraConfiguration.demo
        configuration.fixtureAction(0) { $0.isEnabled = false }
        let paths = [
            ["profiles", "0", "dial", "settings", "localActions", "0", "configuration"],
            ["profiles", "0", "dial"],
            ["profiles", "0", "edges", "top", "settings", "triggerSize"],
            ["profiles", "0", "edges", "top", "settings", "editingPolicy"],
            ["profiles", "0", "edges", "top", "settings", "scope"],
            ["profiles", "0", "edges", "top", "settings", "origin"],
            ["profiles", "0", "edges", "top", "settings", "editingPolicy"],
            ["profiles", "0", "edges", "top", "settings", "interaction"],
        ]
        let data = try JSONEncoder().encode(configuration)
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: data), configuration)
        let object = try JSONSerialization.jsonObject(with: data)
        for path in paths {
            let changed = try JSONSerialization.data(withJSONObject: addingUnknownField(to: object, path: ArraySlice(path)))
            XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: changed), path.joined(separator: "/"))
        }
    }

    func testGestureStoresOnlyOneLocalInteractionWithSeparatePolicyScopeAndOrigin() throws {
        let binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        let data = try JSONEncoder().encode(binding)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNotNil(object["interaction"])
        XCTAssertNotNil(object["editingPolicy"])
        XCTAssertNotNil(object["scope"])
        XCTAssertNotNil(object["origin"])
        for key in ["behavior", "use", "applied", "custom", "isEnabled"] { XCTAssertNil(object[key]) }
        XCTAssertEqual(try JSONDecoder().decode(GestureBinding.self, from: data), binding)
        var obsolete = object; obsolete["behavior"] = ["type": "custom", "interaction": object["interaction"]!]
        XCTAssertThrowsError(try JSONDecoder().decode(GestureBinding.self, from: JSONSerialization.data(withJSONObject: obsolete)))
    }
    func testRequiredScopesAndOptionalOriginHaveStrictPresenceSemantics() throws {
        let encoder = JSONEncoder()
        let values: [(Data, (Data) throws -> Void)] = [
            (try encoder.encode(SpiraConfiguration.demo.defaultProfile.gestureBindings[0]), { _ = try JSONDecoder().decode(GestureBinding.self, from: $0) }),
            (try encoder.encode(SpiraConfiguration.demo.actions[0]), { _ = try JSONDecoder().decode(SpiraAction.self, from: $0) })
        ]
        for (data, decode) in values {
            let original = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            for scope in [nil, NSNull(), ["kind": "application", "bundleIdentifier": ["com.example.Editor"]], ["kind": "universal", "bundleIdentifier": "com.example.Editor"]] as [Any?] {
                var changed = original; changed["scope"] = scope
                XCTAssertThrowsError(try decode(JSONSerialization.data(withJSONObject: changed)))
            }
            var absentOrigin = original; absentOrigin.removeValue(forKey: "origin")
            XCTAssertNoThrow(try decode(JSONSerialization.data(withJSONObject: absentOrigin)))
            absentOrigin["origin"] = NSNull()
            XCTAssertThrowsError(try decode(JSONSerialization.data(withJSONObject: absentOrigin)))
        }
    }

    private func addingUnknownField(to object: Any, path: ArraySlice<String>) throws -> Any {
        guard let key = path.first else {
            var fields = try XCTUnwrap(object as? [String: Any]); fields["future"] = true; return fields
        }
        if let index = Int(key) {
            var values = try XCTUnwrap(object as? [Any])
            values[index] = try addingUnknownField(to: values[index], path: path.dropFirst()); return values
        }
        var fields = try XCTUnwrap(object as? [String: Any])
        fields[key] = try addingUnknownField(to: XCTUnwrap(fields[key]), path: path.dropFirst()); return fields
    }

    func testOriginCannotReintroduceSourceResolutionOrMutablePolicyFields() throws {
        var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        binding.origin = .init(packageID: "removed.package", packageVersion: "1.0.0", contentKind: .gesture, contentID: "missing")
        XCTAssertNotNil(binding.resolvedGesture())
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(binding)) as? [String: Any])
        var origin = try XCTUnwrap(root["origin"] as? [String: Any])
        origin["allowsStructuralChanges"] = true; root["origin"] = origin
        XCTAssertThrowsError(try JSONDecoder().decode(GestureBinding.self, from: JSONSerialization.data(withJSONObject: root)))
    }
}

extension CurrentConfigurationContractTests {
    func testNativeTuningIsRequiredOnlyForContinuousRoutesAndRejectsRetiredKeys() throws {
        let staged = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        func wire(_ binding: GestureBinding, edit: (inout [String: Any]) -> Void) throws -> Data {
            var value = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(binding)) as? [String: Any])
            edit(&value); return try JSONSerialization.data(withJSONObject: value)
        }
        for field in ["neutralDistance", "suggestedTriggerDefaults"] {
            XCTAssertThrowsError(try JSONDecoder().decode(GestureBinding.self, from: wire(staged) { $0[field] = 0.1 }))
        }
        for tuning: Any in [NSNull(), ["fullRangeDistance": 0.55, "neutralDistance": 0.1]] {
            XCTAssertThrowsError(try JSONDecoder().decode(GestureBinding.self, from: wire(staged) { $0["tuning"] = tuning }))
        }
        var volume = staged; volume.interaction = .continuous(.init()); volume.editingPolicy = .unrestricted
        volume.tuning = ContinuousControlTuning.defaults(for: volume.interaction)
        XCTAssertEqual(try JSONDecoder().decode(GestureBinding.self, from: JSONEncoder().encode(volume)), volume)
        for invalid: Any in [NSNull(), [:], ["fullRangeDistance": 0.55], ["neutralDistance": 0.1], ["fullRangeDistance": 0.55, "neutralDistance": 0.1, "future": 1], ["fullRangeDistance": 0.09, "neutralDistance": 0.1], ["fullRangeDistance": 2.01, "neutralDistance": 0.1], ["fullRangeDistance": 0.55, "neutralDistance": 0.09], ["fullRangeDistance": 0.55, "neutralDistance": 0.3]] {
            XCTAssertThrowsError(try JSONDecoder().decode(GestureBinding.self, from: wire(volume) { $0["tuning"] = invalid }))
        }
        XCTAssertThrowsError(try JSONDecoder().decode(GestureBinding.self, from: wire(volume) { $0.removeValue(forKey: "tuning") }))
        for invalid in [Double.nan, .infinity, -.infinity] {
            XCTAssertFalse(ContinuousControlTuning(fullRangeDistance: invalid).isValid)
            XCTAssertFalse(ContinuousControlTuning(neutralDistance: invalid).isValid)
        }
    }
}
