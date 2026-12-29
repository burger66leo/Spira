import XCTest
import SpiraExtensionKit

final class WindowGeometryTests: XCTestCase {
    func testCustomLayoutsRespectStageReservationMarginsAlignmentAndPixelScale() throws {
        for size in [CGSize(width: 1440, height: 900), CGSize(width: 900, height: 1440)] {
            for scale in [1.0, 2.0] {
                let desktop = CGRect(origin: CGPoint(x: -1600, y: -800), size: size)
                let work = NativeWindowWorkArea.frame(desktop, stageEnabled: true, stripShown: true, side: .left)
                let display = WindowGeometry.Display(id: 1, frame: desktop, visibleFrame: work, scale: scale)
                for horizontal in ExtensionWindowLayout.Horizontal.allCases {
                    for vertical in ExtensionWindowLayout.Vertical.allCases {
                        let layout = ExtensionWindowLayout(width: 0.65, height: 0.85, horizontal: horizontal, vertical: vertical, margin: 16)
                        let target = try XCTUnwrap(WindowGeometry.frame(for: layout, display: display))
                        let inset = work.insetBy(dx: 16, dy: 16)
                        XCTAssertTrue(inset.contains(target))
                        XCTAssertEqual(target.width, floor(inset.width * 0.65 * scale + 0.0001) / scale)
                        XCTAssertEqual(target.height, floor(inset.height * 0.85 * scale + 0.0001) / scale)
                        if horizontal == .left { XCTAssertEqual(target.minX, inset.minX) }
                        if horizontal == .right { XCTAssertEqual(target.maxX, inset.maxX) }
                        if horizontal == .center { XCTAssertEqual(target.midX, inset.midX, accuracy: 0.5 / scale) }
                        if vertical == .top { XCTAssertEqual(target.minY, inset.minY) }
                        if vertical == .bottom { XCTAssertEqual(target.maxY, inset.maxY) }
                        if vertical == .center { XCTAssertEqual(target.midY, inset.midY, accuracy: 0.5 / scale) }
                    }
                }
            }
        }
        let fractionalArea = CGRect(x: 0.13, y: 20.13, width: 999.73, height: 899.73)
        let fractionalDisplay = WindowGeometry.Display(id: 1, frame: fractionalArea, visibleFrame: fractionalArea, scale: 2)
        let fractionalTarget = try XCTUnwrap(WindowGeometry.frame(for: ExtensionWindowLayout(width: 1, horizontal: .center, margin: 0.17), display: fractionalDisplay))
        XCTAssertTrue(fractionalArea.insetBy(dx: 0.17, dy: 0.17).contains(fractionalTarget))
        let tiny = CGRect(x: 0, y: 0, width: 100, height: 100)
        XCTAssertNil(WindowGeometry.frame(for: ExtensionWindowLayout(margin: 128), display: .init(id: 1, frame: tiny, visibleFrame: tiny, scale: 1)))
    }



    func testStageManagerSideFollowsDockAndReadingDirection() {
        XCTAssertEqual(NativeWindowWorkArea.side(dockOrientation: "left", rightToLeft: false), .right)
        XCTAssertEqual(NativeWindowWorkArea.side(dockOrientation: "right", rightToLeft: true), .left)
        XCTAssertEqual(NativeWindowWorkArea.side(dockOrientation: "bottom", rightToLeft: false), .left)
        XCTAssertEqual(NativeWindowWorkArea.side(dockOrientation: nil, rightToLeft: true), .right)
    }
    func testStageManagerReservesTheConfiguredSideWithoutChangingVerticalWorkArea() {
        let visible = CGRect(x: -1200, y: 25, width: 1200, height: 925)
        XCTAssertEqual(NativeWindowWorkArea.frame(visible, stageEnabled: true, stripShown: true, side: .left),
                       CGRect(x: -1010, y: 25, width: 1010, height: 925))
        XCTAssertEqual(NativeWindowWorkArea.frame(visible, stageEnabled: true, stripShown: true, side: .right),
                       CGRect(x: -1200, y: 25, width: 1010, height: 925))
        for flags in [(false, true), (true, false), (false, false)] {
            XCTAssertEqual(NativeWindowWorkArea.frame(visible, stageEnabled: flags.0, stripShown: flags.1, side: .left), visible)
        }
        let small = CGRect(x: 0, y: 0, width: 300, height: 400)
        XCTAssertEqual(NativeWindowWorkArea.frame(small, stageEnabled: true, stripShown: true, side: .left), small)
    }

    func testQuartersAndCenteredColumnsKeepFixedAxesOnPortraitAndLandscapeDisplays() throws {
        for size in [CGSize(width: 1201, height: 901), CGSize(width: 901, height: 1521)] {
            for scale in [1.0, 2.0] {
                let visible = CGRect(origin: CGPoint(x: -1400, y: -800), size: size)
                let display = WindowGeometry.Display(id: 1, frame: visible, visibleFrame: visible, scale: scale)
                let tl = try XCTUnwrap(WindowGeometry.frame(for: .topLeftQuarter, display: display))
                let tr = try XCTUnwrap(WindowGeometry.frame(for: .topRightQuarter, display: display))
                let bl = try XCTUnwrap(WindowGeometry.frame(for: .bottomLeftQuarter, display: display))
                let br = try XCTUnwrap(WindowGeometry.frame(for: .bottomRightQuarter, display: display))
                XCTAssertEqual(tl.minX, visible.minX); XCTAssertEqual(tl.minY, visible.minY)
                XCTAssertEqual(tr.maxX, visible.maxX); XCTAssertEqual(tr.minY, visible.minY)
                XCTAssertEqual(bl.minX, visible.minX); XCTAssertEqual(bl.maxY, visible.maxY)
                XCTAssertEqual(br.maxX, visible.maxX); XCTAssertEqual(br.maxY, visible.maxY)
                for rect in [tl, tr, bl, br] {
                    XCTAssertTrue(visible.contains(rect))
                    XCTAssertEqual(rect.width, floor(visible.width * scale / 2) / scale)
                    XCTAssertEqual(rect.height, floor(visible.height * scale / 2) / scale)
                }
                for command in [ExtensionWindowCommand.centerThird, .centerHalf] {
                    let rect = try XCTUnwrap(WindowGeometry.frame(for: command, display: display))
                    XCTAssertEqual(rect.height, visible.height)
                    XCTAssertEqual(rect.midX, visible.midX, accuracy: 0.5 / scale)
                    XCTAssertEqual(rect.minY, visible.minY)
                    XCTAssertTrue(visible.contains(rect))
                }
            }
        }
    }
    func testCenterPreservesSizeIncludingOversizedWindowsAndRequiresAnActualFrame() throws {
        let display = WindowGeometry.Display(id: 1, frame: CGRect(x: 0, y: 0, width: 1000, height: 900),
            visibleFrame: CGRect(x: 0, y: 25, width: 1000, height: 800), scale: 2)
        XCTAssertNil(WindowGeometry.frame(for: .center, display: display))
        for size in [CGSize(width: 500, height: 400), CGSize(width: 1400, height: 1200)] {
            let result = try XCTUnwrap(WindowGeometry.frame(for: .center, display: display,
                currentWindow: CGRect(origin: CGPoint(x: 200, y: 100), size: size)))
            XCTAssertEqual(result.size, size)
            XCTAssertEqual(result.midX, display.visibleFrame.midX)
            XCTAssertEqual(result.midY, display.visibleFrame.midY)
        }
    }


    func testAxesAndPixelRoundingOnPortraitWorkArea() throws {
        let display = WindowGeometry.Display(id: 1, frame: CGRect(x: -901, y: -1600, width: 901, height: 1600),
            visibleFrame: CGRect(x: -901, y: -1576, width: 901, height: 1521), scale: 2)
        let left = try XCTUnwrap(WindowGeometry.frame(for: .leftThird, display: display))
        XCTAssertEqual(left, CGRect(x: -901, y: -1576, width: 300, height: 1521))
        let right = try XCTUnwrap(WindowGeometry.frame(for: .rightTwoThirds, display: display))
        XCTAssertEqual(right.maxX, display.visibleFrame.maxX)
        XCTAssertEqual(right.width, 600.5)
        let top = try XCTUnwrap(WindowGeometry.frame(for: .topHalf, display: display))
        let bottom = try XCTUnwrap(WindowGeometry.frame(for: .bottomHalf, display: display))
        XCTAssertEqual(top.minY, -1576)
        XCTAssertEqual(bottom.maxY, display.visibleFrame.maxY)
        XCTAssertEqual(top.height, 760.5)
        XCTAssertEqual(WindowGeometry.frame(for: .fillScreen, display: display), display.visibleFrame)
        XCTAssertNil(WindowGeometry.frame(for: .restore, display: display))
    }
    func testCoordinateConversionAndDisplaySelection() throws {
        XCTAssertEqual(WindowGeometry.axFrame(CGRect(x: -100, y: 1000, width: 800, height: 600), primaryTop: 1000),
                       CGRect(x: -100, y: -600, width: 800, height: 600))
        let one = WindowGeometry.Display(id: 1, frame: CGRect(x: 0, y: 0, width: 1000, height: 1000), visibleFrame: CGRect(x: 0, y: 25, width: 1000, height: 925), scale: 1)
        let two = WindowGeometry.Display(id: 2, frame: CGRect(x: 1000, y: 0, width: 1000, height: 1000), visibleFrame: CGRect(x: 1000, y: 0, width: 1000, height: 1000), scale: 2)
        XCTAssertEqual(WindowGeometry.display(for: CGRect(x: 900, y: 100, width: 500, height: 500), among: [one, two])?.id, 2)
        XCTAssertEqual(WindowGeometry.display(for: CGRect(x: 750, y: 100, width: 500, height: 500), among: [two, one])?.id, 1)
        XCTAssertEqual(WindowGeometry.display(for: CGRect(x: 2500, y: 0, width: 500, height: 500), among: [one, two])?.id, 2)
        XCTAssertNil(WindowGeometry.display(for: .null, among: [one, two]))
        XCTAssertNil(WindowGeometry.frame(for: .leftHalf, display: .init(id: 1, frame: .zero, visibleFrame: .zero, scale: 0)))
    }
    func testRefusedShrinkKeepsWindowInsideWorkArea() {
        let visible = CGRect(x: -1000, y: 24, width: 1000, height: 900)
        let origin = WindowGeometry.constrainedOrigin(target: CGRect(x: -300, y: 24, width: 300, height: 900), actualSize: CGSize(width: 600, height: 900), visible: visible)
        XCTAssertEqual(origin, CGPoint(x: -600, y: 24))
        XCTAssertFalse(WindowGeometry.matches(CGRect(x: -600, y: 24, width: 600, height: 900), CGRect(x: -300, y: 24, width: 300, height: 900)))
    }
}
