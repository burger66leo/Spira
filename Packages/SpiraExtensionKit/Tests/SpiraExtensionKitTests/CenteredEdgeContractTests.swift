import Foundation
import XCTest
@testable import SpiraExtensionKit

final class CenteredEdgeContractTests: XCTestCase {
    private func package() -> ExtensionPackage {
        let actions: [ExtensionAction] = [
            .init(id: "left", name: "Left", icon: "rectangle.lefthalf.filled", configuration: .windowCommand(.leftHalf)),
            .init(id: "right", name: "Right", icon: "rectangle.righthalf.filled", configuration: .windowCommand(.rightHalf))
        ]
        let definition = InteractionDefinition.staged([.init(negativeActionID: "left", positiveActionID: "right")])
        let template = ExtensionGesture(id: "halves", title: ["en": "Halves"], summary: ["en": "Halves"], definition: .edge(.init(category: "windows", axis: "horizontal", interaction: definition)))
        return .init(manifest: .init(id: "com.example.halves", title: ["en": "Halves"], guide: ["en": "Swipe to place a window."], version: "1.0.0", author: "Example", license: "MIT", scope: .universal, gestures: ["halves.json"], operations: actions), gestures: [template])
    }

    func testCenteredWindowPackageAndOldVersionRejection() throws {
        let value = package()
        XCTAssertTrue(ExtensionPackageValidator.validate(value).isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(value)), value)
        var old = value
        old.manifest.formatVersion = 11
        old.manifest.apiVersion = 11
        XCTAssertTrue(ExtensionPackageValidator.validate(old).contains { $0.code == "unsupported_format_version" })
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(old)))
    }

    func testUnmigratedEdgeInteractionAndActionAreRejected() throws {
        var value = package()
        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value.gestures[0])) as? [String: Any])
        wire["trigger"] = ["coverage": "wholeEdge", "reference": "contact"]
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionGesture.self, from: JSONSerialization.data(withJSONObject: wire)))
        value = package()
        value.gestures[0].edge.interaction = .continuous(.init(actionID: "left"))
        XCTAssertTrue(ExtensionPackageValidator.validate(value).contains { $0.code == "unsupported_edge_action" })
        value = package()
        value.manifest.operations[0].configuration = .keyboardShortcut(.init(keyCode: 38, modifiers: [], display: "J"))
        XCTAssertTrue(ExtensionPackageValidator.validate(value).isEmpty)
    }
    func testSegmentedStagesAcceptAllPortableOneShotOperationsAndRejectScalar() {
        let commands: [ExtensionActionConfiguration] = [
            .windowCommand(.leftHalf), .keyboardShortcut(.init(keyCode: 38, modifiers: [], display: "J")),
            .launchApplication(bundleIdentifier: "com.apple.finder"), .openURL("https://example.com"),
            .macOSShortcut(shortcutName: "Example"), .raycastCommand(deeplink: "raycast://extensions/raycast/tools/search"),
            .localCommand(executable: "/usr/bin/printf", arguments: ["%s", "example"])
        ]
        for command in commands {
            var value = package(); value.manifest.operations[0].configuration = command
            XCTAssertTrue(ExtensionPackageValidator.validate(value).isEmpty, command.type)
        }
        for scalar: ExtensionActionConfiguration in [.volume, .brightness] {
            var value = package(); value.manifest.operations[0].configuration = scalar
            XCTAssertTrue(ExtensionPackageValidator.validate(value).contains { $0.code == "capability_mismatch" }, scalar.type)
        }
    }
    func testContinuousVolumeIsAcceptedAndBrightnessRemainsDeferred() throws {
        var value = package()
        value.manifest.operations = [.init(id: "volume", name: "Volume", icon: "speaker", configuration: .volume)]

        value.gestures[0].edge.interaction = .continuous(.init(actionID: "volume"))
        XCTAssertTrue(ExtensionPackageValidator.validate(value).isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(value)), value)
        value.manifest.operations[0].configuration = .brightness
        XCTAssertTrue(ExtensionPackageValidator.validate(value).contains { $0.code == "unsupported_edge_action" })
    }
    func testFixedCenterCannotBeAuthoredAsAParameter() {
        XCTAssertFalse(GestureParameterRegistry.applicable(to: "staged").contains { $0.id == .regionCenter })
        for center in [0.5, 0.7] {
            let patch = GestureParameterPatch(values: [.regionCenter: .number(center)])
            XCTAssertEqual(GestureParameterRegistry.validate(patch, mode: "staged").first?.code, "parameter_not_applicable")
        }
    }

}

private extension ExtensionGesture {
    var edge: ExtensionEdgeDefinition {
        get { guard case .edge(let edge) = definition else { preconditionFailure("Expected Edge fixture") }; return edge }
        set { definition = .edge(newValue) }
    }
}
