import AppKit
import XCTest

final class FeedbackFocusMaskTests: XCTestCase {
    private func alpha(_ image: CGImage, x: Int, y: Int) -> CGFloat {
        NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y)!.alphaComponent
    }
    func testOriginalDialCoreIsFullyCoveredAndOuterFieldFades() {
        let image = FeedbackFocusMaskRenderer.image(mask: .roundedRectangle(protectedRect: CGRect(x: 100, y: 100, width: 300, height: 230), cornerRadius: 50, fade: 100), size: CGSize(width: 500, height: 430), strength: 1)!
        XCTAssertGreaterThan(alpha(image, x: 250, y: 215), 0.99)
        XCTAssertGreaterThan(alpha(image, x: 280, y: 215), 0.99)
        XCTAssertLessThan(alpha(image, x: 1, y: 1), 0.02)
    }
    func testEdgeProtectionIsCompleteWhileOnlyFeatherFades() {
        let mask = FeedbackFocusMask.roundedRectangle(protectedRect: CGRect(x: 100, y: 100, width: 200, height: 80), cornerRadius: 20, fade: 100)
        let image = FeedbackFocusMaskRenderer.image(mask: mask, size: CGSize(width: 400, height: 280), strength: 1)!
        XCTAssertGreaterThan(alpha(image, x: 200, y: 140), 0.99)
        XCTAssertGreaterThan(alpha(image, x: 105, y: 140), 0.99)
        let midway = alpha(image, x: 50, y: 140)
        XCTAssertGreaterThan(midway, 0.1); XCTAssertLessThan(midway, 0.8)
        XCTAssertLessThan(alpha(image, x: 0, y: 140), 0.02)
    }
    func testExplicitCoverageAndZeroFeatherRemainIndependent() {
        let mask = FeedbackFocusMask.roundedRectangle(protectedRect: CGRect(x: 0, y: 0, width: 200, height: 100), cornerRadius: 50, fade: 0)
        let image = FeedbackFocusMaskRenderer.image(mask: mask, size: CGSize(width: 200, height: 100), strength: 0.4)!
        XCTAssertEqual(alpha(image, x: 100, y: 50), 0.4, accuracy: 0.01)
        XCTAssertLessThan(alpha(image, x: 0, y: 0), 0.02)
    }
    func testCornerRadiusChangesCornerCoverageWithoutWeakeningCenter() {
        let rect = CGRect(x: 0, y: 0, width: 200, height: 100)
        let square = FeedbackFocusMaskRenderer.image(mask: .roundedRectangle(protectedRect: rect, cornerRadius: 0, fade: 0), size: rect.size, strength: 1)!
        let rounded = FeedbackFocusMaskRenderer.image(mask: .roundedRectangle(protectedRect: rect, cornerRadius: 32, fade: 0), size: rect.size, strength: 1)!
        XCTAssertGreaterThan(alpha(square, x: 2, y: 2), 0.99)
        XCTAssertLessThan(alpha(rounded, x: 2, y: 2), 0.02)
        XCTAssertGreaterThan(alpha(rounded, x: 100, y: 50), 0.99)
    }

    func testLargeLabMasksAreBoundedWithoutDroppingProtectedCore() {
        let tuning = FeedbackBackdropStyle(radius: 1000, geometry: .init(horizontalExpansion: 1000, verticalExpansion: 1000, feather: 1000), strength: 1, shade: 0)
        let layout = FeedbackPresentationPlan(component: DialFeedbackLayout.component, backdrop: tuning).canvas
        let image = FeedbackFocusMaskRenderer.image(mask: layout.focusMask, size: layout.focusRegion!.size, strength: 1)!
        XCTAssertLessThanOrEqual(image.width, 1024); XCTAssertLessThanOrEqual(image.height, 1024)
        XCTAssertGreaterThan(alpha(image, x: image.width / 2, y: image.height / 2), 0.99)
        var changed = tuning; changed.geometry.feather = 0
        XCTAssertNotEqual(FeedbackPresentationPlan(component: DialFeedbackLayout.component, backdrop: changed).canvas, layout)
        changed = tuning; changed.geometry.horizontalExpansion = 0
        XCTAssertNotEqual(FeedbackPresentationPlan(component: DialFeedbackLayout.component, backdrop: changed).canvas, layout)
    }
}
