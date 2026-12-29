import XCTest

final class RuntimeEnvironmentTests: XCTestCase {
    func testRetiredSimulationPreferenceCannotBeReadOrChangedThroughSettings() throws {
        let domain = "RetiredLicenseSimulationTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let key = "development.simulateLicenseOnLaunch.v1"
        defaults.set(true, forKey: key)
        XCTAssertNil(AppPreference(rawValue: key))
        XCTAssertNil(SettingsPreferenceContract.snapshot(defaults)[key])
        XCTAssertThrowsError(try SettingsPreferenceContract.write(.boolean(true), key: key, store: defaults))
    }
}
