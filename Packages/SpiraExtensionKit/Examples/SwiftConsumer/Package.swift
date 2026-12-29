// swift-tools-version: 6.4
import PackageDescription
let package = Package(name: "AuthorConsumer", platforms: [.macOS("26.0")], dependencies: [.package(name: "SpiraExtensionKit", path: "../..")], targets: [
    .executableTarget(name: "Consumer", dependencies: [.product(name: "SpiraExtensionKit", package: "SpiraExtensionKit"), .product(name: "SpiraExtensionIO", package: "SpiraExtensionKit")])
], swiftLanguageModes: [.v5])
