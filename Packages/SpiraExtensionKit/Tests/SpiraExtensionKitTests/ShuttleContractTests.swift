import Foundation
import XCTest
@testable import SpiraExtensionKit

final class ShuttleContractTests: XCTestCase {
    private func package() -> ExtensionPackage {
        let operations: [ExtensionAction] = zip(["reverse", "stop", "forward"], [38, 40, 37]).map { id, code in
                    .init(id: id, name: id, icon: "play", configuration: .keyboardShortcut(.init(keyCode: UInt16(code), modifiers: [], display: id)))
                  }
        return .init(manifest: .init(id: "com.example.resolve", title: ["en": "Resolve"], guide: ["en": "Swipe to shuttle playback."], version: "1.0.0", author: "Example", license: "MIT", scope: .universal, gestures: ["shuttle.json"], operations: operations), gestures: [
            .init(id: "shuttle", title: ["en": "Shuttle"], summary: ["en": "Shuttle"], definition: .edge(.init(category: "automation", axis: "horizontal", interaction: .shuttle(.init(reverseActionID: "reverse", stopActionID: "stop", forwardActionID: "forward")))))])
    }
    func testShuttleIsCommandSessionWithStrictPortableRoundTrip() throws {
        let p = package()
        XCTAssertTrue(ExtensionPackageValidator.validate(p).isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(p)), p)
        let contract = p.gestures[0].edge.interaction.behaviorContract(trigger: .init())
        XCTAssertEqual(contract.route, .shuttleControl)
        XCTAssertEqual(contract.target, .command)
        XCTAssertEqual(contract.commitPolicy, .stopOnRelease)
        XCTAssertFalse(contract.requiresValueSession)
        XCTAssertTrue(ActionRegistry.descriptor(.keyboardShortcut).supportedRoutes.contains(.shuttleControl))
        XCTAssertFalse(ActionRegistry.descriptor(.shellCommand).supportedRoutes.contains(.shuttleControl))
        for extra in ["\"valueMapping\":{}", "\"stopActionID\":null", "\"delay\":0.01"] {
            let wire = "{\"reverseActionID\":\"reverse\",\"forwardActionID\":\"forward\",\(extra)}"
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionShuttleControl.self, from: Data(wire.utf8)))
        }
    }
    func testMissingDisabledAliasedAndScalarCommandsReject() {
        var p = package(); p.manifest.operations.removeLast()
        XCTAssertTrue(ExtensionPackageValidator.validate(p).contains { $0.code == "invalid_action_reference" })
        p = package(); p.manifest.operations[0].isEnabled = false
        XCTAssertTrue(ExtensionPackageValidator.validate(p).contains { $0.code == "disabled_action_reference" })
        p = package(); p.manifest.operations[2].configuration = .keyboardShortcut(.init(keyCode: 38, modifiers: [], display: "Different label"))
        XCTAssertTrue(ExtensionPackageValidator.validate(p).contains { $0.code == "invalid_shuttle_commands" })
        p = package(); p.manifest.operations[0].configuration = .volume
        XCTAssertTrue(ExtensionPackageValidator.validate(p).contains { $0.code == "capability_mismatch" })
        p = package(); p.gestures[0].edge.interaction = .shuttle(.init(reverseActionID: "stop", stopActionID: "stop", forwardActionID: "forward"))
        XCTAssertTrue(ExtensionPackageValidator.validate(p).contains { $0.code == "invalid_shuttle_commands" })
    }
    func testDistanceAndTriggerConstraintsReject() throws {
        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(package().gestures[0])) as? [String: Any])
        wire["trigger"] = ["activation": "tap", "tapActionID": "stop"]
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionGesture.self, from: JSONSerialization.data(withJSONObject: wire)))
    }
}

private extension ExtensionGesture {
    var edge: ExtensionEdgeDefinition {
        get { guard case .edge(let edge) = definition else { preconditionFailure("Expected Edge fixture") }; return edge }
        set { definition = .edge(newValue) }
    }
}
