import AppKit
import XCTest

@MainActor final class ApplicationActionExecutorTests: XCTestCase {
    func testOpenRequestsForegroundReopenWithoutCreatingAnotherInstance() {
        var opens = 0; var result: ActionResult?
        let url = URL(fileURLWithPath: "/Applications/Fixture.app")
        let dependencies = ApplicationActionExecutor.Dependencies(resolve: { _ in url },
            open: { target, configuration, reply in
                opens += 1
                XCTAssertEqual(target, url)
                XCTAssertTrue(configuration.activates)
                XCTAssertFalse(configuration.hides)
                XCTAssertFalse(configuration.createsNewApplicationInstance)
                XCTAssertNil(configuration.appleEvent) // Preserve the normal open/reopen event.
                reply(true)
            })
        ApplicationActionExecutor.request("fixture.app", valid: { true }, dependencies: dependencies) { result = $0 }
        XCTAssertEqual(opens, 1)
        XCTAssertEqual(result, .requested)
    }

    func testOpenWaitsForCallbackAndKeepsReceiptAfterForegroundChanges() {
        var result: ActionResult?; var reply: ((Bool) -> Void)?; var valid = true
        let dependencies = ApplicationActionExecutor.Dependencies(resolve: { _ in URL(fileURLWithPath: "/Applications/Fixture.app") },
            open: { _, _, completion in reply = completion })
        ApplicationActionExecutor.request("fixture.app", valid: { valid }, dependencies: dependencies) { result = $0 }
        XCTAssertNil(result); valid = false; reply?(true)
        XCTAssertEqual(result, .requested)
        result = nil; valid = true
        ApplicationActionExecutor.request("fixture.app", valid: { valid }, dependencies: dependencies) { result = $0 }
        reply?(false); XCTAssertEqual(result?.receipt.status, .failed)
    }

    func testMissingAppAndInvalidationDuringLookupNeverOpen() {
        var valid = true; var opens = 0; var result: ActionResult?
        var dependencies = ApplicationActionExecutor.Dependencies(resolve: { _ in nil }, open: { _, _, _ in opens += 1 })
        ApplicationActionExecutor.request("fixture.app", valid: { valid }, dependencies: dependencies) { result = $0 }
        XCTAssertEqual(result?.receipt.status, .unavailable); XCTAssertEqual(opens, 0)
        dependencies.resolve = { _ in valid = false; return URL(fileURLWithPath: "/Applications/Fixture.app") }
        ApplicationActionExecutor.request("fixture.app", valid: { valid }, dependencies: dependencies) { result = $0 }
        XCTAssertEqual(result, .suppressed); XCTAssertEqual(opens, 0)
    }

    func testSearchAndSelectionPreserveCustomActionIdentity() {
        let app = SettingsApplication(name: "Safari", bundleIdentifier: "com.apple.Safari")
        XCTAssertTrue(app.matches("  SAFARI ")); XCTAssertTrue(app.matches("com.apple")); XCTAssertFalse(app.matches("Finder"))
        let original = SpiraAction(name: "My browser", icon: "heart", configuration: .openURL("https://example.com"))
        let selected = app.applying(to: original, replaceName: false)
        XCTAssertEqual(selected.id, original.id); XCTAssertEqual(selected.name, original.name); XCTAssertEqual(selected.icon, original.icon)
        XCTAssertEqual(selected.configuration, .launchApplication(bundleIdentifier: "com.apple.Safari"))
        let automatic = app.applying(to: .init(name: "Browser", configuration: .openURL("https://example.com")), replaceName: false)
        XCTAssertNil(automatic.appearance.icon) // The renderer resolves target imagery without persisting pixels.
    }
}
