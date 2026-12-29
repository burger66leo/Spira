import XCTest

final class FeedbackCanvasGeometryTests: XCTestCase {
    private func rectangle(_ size: CGSize, style: FeedbackBackdropStyle = .standard) -> FeedbackPresentationPlan {
        .init(component: .init(contentSize: size, bodyFrame: CGRect(origin: .zero, size: size),
            interactionAnchor: CGPoint(x: size.width / 2, y: size.height / 2),
            focusReference: CGRect(origin: .zero, size: size)), backdrop: style)
    }
    func testBackgroundReservesSpaceWithoutChangingForeground() {
        let plan = rectangle(CGSize(width: 340, height: 132))
        XCTAssertEqual(plan.canvas.contentSize, plan.component.contentSize)
        XCTAssertEqual(plan.canvas.canvasSize, CGSize(width: 676, height: 468))
        XCTAssertEqual(plan.canvas.contentOrigin, CGPoint(x: 168, y: 168))
    }

    func testOptionalSlotsCollapseAndAccessoryExtendsCoverageWithoutMovingControl() {
        let control = CGRect(x: 8, y: 64, width: 324, height: 60)
        let anchor = CGPoint(x: control.midX, y: control.midY)
        let empty = FeedbackContentLayout(contentSize: CGSize(width: 340, height: 132), controlFrame: control,
            interactionAnchor: anchor, arrangement: .inline, slots: [])
        XCTAssertNil(empty.titleFrame); XCTAssertNil(empty.readoutFrame); XCTAssertNil(empty.accessoryFrame)
        XCTAssertEqual(empty.occupiedBounds, control)
        let all = FeedbackContentLayout(contentSize: empty.contentSize, controlFrame: control,
            interactionAnchor: anchor, arrangement: .inline, slots: [.title, .readout, .accessory])
        XCTAssertEqual(all.controlFrame, control); XCTAssertEqual(all.interactionAnchor, anchor)
        XCTAssertEqual(all.titleFrame!.maxX + FeedbackContentLayout.spacing, all.readoutFrame!.minX)
        XCTAssertTrue(all.occupiedBounds.contains(all.accessoryFrame!))
        XCTAssertEqual(all.contentSize.height, all.accessoryFrame!.maxY + 8)
        let readoutOnly = FeedbackContentLayout(contentSize: empty.contentSize, controlFrame: control,
            interactionAnchor: anchor, arrangement: .stacked, slots: [.readout])
        XCTAssertNil(readoutOnly.titleFrame)
        XCTAssertEqual(readoutOnly.readoutFrame!.maxY + FeedbackContentLayout.spacing, control.minY)
    }

    func testAcceptedTrackAndDialDefaults() {
        let style = FeedbackBackdropStyle.standard
        XCTAssertEqual(style.radius, 8); XCTAssertEqual(style.geometry.horizontalExpansion, 10)
        XCTAssertEqual(style.geometry.verticalExpansion, 10); XCTAssertEqual(style.geometry.cornerRadius, 50)
        XCTAssertEqual(style.geometry.feather, 150); XCTAssertEqual(style.strength, 1); XCTAssertEqual(style.shade, 0)
        let dial = FeedbackBackdropStyle.dial
        XCTAssertEqual(dial.radius, 8); XCTAssertEqual(dial.geometry.horizontalExpansion, 10)
        XCTAssertEqual(dial.geometry.verticalExpansion, 10); XCTAssertEqual(dial.geometry.cornerRadius, 120)
        XCTAssertEqual(dial.geometry.offsetX, 8); XCTAssertEqual(dial.geometry.offsetY, -8)
        XCTAssertEqual(dial.geometry.feather, 150); XCTAssertEqual(dial.strength, 1); XCTAssertEqual(dial.shade, 0)
    }

    func testDialAlignmentUsesVisibleContentAndOffsetNeverMovesPointer() {
        for appearance in RingAppearance.allCases {
            for above in [true, false] {
                let component = DialFeedbackLayout.component(appearance: appearance, labelAbove: above)
                let baseline = FeedbackPresentationPlan(component: component, backdrop: .dial)
                for count in 1...DialSelection.maxStep {
                    for position in 0...count {
                        let point = BubbleLayout.point(for: Double(position), reveal: 1, appearance: appearance, actionCount: count)
                        XCTAssertTrue(component.focusReference!.contains(point))
                    }
                }
                for travel in [0.0, 0.5, 1.0] {
                    XCTAssertTrue(component.focusReference!.contains(BubbleLayout.pointerPoint(forTravel: travel, reveal: 1, appearance: appearance)))
                }
                XCTAssertTrue(component.focusReference!.contains(DialFeedbackLayout.center))
                var changed = FeedbackBackdropStyle.dial
                changed.geometry.offsetX = 40; changed.geometry.offsetY = -30
                let moved = FeedbackPresentationPlan(component: component, backdrop: changed)
                XCTAssertEqual(moved.component.interactionAnchor, baseline.component.interactionAnchor)
                func core(_ plan: FeedbackPresentationPlan) -> CGRect {
                    guard case let .roundedRectangle(rect, _, _) = plan.canvas.focusMask else { XCTFail("Missing rounded field"); return .zero }
                    return rect.offsetBy(dx: plan.canvas.focusRegion!.minX - plan.canvas.contentOrigin.x,
                                         dy: plan.canvas.focusRegion!.minY - plan.canvas.contentOrigin.y)
                }
                XCTAssertEqual(core(moved), core(baseline).offsetBy(dx: 32, dy: -22))
            }
        }
    }

    func testScreenBoundaryClampingIsAnExplicitHostPolicy() {
        let plan = rectangle(CGSize(width: 340, height: 132))
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let pointer = CGPoint(x: 0, y: 0)
        let clamp = FeedbackWindowPlacement.resolve(plan: plan, anchor: .interaction(pointer, keepForegroundVisible: true), visibleFrame: screen)
        let clipped = plan.canvas.clipped(to: clamp.canvasClip)
        XCTAssertEqual(clamp.frame.minX + clipped.contentOrigin.x, 0)
        XCTAssertEqual(clamp.frame.maxY - clipped.contentOrigin.y - clipped.contentSize.height, 0)
        let fixed = FeedbackWindowPlacement.resolve(plan: plan, anchor: .interaction(pointer, keepForegroundVisible: false), visibleFrame: screen)
        XCTAssertNotEqual(fixed, clamp)
    }


    func testOffscreenWindowHasEmptyPlacementInsteadOfInvalidCoordinates() {
        let plan = rectangle(CGSize(width: 340, height: 132))
        let result = FeedbackWindowPlacement.resolve(plan: plan, anchor: .contentCenter(CGPoint(x: -9000, y: -9000)),
            visibleFrame: CGRect(x: 0, y: 0, width: 1000, height: 800))
        XCTAssertEqual(result.frame, .zero); XCTAssertEqual(result.canvasClip, .zero)
    }
}
