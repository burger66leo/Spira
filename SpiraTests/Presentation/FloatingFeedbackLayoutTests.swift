import XCTest

@MainActor final class FloatingFeedbackLayoutTests: XCTestCase {
    func testBothAxesAndStageCountsProtectHeaderAndControlWithMeasuredFrames() {
        var style = FeedbackBackdropStyle.standard
        style.geometry.horizontalExpansion = 0; style.geometry.verticalExpansion = 0
        for axis in [GestureAxis.horizontal, .vertical] {
            for count in [0, 3, 6] {
                let layout = TrackFeedbackLayout(axis: axis, stageCounts: .init(negative: count / 2, positive: (count + 1) / 2))
                let plan = FeedbackPresentationPlan(component: layout.component, backdrop: style)
                guard case let .roundedRectangle(core, _, _) = plan.canvas.focusMask else { return XCTFail("Missing contour") }
                XCTAssertEqual(core.size, layout.contentLayout.occupiedBounds.size)
                XCTAssertEqual(core.offsetBy(dx: plan.canvas.focusRegion!.minX - plan.canvas.contentOrigin.x,
                    dy: plan.canvas.focusRegion!.minY - plan.canvas.contentOrigin.y), layout.contentLayout.occupiedBounds)
                XCTAssertEqual(layout.capsuleFrame.midX, layout.interactionCenter.x)
                XCTAssertEqual(layout.capsuleFrame.midY, layout.interactionCenter.y)
                XCTAssertTrue(layout.capsuleFrame.contains(layout.railFrame))
                let slots = layout.contentLayout
                XCTAssertTrue(slots.occupiedBounds.contains(slots.titleFrame!))
                XCTAssertTrue(slots.occupiedBounds.contains(slots.readoutFrame!))
                XCTAssertEqual(max(slots.titleFrame!.maxY, slots.readoutFrame!.maxY) + TrackFeedbackLayout.headerSpacing,
                               layout.capsuleFrame.minY)
            }
        }
    }
    func testExpansionAndEffectsAreIndependentAcrossComponents() {
        let components = [TrackFeedbackLayout(axis: .horizontal, stageCounts: .init(negative: 0, positive: 0)).component,
                          TrackFeedbackLayout(axis: .vertical, stageCounts: .init(negative: 2, positive: 2)).component, DialFeedbackLayout.component]
        for component in components {
            let before = FeedbackPresentationPlan(component: component)
            var style = before.backdrop; style.geometry.horizontalExpansion = 160
            let wider = FeedbackPresentationPlan(component: component, backdrop: style)
            XCTAssertEqual(wider.canvas.contentSize, before.canvas.contentSize)
            XCTAssertEqual(wider.canvas.focusRegion!.height, before.canvas.focusRegion!.height)
            XCTAssertEqual(wider.canvas.canvasSize.height, before.canvas.canvasSize.height)
            XCTAssertGreaterThan(wider.canvas.focusRegion!.width, before.canvas.focusRegion!.width)
            style.radius = 1000; style.shade = 0.4; style.strength = 0.2
            XCTAssertEqual(FeedbackPresentationPlan(component: component, backdrop: style).canvas, wider.canvas)
        }
    }
    func testZeroExpansionAndFeatherFollowFullContentBounds() {
        let component = TrackFeedbackLayout(axis: .vertical, stageCounts: .init(negative: 0, positive: 0)).component
        var style = FeedbackBackdropStyle.standard
        style.geometry.horizontalExpansion = 0; style.geometry.verticalExpansion = 0
        XCTAssertEqual(FeedbackPresentationPlan(component: component, backdrop: style).canvas.focusRegion!.width, component.focusReference!.width + 300)
        style.geometry.feather = 0
        XCTAssertEqual(FeedbackPresentationPlan(component: component, backdrop: style).canvas.focusRegion!.width, component.focusReference!.width)
    }
    func testCornerRadiusIsClampedByMeasuredCore() {
        var style = FeedbackBackdropStyle.standard; style.geometry.cornerRadius = 1000
        for component in [TrackFeedbackLayout(axis: .horizontal, stageCounts: .init(negative: 0, positive: 0)).component, DialFeedbackLayout.component] {
            let canvas = FeedbackPresentationPlan(component: component, backdrop: style).canvas
            guard case let .roundedRectangle(core, radius, _) = canvas.focusMask else { return XCTFail("Missing contour") }
            XCTAssertEqual(radius, min(core.width, core.height) / 2)
        }
    }
    func testPlacementPreservesAnchorAndClipsOnlyOutsideScreen() {
        let screen = CGRect(x: -1000, y: 20, width: 2000, height: 1400)
        let pointer = CGPoint(x: -200, y: 1100)
        for component in [TrackFeedbackLayout(axis: .horizontal, stageCounts: .init(negative: 3, positive: 3)).component,
                          TrackFeedbackLayout(axis: .vertical, stageCounts: .init(negative: 3, positive: 3)).component, DialFeedbackLayout.component] {
            let plan = FeedbackPresentationPlan(component: component)
            let placed = FeedbackWindowPlacement.resolve(plan: plan, anchor: .interaction(pointer, keepForegroundVisible: true), visibleFrame: screen)
            let clipped = plan.canvas.clipped(to: placed.canvasClip)
            XCTAssertTrue(screen.contains(placed.frame))
            XCTAssertEqual(placed.frame.minX + clipped.contentOrigin.x + component.interactionAnchor.x, pointer.x)
            XCTAssertEqual(placed.frame.maxY - clipped.contentOrigin.y - component.interactionAnchor.y, pointer.y)
        }
    }
    func testEmbeddingAndPointerHostsAgreeWhenAnchorsDescribeSamePosition() {
        let screen = CGRect(x: -800, y: 0, width: 1600, height: 1000)
        let component = TrackFeedbackLayout(axis: .vertical, stageCounts: .init(negative: 1, positive: 2)).component
        let plan = FeedbackPresentationPlan(component: component)
        let center = CGPoint(x: 0, y: 500)
        let pointer = CGPoint(x: center.x + component.interactionAnchor.x - component.contentSize.width / 2,
                              y: center.y + component.contentSize.height / 2 - component.interactionAnchor.y)
        XCTAssertEqual(FeedbackWindowPlacement.resolve(plan: plan, anchor: .contentCenter(center), visibleFrame: screen),
                       FeedbackWindowPlacement.resolve(plan: plan, anchor: .interaction(pointer, keepForegroundVisible: false), visibleFrame: screen))
    }
    func testTapHasNoBackdropAndStateCarriesNoHostClipping() {
        let state = GestureFeedbackState()
        state.track = .init(axis: .horizontal, region: .left, action: nil, position: 0.5, selectedStage: 0, stages: [])
        state.track?.isTap = true
        XCTAssertNil(state.plan().canvas.focusRegion)
        XCTAssertEqual(state.plan().canvas.contentOrigin, .zero)
    }
}
