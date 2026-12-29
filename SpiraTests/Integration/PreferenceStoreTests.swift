import XCTest

final class PreferenceStoreTests: XCTestCase {
    func testPhysicalAcceptanceRootRequiresExplicitDebugOwnedPrivateDirectory() throws {
        XCTAssertNil(try PreferenceStore.acceptanceDirectory(environment: [:], debugBuild: false))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let environment = ["SPIRA_ACCEPTANCE_ROOT": root.path]
        XCTAssertEqual(try PreferenceStore.acceptanceDirectory(environment: environment, debugBuild: true)?.path, root.path)
        XCTAssertThrowsError(try PreferenceStore.acceptanceDirectory(environment: environment, debugBuild: false))
        XCTAssertThrowsError(try PreferenceStore.acceptanceDirectory(environment: ["SPIRA_ACCEPTANCE_ROOT": "relative"], debugBuild: true))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
        XCTAssertThrowsError(try PreferenceStore.acceptanceDirectory(environment: environment, debugBuild: true))
    }

    func testFrozenPrepublicPreferenceKeysAndValuesSurviveReopening() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("SpiraTests/Fixtures/Configuration/preferences-prepublic.json"))
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let domain = "PreferenceCompatibilityTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        // Seed historical wire keys directly, without using today's key definitions.
        defaults.setPersistentDomain(saved, forName: domain)
        let store = PreferenceStore(defaults: try XCTUnwrap(UserDefaults(suiteName: domain)))
        XCTAssertEqual(store.text(.appearance), "dark")
        XCTAssertEqual(store.text(.language), "zh-Hant")
        XCTAssertFalse(store.bool(.showFingerTouches))
        XCTAssertTrue(store.bool(.showMenuBar))
        XCTAssertFalse(store.bool(.showDock))
        XCTAssertEqual(store.text(.dialHandedness), "left")
        XCTAssertEqual(store.number(.backgroundBlur), 12.5)
        XCTAssertTrue(store.bool(.includeBetaUpdates))
        XCTAssertEqual(store.onboardingVersion, 2)
        XCTAssertEqual(store.text(.hiddenGestureTemplates), "[\"com.example.system-controls/volume\"]")
        XCTAssertEqual(defaults.persistentDomain(forName: domain) as NSDictionary?, saved as NSDictionary)
    }

    func testSetupProgressPersistsIndependentlyOfCompletionAndRejectsInvalidData() throws {
        let domain = "SetupProgressTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let store = PreferenceStore(defaults: defaults)
        XCTAssertFalse(store.bool(.onboardingStarted))
        XCTAssertNil(store.onboardingVersion)
        try store.write(.boolean(true), for: .onboardingStarted)
        let reopened = PreferenceStore(defaults: try XCTUnwrap(UserDefaults(suiteName: domain)))
        XCTAssertTrue(reopened.bool(.onboardingStarted))
        XCTAssertNil(reopened.onboardingVersion)
        XCTAssertThrowsError(try store.write(.text("true"), for: .onboardingStarted))
        store.defaults.set("invalid", forKey: AppPreference.onboardingStarted.key)
        XCTAssertFalse(reopened.bool(.onboardingStarted))
        XCTAssertEqual(store.defaults.string(forKey: AppPreference.onboardingStarted.key), "invalid")
    }

    func testTemplateVisibilityPreferenceUsesMainOwnedTransportAndRejectsMalformedData() throws {
        try withStore { store in
            XCTAssertEqual(store.text(.hiddenGestureTemplates), "[]")
            try SettingsPreferenceContract.write(.text("[\"template-id\"]"), key: AppPreference.hiddenGestureTemplates.key, store: store.defaults)
            XCTAssertEqual(store.text(.hiddenGestureTemplates), "[\"template-id\"]")
            for invalid in ["{}", "not-json", "[4]", "[\"\"]"] {
                XCTAssertThrowsError(try store.write(.text(invalid), for: .hiddenGestureTemplates))
            }
        }
    }
    func testLoginDefaultRegistersOnceAndRespectsSubsequentOptOut() throws {
        try withStore { store in
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let file = root.appendingPathComponent("config.json")
            var registrations = 0
            for expectedCreation in [true, false, true] {
                let configuration = ConfigurationStore(fileURL: file)
                XCTAssertEqual(configuration.createdInitialConfiguration, expectedCreation)
                // An off switch after registration looks just like an unregistered app.
                try SettingsPreferenceContract.applyLoginItemDefault(
                    preferences: PreferenceStore(defaults: store.defaults),
                    createdConfiguration: configuration.createdInitialConfiguration, status: .disabled,
                    register: { registrations += 1 })
                XCTAssertEqual(registrations, 1)
                if !expectedCreation { try FileManager.default.removeItem(at: file) }
            }
        }
    }

    func testLoginDefaultSkipsUpgradesOnboardingAndExistingSystemChoices() throws {
        for status in [SettingsLoginItemStatus.enabled, .requiresApproval, .unavailable] {
            try withStore { store in
                try SettingsPreferenceContract.applyLoginItemDefault(preferences: store, createdConfiguration: true,
                    status: status, register: { XCTFail("Preserve system status") })
                XCTAssertTrue(store.bool(.loginItemDefaultHandled))
            }
        }
        for prior in [AppPreference.onboardingStarted, .onboardingVersion, nil] {
            try withStore { store in
                if let prior { try store.write(prior == .onboardingStarted ? .boolean(true) : .number(1), for: prior) }
                try SettingsPreferenceContract.applyLoginItemDefault(preferences: store, createdConfiguration: prior != nil,
                    status: .disabled, register: { XCTFail("Preserve existing installation") })
                XCTAssertTrue(store.bool(.loginItemDefaultHandled))
            }
        }
    }

    func testFailedLoginDefaultDoesNotRetryOnLaunch() throws {
        try withStore { store in
            XCTAssertThrowsError(try SettingsPreferenceContract.applyLoginItemDefault(preferences: store,
                createdConfiguration: true, status: .disabled, register: { throw PreferenceError.invalidValue }))
            try SettingsPreferenceContract.applyLoginItemDefault(preferences: store, createdConfiguration: true,
                status: .disabled, register: { XCTFail("Only an explicit user action may retry") })
        }
    }

    private func withStore(_ body: (PreferenceStore) throws -> Void) rethrows {
        let domain = "PreferenceStoreTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        try body(.init(defaults: defaults))
    }

    @MainActor func testPreferencesRejectUnknownKeysTypesAndInvalidRanges() throws {
        let domain = "SettingsPreferenceTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        XCTAssertThrowsError(try SettingsPreferenceContract.write(.boolean(true), key: "not-a-setting", store: defaults))
        XCTAssertNil(defaults.object(forKey: "not-a-setting"))
        XCTAssertThrowsError(try SettingsPreferenceContract.write(.number(.nan), key: AppPreference.backgroundBlur.key, store: defaults))
        XCTAssertThrowsError(try SettingsPreferenceContract.write(.number(AppPreference.maximumBackgroundBlur + 1), key: AppPreference.backgroundBlur.key, store: defaults))
        XCTAssertThrowsError(try SettingsPreferenceContract.write(.boolean(true), key: AppPreference.appearance.key, store: defaults))
        XCTAssertThrowsError(try SettingsPreferenceContract.write(.text("invalid"), key: AppPreference.language.key, store: defaults))
        try SettingsPreferenceContract.write(.text(AppLanguageMode.traditionalChinese.rawValue), key: AppPreference.language.key, store: defaults)
        XCTAssertEqual(SettingsPreferenceContract.snapshot(defaults)[AppPreference.language.key], .text("zh-Hant"))
        defaults.set("invalid type", forKey: AppPreference.showMenuBar.key)
        XCTAssertEqual(SettingsPreferenceContract.snapshot(defaults)[AppPreference.showMenuBar.key], .boolean(AppPreference.showMenuBar.defaultBool))
    }
    func testHandPreferenceDefaultsPersistsAndRejectsInvalidValues() throws {
        let name = "SpiraTests.handedness." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = PreferenceStore(defaults: defaults)
        XCTAssertEqual(GesturePreferences.current(preferences: store).dialHandedness, .right)
        try SettingsPreferenceContract.write(.text("left"), key: AppPreference.dialHandedness.key, store: defaults)
        XCTAssertEqual(GesturePreferences.current(preferences: store).dialHandedness, .left)
        XCTAssertThrowsError(try SettingsPreferenceContract.write(.text("invalid"), key: AppPreference.dialHandedness.key, store: defaults))
        defaults.set("invalid", forKey: AppPreference.dialHandedness.key)
        XCTAssertEqual(GesturePreferences.current(preferences: store).dialHandedness, .right)
    }

    func testPreferencesStoreGainAndDoNotReadRetiredSweep() throws {
        let name = "SpiraTests.rotation." + UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        store.set(180.0, forKey: "rotationSweepDegrees")
        XCTAssertEqual(GesturePreferences.current(preferences: .init(defaults: store)).rotationSensitivity, 1)
        try SettingsPreferenceContract.write(.number(0.6), key: AppPreference.rotationSensitivity.key, store: store)
        XCTAssertEqual(GesturePreferences.current(preferences: .init(defaults: store)).rotationSensitivity, 0.6)
        XCTAssertThrowsError(try SettingsPreferenceContract.write(.number(60), key: AppPreference.rotationSensitivity.key, store: store))
        XCTAssertThrowsError(try SettingsPreferenceContract.write(.number(60), key: "rotationSweepDegrees", store: store))
        store.set(Double.nan, forKey: AppPreference.rotationSensitivity.key)
        XCTAssertEqual(GesturePreferences.current(preferences: .init(defaults: store)).rotationSensitivity, 1)
    }

    func testDragReleaseIsOptInAndRoundTripsThroughSettingsAllowlist() throws {
        try withStore { store in
            XCTAssertFalse(store.bool(.threeFingerDragRelease))
            XCTAssertNil(store.defaults.object(forKey: AppPreference.threeFingerDragRelease.key))
            try SettingsPreferenceContract.write(.boolean(true), key: AppPreference.threeFingerDragRelease.key, store: store.defaults)
            XCTAssertTrue(store.bool(.threeFingerDragRelease))
            XCTAssertEqual(SettingsPreferenceContract.snapshot(store.defaults)[AppPreference.threeFingerDragRelease.key], .boolean(true))
            XCTAssertThrowsError(try SettingsPreferenceContract.write(.text("true"), key: AppPreference.threeFingerDragRelease.key, store: store.defaults))
            XCTAssertTrue(store.bool(.threeFingerDragRelease))
        }
    }

    func testRetiredDebugPreferenceCannotBeReadOrChangedThroughSettings() throws {
        try withStore { store in
            let key = "debugModeEnabled.v1"
            store.defaults.set(true, forKey: key)
            XCTAssertNil(AppPreference(rawValue: key))
            XCTAssertNil(SettingsPreferenceContract.snapshot(store.defaults)[key])
            XCTAssertThrowsError(try SettingsPreferenceContract.write(.boolean(false), key: key, store: store.defaults))
            XCTAssertTrue(store.defaults.bool(forKey: key))
        }
    }

    func testDefaultsAndSupportedValuesShareOneReadWriteContract() throws {
        try withStore { store in
            for preference in AppPreference.allCases {
                XCTAssertTrue(preference.accepts(preference.defaultValue))
                XCTAssertEqual(store.value(preference), preference.defaultValue)
                XCTAssertNil(store.defaults.object(forKey: preference.key))
                try store.write(preference.defaultValue, for: preference)
                XCTAssertEqual(store.value(preference), preference.defaultValue)
            }
            try store.write(.number(2), for: .onboardingVersion)
            XCTAssertEqual(store.onboardingVersion, 2)
        }
    }

    func testInvalidReadsUseTheSameDefaultsAsSettingsWithoutRepairingDisk() {
        withStore { store in
            let invalid: [(AppPreference, Any)] = [
                (.language, "retired-language"), (.ringAppearance, "retired-ring"),
                (.rotationSensitivity, 60.0), (.backgroundBlur, -1.0),
                (.showDock, 1), (.backgroundBlur, true), (.onboardingVersion, 1.5)
            ]
            for (preference, value) in invalid {
                store.defaults.set(value, forKey: preference.key)
                XCTAssertEqual(store.value(preference), preference.defaultValue)
                if preference.isSettingsEditable {
                    XCTAssertEqual(SettingsPreferenceContract.snapshot(store.defaults)[preference.key], store.value(preference))
                }
                XCTAssertNotNil(store.defaults.object(forKey: preference.key))
            }
            XCTAssertEqual(GesturePreferences.current(preferences: store).rotationSensitivity,
                           AppPreference.rotationSensitivity.defaultNumber)
        }
    }

    func testRejectedWritesPreservePreviousValuesAndPrivatePreferencesStayPrivate() throws {
        try withStore { store in
            try store.write(.number(12), for: .backgroundBlur)
            for invalid: PreferenceValue in [.number(.nan), .number(.infinity), .number(-1), .boolean(true), .text("12")] {
                XCTAssertThrowsError(try store.write(invalid, for: .backgroundBlur))
                XCTAssertEqual(store.number(.backgroundBlur), 12)
            }
            let snapshot = SettingsPreferenceContract.snapshot(store.defaults)
            for preference in [AppPreference.includeBetaUpdates, .onboardingVersion, .onboardingStarted, .loginItemDefaultHandled] {
                XCTAssertNil(snapshot[preference.key])
                XCTAssertThrowsError(try SettingsPreferenceContract.write(preference.defaultValue, key: preference.key, store: store.defaults))
                XCTAssertNil(store.defaults.object(forKey: preference.key))
            }
        }
    }
}
