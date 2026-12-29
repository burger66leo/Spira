// swift-tools-version: 6.4
import PackageDescription

// Exported author surface. The native checkout keeps its internal host tooling separately.
let package = Package(name: "SpiraExtensionKit", platforms: [.macOS("26.0")], products: [
    .library(name: "SpiraExtensionKit", targets: ["SpiraExtensionKit"]),
    .library(name: "SpiraExtensionIO", targets: ["SpiraExtensionIO"]),
    .executable(name: "spira", targets: ["SpiraCLI"])
], targets: [
    .target(name: "SpiraExtensionKit"),
    .target(name: "SpiraExtensionIO", dependencies: ["SpiraExtensionKit"]),
    .executableTarget(name: "SpiraCLI", dependencies: ["SpiraExtensionKit", "SpiraExtensionIO"],
        resources: [.copy("Schemas")], swiftSettings: [.define("SPIRA_AUTHOR_SDK")]),
    .testTarget(name: "PublicAuthorSDKTests", dependencies: ["SpiraExtensionKit", "SpiraExtensionIO"], resources: [.copy("Fixtures")])
], swiftLanguageModes: [.v5])
