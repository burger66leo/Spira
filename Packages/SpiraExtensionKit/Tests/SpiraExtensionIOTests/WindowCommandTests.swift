import SpiraExtensionIO
import XCTest
@testable import SpiraExtensionKit

final class WindowCommandTests: XCTestCase {
    func testNativeCommandsAreTheOnlyWindowAPI() throws {
        XCTAssertEqual(ExtensionWindowCommand.allCases.count, 19)
        for command in ExtensionWindowCommand.allCases {
            let action = ExtensionActionConfiguration.windowCommand(command)
            XCTAssertEqual(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: JSONEncoder().encode(action)), action)
            XCTAssertEqual(action.diagnostics(), [])
        }
        let native = ActionRegistry.descriptor(.windowCommand)
        XCTAssertEqual(native.minimumPackageVersion, 17)
        XCTAssertEqual(native.setupRequirement, .accessibilityWindow)
        XCTAssertEqual(native.completionSemantics, .effectObserved)
        for wire in [#"{"type":"windowCommand","command":"first-third"}"#,
                     #"{"type":"windowCommand","command":"left-half","provider":"rectangle"}"#,
                     #"{"type":"windowLayout","layout":"leftHalf"}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: Data(wire.utf8)))
        }
    }
    func testCustomLayoutContractRoundTripsAndRejectsInvalidOrUnknownFields() throws {
        let source = ExtensionActionConfiguration.windowLayout(.init(width: 0.65, height: 0.85, horizontal: .right, vertical: .bottom, margin: 16))
        let data = try JSONEncoder().encode(source)
        XCTAssertEqual(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: data), source)
        XCTAssertEqual(source.diagnostics(), [])
        let descriptor = ActionRegistry.descriptor(.windowLayout)
        XCTAssertEqual(descriptor.completionSemantics, .effectObserved)
        XCTAssertEqual(descriptor.setupRequirement, .accessibilityWindow)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for (key, value) in [("width", 0.09), ("width", 1.01), ("height", 0.0), ("margin", -1.0), ("margin", 129.0)] {
            var invalid = object
            var layout = invalid["layout"] as! [String: Any]; layout[key] = value; invalid["layout"] = layout
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: JSONSerialization.data(withJSONObject: invalid)))
        }
        for key in ["width", "height", "horizontal", "vertical", "margin"] {
            var invalid = object
            var layout = invalid["layout"] as! [String: Any]; layout.removeValue(forKey: key); invalid["layout"] = layout
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: JSONSerialization.data(withJSONObject: invalid)))
        }
        var invalid = object
        var layout = invalid["layout"] as! [String: Any]; layout["displayID"] = 7; invalid["layout"] = layout
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: JSONSerialization.data(withJSONObject: invalid)))
        for value in [Double.nan, .infinity, -1, 0, 1.1] {
            XCTAssertFalse(ExtensionActionConfiguration.windowLayout(.init(width: value)).diagnostics().isEmpty)
        }
    }
    func testNativeRequiresSupportedMatchingPackageVersion() throws {
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var package = try ExtensionPackageLoader.load(from: checkout.appendingPathComponent("Spira/Resources/Extensions/windows"))
        let canonical = package
        XCTAssertEqual(ExtensionPackageValidator.validate(canonical), [])
        for version in Array(1...16) + [18] {
            package.manifest.formatVersion = version; package.manifest.apiVersion = version
            XCTAssertTrue(ExtensionPackageValidator.validate(package).contains { $0.code == "unsupported_format_version" })
        }
        package = canonical
        XCTAssertEqual(ExtensionPackageValidator.validate(package), [])
        package.manifest.apiVersion = 4
        XCTAssertTrue(ExtensionPackageValidator.validate(package).contains { $0.code == "unsupported_api_version" })
    }
}
