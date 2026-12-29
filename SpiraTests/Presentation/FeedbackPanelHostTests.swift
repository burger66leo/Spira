import AppKit
import SwiftUI
import XCTest

final class FeedbackPanelHostTests: XCTestCase {
    @MainActor func testObservedContentSurvivesUpdatesAndGeometryChangesRebuildIt() {
        _ = NSApplication.shared
        let host = FeedbackPanelHost()
        defer { host.hide() }
        let identity = UUID()
        var constructions = 0
        func content() -> AnyView { constructions += 1; return AnyView(Text("Value")) }
        func plan(_ width: CGFloat) -> FeedbackPresentationPlan {
            .init(component: .init(contentSize: CGSize(width: width, height: 40),
                bodyFrame: CGRect(x: 0, y: 0, width: width, height: 40), interactionAnchor: .zero, focusReference: nil))
        }
        let frame = CGRect(x: -20000, y: -20000, width: 1000, height: 1000)
        let anchor = FeedbackWindowPlacement.Anchor.contentCenter(CGPoint(x: -19500, y: -19500))
        for _ in 0..<100 {
            host.show(plan: plan(100), anchor: anchor, visibleFrame: frame, contentIdentity: identity, content: content())
        }
        XCTAssertEqual(constructions, 1)
        host.show(plan: plan(110), anchor: anchor, visibleFrame: frame, contentIdentity: identity, content: content())
        XCTAssertEqual(constructions, 2)
        host.hide()
        host.show(plan: plan(110), anchor: anchor, visibleFrame: frame, contentIdentity: identity, content: content())
        XCTAssertEqual(constructions, 3)
    }

    @MainActor func testValueBasedContentRemainsReplaceableAtSameSize() {
        _ = NSApplication.shared
        let host = FeedbackPanelHost()
        defer { host.hide() }
        let plan = FeedbackPresentationPlan(component: .init(contentSize: CGSize(width: 100, height: 40),
            bodyFrame: CGRect(x: 0, y: 0, width: 100, height: 40), interactionAnchor: .zero, focusReference: nil))
        var constructions = 0
        func content() -> AnyView { constructions += 1; return AnyView(Text("\(constructions)")) }
        for _ in 0..<2 {
            host.show(plan: plan, anchor: .contentCenter(CGPoint(x: -19500, y: -19500)),
                visibleFrame: CGRect(x: -20000, y: -20000, width: 1000, height: 1000), content: content())
        }
        XCTAssertEqual(constructions, 2)
    }
}
