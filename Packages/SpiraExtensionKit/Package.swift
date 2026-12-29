// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SpiraExtensionKit",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "SpiraExtensionKit", targets: ["SpiraExtensionKit"]),
        .library(name: "SpiraExtensionIO", targets: ["SpiraExtensionIO"]),
        .library(name: "SpiraControlClient", targets: ["SpiraControlClient"]),
        .executable(name: "spira", targets: ["SpiraCLI"])
    ],
    targets: [
        .target(name: "SpiraExtensionKit"),
        .target(name: "SpiraExtensionIO", dependencies: ["SpiraExtensionKit"]),
        .target(name: "SpiraControlClient", dependencies: ["SpiraExtensionKit"]),
        .executableTarget(name: "SpiraCLI", dependencies: ["SpiraExtensionKit", "SpiraExtensionIO", "SpiraControlClient"]),
        .testTarget(name: "SpiraExtensionKitTests", dependencies: ["SpiraExtensionKit"]),
        .testTarget(name: "SpiraExtensionIOTests", dependencies: ["SpiraExtensionKit", "SpiraExtensionIO"]),
        .testTarget(name: "SpiraHostClientTests", dependencies: ["SpiraExtensionKit", "SpiraControlClient"]),
        .testTarget(name: "PublicAuthorSDKTests", dependencies: ["SpiraExtensionKit", "SpiraExtensionIO"], resources: [.copy("Fixtures")])
    ]
)
