import XCTest

final class RuntimeLaunchPolicyTests: XCTestCase {
    func testUpdatesRemainAvailableForNormalLaunchesAndExcludePreviewAndTestHosts() {
        XCTAssertTrue(RuntimeEnvironment.allowsAppUpdates(environment: [:]))
        XCTAssertTrue(RuntimeEnvironment.allowsAppUpdates(environment: ["XCODE_RUNNING_FOR_PREVIEWS": "0"]))
        for environment in [["XCODE_RUNNING_FOR_PREVIEWS": "1"],
                            ["XCTestConfigurationFilePath": "/temporary/configuration"],
                            ["XCTestBundlePath": "/temporary/tests.xctest"],
                            ["XCTestSessionIdentifier": "fixture"]] {
            XCTAssertFalse(RuntimeEnvironment.allowsAppUpdates(environment: environment))
        }
    }

    func testRetiredDeveloperFlagCannotStartConfigurationControl() {
        XCTAssertFalse(RuntimeEnvironment.allowsExternalControl(arguments: [], debugBuild: true, previewHost: false))
        XCTAssertFalse(RuntimeEnvironment.allowsExternalControl(arguments: ["--developer-control"], debugBuild: true, previewHost: false))
        XCTAssertFalse(RuntimeEnvironment.allowsExternalControl(arguments: ["--developer-control=true"], debugBuild: true, previewHost: false))
        XCTAssertFalse(RuntimeEnvironment.allowsExternalControl(arguments: ["--developer-control"], debugBuild: false, previewHost: false))
        XCTAssertFalse(RuntimeEnvironment.allowsExternalControl(arguments: ["--developer-control"], debugBuild: true, previewHost: true))
    }

    func testOnlyExplicitCanvasHostDisablesRuntimeStartup() {
        XCTAssertTrue(RuntimeEnvironment.isPreviewHost(environment: ["XCODE_RUNNING_FOR_PREVIEWS": "1"]))
        XCTAssertFalse(RuntimeEnvironment.isPreviewHost(environment: [:]))
        XCTAssertFalse(RuntimeEnvironment.isPreviewHost(environment: ["XCODE_RUNNING_FOR_PREVIEWS": "0"]))
    }
}
