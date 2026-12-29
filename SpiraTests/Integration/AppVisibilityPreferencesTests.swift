import XCTest

final class AppVisibilityPreferencesTests: XCTestCase {
    private func withDefaults(_ test: (UserDefaults) -> Void) {
        let suite = "AppVisibilityPreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        test(defaults)
    }

    func testFreshInstallDefaultsDoNotWritePreferences() {
        withDefaults { defaults in
            XCTAssertFalse(PreferenceStore(defaults: defaults).bool(.showDock))
            XCTAssertTrue(PreferenceStore(defaults: defaults).bool(.showMenuBar))
            XCTAssertNil(defaults.object(forKey: AppPreference.showDock.key))
            XCTAssertNil(defaults.object(forKey: AppPreference.showMenuBar.key))
        }
    }

    func testEachIconCanBeShownOrHiddenIndependently() {
        withDefaults { defaults in
            for dock in [false, true] {
                for menuBar in [false, true] {
                    defaults.set(dock, forKey: AppPreference.showDock.key)
                    defaults.set(menuBar, forKey: AppPreference.showMenuBar.key)
                    XCTAssertEqual(PreferenceStore(defaults: defaults).bool(.showDock), dock)
                    XCTAssertEqual(PreferenceStore(defaults: defaults).bool(.showMenuBar), menuBar)
                    XCTAssertEqual(defaults.bool(forKey: AppPreference.showDock.key), dock)
                    XCTAssertEqual(defaults.bool(forKey: AppPreference.showMenuBar.key), menuBar)
                }
            }
        }
    }

    func testUnsetIconKeepsItsOwnDefault() {
        withDefaults { defaults in
            defaults.set(true, forKey: AppPreference.showDock.key)
            XCTAssertTrue(PreferenceStore(defaults: defaults).bool(.showMenuBar))
            XCTAssertNil(defaults.object(forKey: AppPreference.showMenuBar.key))
            defaults.removeObject(forKey: AppPreference.showDock.key)
            defaults.set(false, forKey: AppPreference.showMenuBar.key)
            XCTAssertFalse(PreferenceStore(defaults: defaults).bool(.showDock))
            XCTAssertNil(defaults.object(forKey: AppPreference.showDock.key))
        }
    }
}
