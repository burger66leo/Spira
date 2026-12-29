import Foundation
import XCTest
@testable import SpiraExtensionKit

final class SVGPathTests: XCTestCase {
    private func parse(_ data: String, limit: Int = 4096) throws -> [SVGPathCommand] {
        var parser = SVGPathParser(data, path: "gesture.icon", remaining: limit)
        return try parser.parse()
    }
    private func p(_ x: Double, _ y: Double) -> SVGPoint { .init(x: x, y: y) }

    func testLinesRepeatsSignsDecimalsExponentsAndCloseOrigin() throws {
        XCTAssertEqual(try parse("m1e1 10 2-3 h.5-.5 V2 v3 L0 1z m1 2"), [
            .move(p(10,10)), .line(p(12,7)), .line(p(12.5,7)), .line(p(12,7)),
            .line(p(12,2)), .line(p(12,5)), .line(p(0,1)), .close, .move(p(11,12))])
        XCTAssertEqual(try parse("M0,0H1 2V3 4L5,6"), [.move(p(0,0)), .line(p(1,0)), .line(p(2,0)), .line(p(2,3)), .line(p(2,4)), .line(p(5,6))])
    }
    func testCubicReflectionAndIncompatibleCommandReset() throws {
        XCTAssertEqual(try parse("M1 1c1 0 2 1 3 2s2 2 3 0 L8 8S9 9 10 10"), [
            .move(p(1,1)), .cubic(control1:p(2,1),control2:p(3,2),end:p(4,3)),
            .cubic(control1:p(5,4),control2:p(6,5),end:p(7,3)), .line(p(8,8)),
            .cubic(control1:p(8,8),control2:p(9,9),end:p(10,10))])
        XCTAssertEqual(try parse("M0 0 C1 1 2 2 3 3 4 4 5 5 6 6").count, 3)
    }
    func testQuadraticReflectionAndIncompatibleCommandReset() throws {
        XCTAssertEqual(try parse("M1 1q1 2 3 4t3 0h1T10 10"), [
            .move(p(1,1)), .quadratic(control:p(2,3),end:p(4,5)),
            .quadratic(control:p(6,7),end:p(7,5)), .line(p(8,5)), .quadratic(control:p(8,5),end:p(10,10))])
        XCTAssertEqual(try parse("M0 0 Q1 1 2 2 T4 4 6 6").count, 4)
    }
    func testQuarterArcNormalizesToKnownCubic() throws {
        let commands = try parse("M10 0A10 10 0 0 1 0 10")
        guard case let .cubic(a,b,end) = commands.last else { return XCTFail("Expected a cubic") }
        let k = 10 * 4 / 3 * tan(Double.pi / 8)
        XCTAssertEqual(a.x,10,accuracy:1e-10); XCTAssertEqual(a.y,k,accuracy:1e-10)
        XCTAssertEqual(b.x,k,accuracy:1e-10); XCTAssertEqual(b.y,10,accuracy:1e-10)
        XCTAssertEqual(end,p(0,10))
    }
    func testArcSweepLargeRotationCorrectionRelativeAndDegenerates() throws {
        XCTAssertEqual(try parse("M10 0a10 10 0 11-10 10").count, 4) // adjacent flags, 270 degrees
        let clockwise = try parse("M10 0A10 10 0 0 1 0 10")
        let reverse = try parse("M10 0A10 10 0 0 0 0 10")
        XCTAssertNotEqual(clockwise,reverse)
        XCTAssertEqual(try parse("M0 0A1 1 0 0 1 10 0").count,3) // corrected semicircle
        let rotated = try parse("M0 0A10 5 45 1 0 10 10")
        XCTAssertGreaterThan(rotated.count,2)
        XCTAssertEqual(try parse("M2 3 A0 10 0 0 1 8 9 A2 2 0 1 1 8 9"), [.move(p(2,3)),.line(p(8,9)),.line(p(8,9))])
        XCTAssertEqual(try parse("M0 0a-1 -1 0 0 1 10 0"),try parse("M0 0a1 1 0 0 1 10 0"))
    }
    func testRotatedEllipseHasKnownControlsAndArcDoesNotSeedSmoothReflection() throws {
        let commands = try parse("M0 10A10 5 90 0 1 -5 0S1 2 3 4")
        guard case let .cubic(a,b,end) = commands[1], case let .cubic(reflection,_,_) = commands[2] else { return XCTFail("Expected cubics") }
        let k = 4.0 / 3.0 * tan(Double.pi / 8)
        XCTAssertEqual(a.x,-5*k,accuracy:1e-10); XCTAssertEqual(a.y,10,accuracy:1e-10)
        XCTAssertEqual(b.x,-5,accuracy:1e-10); XCTAssertEqual(b.y,10*k,accuracy:1e-10)
        XCTAssertEqual(end,p(-5,0)); XCTAssertEqual(reflection,end)
        XCTAssertEqual(try parse("M0 0C1 1 2 2 3 3Q4 4 5 5S6 6 7 7").last,
            .cubic(control1:p(5,5),control2:p(6,6),end:p(7,7)))
    }
    func testAllMalformedGrammarRejectsWithOperationOffsetAndOwner() {
        for text in ["", "L0 0", "M", "M0", "M,0 0", "M0,,0", "M0 0,", "M0 0,L1 1", "M0 0z1 1", "M0 0 X1 1", "M0 0C1 1 2 2", "M0 0Q1 1", "M0 0T1", "M0 0A1 1 0 2 1 2 2", "M0 0A1 1 0 0.0 1 2 2", "M0 0A1 1 0 0 1", "MNaN 0", "M1e 0", "M1e999 0", "M1e-9999 0L0 0,"] {
            XCTAssertThrowsError(try parse(text), text) { error in
                let issue = error as? ExtensionDiagnostic
                XCTAssertEqual(issue?.path,"gesture.icon"); XCTAssertTrue(issue?.message.contains("d byte") == true)
            }
        }
    }
    func testExactAndOverCoordinateAndOperationLimitsIncludingDerivedValues() throws {
        XCTAssertEqual(try parse("M1000000 -1000000").count,1)
        for text in ["M1000001 0", "M1000000 0l1 0", "M999999 0Q0 0 999999 0T999999 0", "M1000000 1000000A1000000 1000000 0 1 1 -1000000 -1000000"] {
            XCTAssertThrowsError(try parse(text),text)
        }
        let exact = "M0 0" + String(repeating:" 1 1",count:4095)
        XCTAssertEqual(try parse(exact).count,4096)
        XCTAssertThrowsError(try parse(exact + " 2 2"))
        XCTAssertEqual(try parse("M0 0A1 1 0 0 1 10 0",limit:3).count,3)
        XCTAssertThrowsError(try parse("M0 0A1 1 0 0 1 10 0",limit:2))
    }
}
