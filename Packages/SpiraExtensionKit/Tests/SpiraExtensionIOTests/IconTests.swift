import Foundation
import SpiraExtensionIO
import XCTest
import SpiraExtensionKit

final class IconTests: XCTestCase {
    private var fixture: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Examples/CustomIcons") }
    func testSVGAndPackagePairSurvivePortableRoundTrip() throws {
        var package = try ExtensionPackageLoader.load(from: fixture)
        XCTAssertTrue(ExtensionPackageValidator.validate(package).isEmpty)
        guard case .svg(let icon) = package.manifest.operations[0].icon else { return XCTFail("Expected SVG") }
        XCTAssertEqual(try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(package)), package)
        package.manifest.palette = try .init(foreground: .init("#FFFFFF"), background: .init("#503080"))
        package.manifest.icon = "shippingbox"
        package.gestures[0].icon = .svg(icon)
        XCTAssertEqual(try package.content().gestures[0].definition.icon, .svg(icon))
        XCTAssertEqual(try JSONDecoder().decode(ExtensionPackage.self, from: JSONEncoder().encode(package)), package)
        package.gestures[0].icon = " "
        XCTAssertTrue(ExtensionPackageValidator.validate(package).contains { $0.path == "gestures.0.icon" })
    }
    func testRetiredWrappersItemPalettesAndExplicitNullsReject() throws {
        let package = try ExtensionPackageLoader.load(from: fixture)
        let bytes = try JSONEncoder().encode(package)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        for field in ["appearance", "color", "icon", "palette"] {
            var value = root; var manifest = value["manifest"] as! [String: Any]
            manifest[field] = field == "appearance" ? ["icon":"star.fill"] : NSNull()
            value["manifest"] = manifest
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionPackage.self,from:JSONSerialization.data(withJSONObject:value)),field)
        }
        for field in ["appearance", "palette", "color", "icon"] {
            var value = root; var manifest = value["manifest"] as! [String: Any]
            var actions = manifest["operations"] as! [[String: Any]]
            actions[0][field] = field == "icon" ? NSNull() : ["foreground":"#FFFFFF","background":"#000000"]
            manifest["operations"] = actions; value["manifest"] = manifest
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionPackage.self,from:JSONSerialization.data(withJSONObject:value)),field)
        }
    }
    func testFileAdmissionRejectsUnsafeNonUTF8OversizedAndUnsupportedArt() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("icon.svg")
        let source = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M0 0H24V24Z"/></svg>"#
        try Data(source.utf8).write(to: file)
        XCTAssertEqual(try ExtensionSVGIcon.load(from: file).source, source)
        let bom = Data([0xEF,0xBB,0xBF]) + Data(source.utf8)
        try bom.write(to: file)
        XCTAssertEqual(Data(try ExtensionSVGIcon.load(from:file).source.utf8),bom)
        let link = root.appendingPathComponent("linked.svg")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        XCTAssertThrowsError(try ExtensionSVGIcon.load(from: link))
        XCTAssertThrowsError(try ExtensionSVGIcon.load(from: root))
        XCTAssertThrowsError(try ExtensionSVGIcon.load(from: URL(string: "https://example.invalid/icon.svg")!))
        for data in [Data([0xFF,0xFE]), Data(repeating: 32,count:131073), Data("<svg/>".utf8), Data(#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect/></svg>"#.utf8)] {
            try data.write(to: file); XCTAssertThrowsError(try ExtensionSVGIcon.load(from: file))
        }
    }
}
