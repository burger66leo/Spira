import XCTest
import SpiraExtensionKit

final class RaycastEditorDraftTests: XCTestCase {
    private let link = "raycast://extensions/owner/tools/search-items?custom=retained&fallbackText="

    func testInvalidJSONDraftDoesNotReplaceSavedLink() throws {
        var draft = RaycastEditorDraft(link: link)
        draft.argumentsJSON = "{unfinished"
        XCTAssertThrowsError(try draft.replacingOptions(in: link))
        XCTAssertEqual(draft.argumentsJSON, "{unfinished")
        XCTAssertEqual(try RaycastDeeplink(link).original, link)
    }

    func testApplyPreservesUnknownQueryAndEmptyFallback() throws {
        var draft = RaycastEditorDraft(link: link)
        XCTAssertTrue(draft.includesFallbackText)
        draft.argumentsJSON = "{\"query\":\"coffee\"}"
        draft.launchType = "background"
        let updated = try draft.replacingOptions(in: link)
        let parsed = try RaycastDeeplink(updated)
        XCTAssertTrue(updated.contains("custom=retained"))
        XCTAssertEqual(try parsed.launchOptions.argumentsJSON, draft.argumentsJSON)
        XCTAssertEqual(try parsed.launchOptions.fallbackText, "")
        draft.includesFallbackText = false
        XCTAssertNil(try RaycastDeeplink(draft.replacingOptions(in: link)).launchOptions.fallbackText)
    }

    func testSuggestionOnlyAvailableForValidLinks() {
        XCTAssertEqual(RaycastEditorDraft.suggestedName(for: link), "Search Items")
        XCTAssertNil(RaycastEditorDraft.suggestedName(for: "raycast://bad/path"))
    }
}
