import XCTest

final class AppProfilePickerStateTests: XCTestCase {
    private func app(_ id: String) -> AppProfile {
        AppProfile(id: id, bundleIdentifier: "com.example.\(id)",
            dial: nil, gestureBindings: [], isEnabled: true)
    }
    private var defaultProfile: AppProfile { SpiraConfiguration.demo.defaultProfile }

    func testOverflowKeepsDefaultFirstAndSelectedApplicationVisible() {
        let profiles = [app("a"), app("b"), defaultProfile, app("c"), app("d"), app("e"), app("f")]
        let visible = AppProfilePickerState.visibleProfiles(profiles, selectedID: "f")
        XCTAssertEqual(visible.map(\.id), [AppProfile.defaultID, "a", "b", "c", "f"])
        XCTAssertEqual(Set(visible.map(\.id)).count, visible.count)
    }

    func testSelectionAlreadyVisiblePreservesOrder() {
        let profiles = [defaultProfile, app("a"), app("b")]
        XCTAssertEqual(AppProfilePickerState.visibleProfiles(profiles, selectedID: "a"), profiles)
    }

    func testShortCollectionsAndEmptyDataRemainIntact() {
        let profiles = [defaultProfile, app("a"), app("b")]
        XCTAssertEqual(AppProfilePickerState.visibleProfiles(profiles, selectedID: "b").map(\.id),
            [AppProfile.defaultID, "a", "b"])
        XCTAssertTrue(AppProfilePickerState.visibleProfiles([], selectedID: "missing").isEmpty)
        XCTAssertEqual(AppProfilePickerState.visibleProfiles([defaultProfile], selectedID: "missing"),
            [defaultProfile])
    }

    func testSearchMatchesNamesBundleIdentifiersAndLocalizedDefaultTitle() {
        let profiles = [app("safari"), defaultProfile, app("cafe")]
        XCTAssertEqual(AppProfilePickerState.matchingProfiles(profiles, query: " SAFARI ", allAppsName: "所有 App", applicationName: { ["com.example.safari": "Safari", "com.example.cafe": "Café"][$0] }).map(\.id), ["safari"])
        XCTAssertEqual(AppProfilePickerState.matchingProfiles(profiles, query: "cafe", allAppsName: "所有 App", applicationName: { ["com.example.safari": "Safari", "com.example.cafe": "Café"][$0] }).map(\.id), ["cafe"])
        XCTAssertEqual(AppProfilePickerState.matchingProfiles(profiles, query: "example.safari", allAppsName: "所有 App", applicationName: { ["com.example.safari": "Safari", "com.example.cafe": "Café"][$0] }).map(\.id), ["safari"])
        XCTAssertEqual(AppProfilePickerState.matchingProfiles(profiles, query: "所有", allAppsName: "所有 App", applicationName: { ["com.example.safari": "Safari", "com.example.cafe": "Café"][$0] }).map(\.id), [AppProfile.defaultID])
        XCTAssertTrue(AppProfilePickerState.matchingProfiles(profiles, query: "no match", allAppsName: "所有 App", applicationName: { ["com.example.safari": "Safari", "com.example.cafe": "Café"][$0] }).isEmpty)
        XCTAssertEqual(AppProfilePickerState.matchingProfiles(profiles, query: "  ", allAppsName: "所有 App", applicationName: { ["com.example.safari": "Safari", "com.example.cafe": "Café"][$0] }).map(\.id),
            [AppProfile.defaultID, "safari", "cafe"])
    }
}
