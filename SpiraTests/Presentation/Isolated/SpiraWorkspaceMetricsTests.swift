import XCTest

final class SpiraWorkspaceMetricsTests: XCTestCase {
    func testSupportedViewportMatrixPreservesColumnAndCanvasBounds() {
        for width in [1024.0, 1100, 1180, 1360, 1440, 1920] {
            for height in [700.0, 740, 800, 900, 1080] {
                let metrics = SpiraWorkspaceMetrics(size: CGSize(width: width, height: height))
                XCTAssertTrue((180...220).contains(metrics.sidebarWidth))
                XCTAssertTrue((320...360).contains(metrics.detailWidth))
                XCTAssertGreaterThanOrEqual(metrics.contentWidth, 500)
                XCTAssertLessThanOrEqual(metrics.canvasWidth, metrics.contentWidth - 2 * metrics.contentPadding)
                XCTAssertLessThanOrEqual(metrics.canvasWidth, 520)
                XCTAssertTrue((0.84...1).contains(metrics.dialScale))
            }
        }
    }

    func testShortWindowCompactsDrawingWithoutChangingControlSizes() {
        let short = SpiraWorkspaceMetrics(size: CGSize(width: 1360, height: 700))
        let tall = SpiraWorkspaceMetrics(size: CGSize(width: 1360, height: 900))
        XCTAssertTrue(short.isCompact)
        XCTAssertFalse(tall.isCompact)
        XCTAssertLessThan(short.dialScale, tall.dialScale)
        XCTAssertLessThan(short.contentSpacing, tall.contentSpacing)
    }

    func testExplicitColumnOverridesAreHonored() {
        let metrics = SpiraWorkspaceMetrics(size: CGSize(width: 1180, height: 800), sidebarWidth: 200, detailWidth: 340)
        XCTAssertEqual(metrics.sidebarWidth, 200)
        XCTAssertEqual(metrics.detailWidth, 340)
        XCTAssertEqual(metrics.contentWidth, 638)
    }

    func testSingleColumnWorkspaceUsesTheFullContentWidth() {
        for size in [SpiraWorkspaceMetrics.minimumContentSize, SpiraWorkspaceMetrics.defaultContentSize] {
            let metrics = SpiraWorkspaceMetrics(size: size, hasSidebar: false, hasDetail: false)
            XCTAssertEqual(metrics.sidebarWidth, 0)
            XCTAssertEqual(metrics.detailWidth, 0)
            XCTAssertEqual(metrics.contentWidth, size.width)
        }
    }

    func testTwoColumnWorkspacesReserveOnlyTheirVisibleColumnAndSeparator() {
        let size = SpiraWorkspaceMetrics.defaultContentSize
        let sidebarOnly = SpiraWorkspaceMetrics(size: size, hasDetail: false)
        XCTAssertEqual(sidebarOnly.detailWidth, 0)
        XCTAssertEqual(sidebarOnly.contentWidth, size.width - sidebarOnly.sidebarWidth - 1)

        let detailOnly = SpiraWorkspaceMetrics(size: size, hasSidebar: false)
        XCTAssertEqual(detailOnly.sidebarWidth, 0)
        XCTAssertEqual(detailOnly.contentWidth, size.width - detailOnly.detailWidth - 1)
    }
}
