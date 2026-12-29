import Foundation
import XCTest
import SpiraExtensionKit

final class AppearanceTests: XCTestCase {
    func testCompletePaletteContrastAndStrictWireContract() throws {
        let palette = try AppearancePalette(foreground: .init("#ffffff"), background: .init("#000000"))
        XCTAssertEqual(palette.foreground.hex, "#FFFFFF")
        XCTAssertEqual(try JSONDecoder().decode(AppearancePalette.self, from: JSONEncoder().encode(palette)), palette)
        // Adjacent quantized gray values straddle 3:1 against white.
        XCTAssertNoThrow(try AppearancePalette(foreground: .init("#949494"), background: .init("#FFFFFF")))
        XCTAssertThrowsError(try AppearancePalette(foreground: .init("#959595"), background: .init("#FFFFFF")))
        XCTAssertNoThrow(try AppearancePalette(foreground: .init("#FFFFFF"), background: .init("#949494")))
        for text in ["{}", "null", "{\"foreground\":\"#FFFFFF\"}", "{\"foreground\":null,\"background\":\"#000000\"}", "{\"foreground\":\"#FFFFFF\",\"background\":\"#000000\",\"extra\":1}", "{\"foreground\":\"#FFFFFF\",\"background\":\"#FFFFFF\"}"] {
            XCTAssertThrowsError(try JSONDecoder().decode(AppearancePalette.self, from: Data(text.utf8)), text)
        }
        struct OptionalOwner: Decodable {
            let palette: AppearancePalette?
            enum CodingKeys: String, CodingKey { case palette }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                palette = c.contains(.palette) ? try c.decode(AppearancePalette.self, forKey: .palette) : nil
            }
        }
        XCTAssertNil(try JSONDecoder().decode(OptionalOwner.self, from: Data("{}".utf8)).palette)
        XCTAssertThrowsError(try JSONDecoder().decode(OptionalOwner.self, from: Data("{\"palette\":null}".utf8)))
    }

    func testColorHasOneOpaqueCanonicalWireValue() throws {
        let color = try AppearanceColor("#aB09fF")
        XCTAssertEqual(color.hex, "#AB09FF")
        XCTAssertEqual(color, try AppearanceColor("#ab09ff"))
        XCTAssertEqual(Set([color, try AppearanceColor("#AB09FF")]).count, 1)
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(color), as: UTF8.self), "\"#AB09FF\"")
        XCTAssertEqual(try JSONDecoder().decode(AppearanceColor.self, from: Data("\"#ab09Ff\"".utf8)), color)
        for invalid in ["", "AB09FF", "#abc", "#AB09FF00", " #AB09FF", "#AB09FF\n", "#GG0000", "#ＡＢ0000", "transparent", "red"] {
            XCTAssertThrowsError(try AppearanceColor(invalid), invalid)
            XCTAssertThrowsError(try JSONDecoder().decode(AppearanceColor.self, from: JSONEncoder().encode(invalid)), invalid)
        }
        for json in ["null", "42", "{}", "[]"] {
            XCTAssertThrowsError(try JSONDecoder().decode(AppearanceColor.self, from: Data(json.utf8)))
        }
    }

    func testStoredSVGOccurrenceBudgetExactAndOneOver() throws {
        let base = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M0 0"/><!-- --></svg>"#
        func icon(_ size: Int) throws -> ExtensionIcon {
            .svg(try .init(source: base.replacingOccurrences(of: "<!-- -->", with: "<!--" + String(repeating: "x", count: size - base.utf8.count + 1) + "-->")))
        }
        let full = try icon(131072)
        var budget = ExtensionIconBudget()
        try budget.include(nil); try budget.include(.systemSymbol("hand.draw"))
        XCTAssertEqual(budget.usedBytes, 0)
        for _ in 0..<8 { try budget.include(full) }
        XCTAssertEqual(budget.usedBytes, ExtensionIconBudget.maximumBytes)
        XCTAssertThrowsError(try budget.include(try icon(base.utf8.count), path: "disabled.dial.icon")) { error in
            XCTAssertEqual((error as? ExtensionDiagnostic)?.code, "icon_budget_exceeded")
            XCTAssertEqual((error as? ExtensionDiagnostic)?.path, "disabled.dial.icon")
        }
        XCTAssertEqual(budget.usedBytes, ExtensionIconBudget.maximumBytes)
        var oneOver = ExtensionIconBudget()
        for _ in 0..<7 { try oneOver.include(full) }
        try oneOver.include(try icon(131072 - base.utf8.count + 1))
        XCTAssertThrowsError(try oneOver.include(try icon(base.utf8.count)))
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionIcon.self, from: Data(#"{"type":"png","data":"","rendering":"template"}"#.utf8)))
    }
}
