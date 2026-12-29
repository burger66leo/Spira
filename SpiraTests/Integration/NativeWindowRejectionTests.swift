import XCTest
import SpiraExtensionKit

/// Retired window providers and documents are rejected, never converted.
final class NativeWindowRejectionTests: XCTestCase {
    func testSDKAndNativeReadersRejectAllRectangleCommands() {
        for command in ["first-third", "left-half", "first-two-thirds", "last-third", "right-half", "last-two-thirds", "top-half", "bottom-half", "maximize", "restore"] {
            let bytes = Data("{\"type\":\"rectangleCommand\",\"command\":\"\(command)\"}".utf8)
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: bytes))
            XCTAssertThrowsError(try JSONDecoder().decode(ActionConfiguration.self, from: bytes))
        }
        XCTAssertFalse(ActionKind.allCases.map(\.rawValue).contains("rectangleCommand"))
        XCTAssertFalse(ActionRegistry.packageDescriptors.map(\.discoveryObject).contains { $0["type"] as? String == "rectangleCommand" })
        XCTAssertNil(AppPackageResources.initialGestures.first { $0.reference.source.packageID == "spira.rectangle" })
    }

    func testRectangleActionsRejectInCurrentDocumentsIncludingInactiveActions() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var document = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(SpiraConfiguration.demo)) as? [String: Any])
        var profiles = document["profiles"] as! [[String: Any]]
        var dial = (profiles[0]["dial"] as! [String: Any])["settings"] as! [String: Any]
        var action = (dial["localActions"] as! [[String: Any]])[0]
        action["configuration"] = ["type": "rectangleCommand", "command": "left-half"]
        action["isEnabled"] = false
        for enabled in [false, true] {
            var rejected = document
            action["isEnabled"] = enabled
            dial["localActions"] = [action]; profiles[0]["dial"] = ["mode": "custom", "settings": dial]
            rejected["profiles"] = profiles
            let bytes = try JSONSerialization.data(withJSONObject: rejected)
            XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: bytes))
            let url = root.appendingPathComponent("config.json")
            try bytes.write(to: url)
            let store = ConfigurationStore(fileURL: url)
            XCTAssertNotNil(store.loadError)
            XCTAssertEqual(try Data(contentsOf: url), bytes)
        }
    }
}
