import Foundation

/// Preview hosts may launch the app delegate; presentation mocks alone cannot isolate runtime startup.
enum RuntimeEnvironment {
    /// Internal protocol development only; never a product preference or Release capability.
    static func allowsExternalControl(arguments: [String], debugBuild: Bool, previewHost: Bool) -> Bool {
        false // Retired file-control entrypoint; the App-owned configuration control service owns configuration.
    }
    static func isPreviewHost(environment: [String: String]) -> Bool {
        environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }
    static func allowsAppUpdates(environment: [String: String]) -> Bool {
        isLiveAppLaunch(environment: environment)
    }
    static func isLiveAppLaunch(environment: [String: String]) -> Bool {
        !isPreviewHost(environment: environment)
            && environment["XCTestConfigurationFilePath"] == nil
            && environment["XCTestBundlePath"] == nil
            && environment["XCTestSessionIdentifier"] == nil
    }
}
