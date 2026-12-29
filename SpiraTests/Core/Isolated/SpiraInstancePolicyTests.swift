import XCTest

final class SpiraInstancePolicyTests: XCTestCase {
    func testNewestLaunchWinsEvenWhenAnOlderProcessHasAHigherPID() {
        let older = SpiraInstancePolicy.Instance(pid: 900, launchedAt: Date(timeIntervalSince1970: 1))
        let newer = SpiraInstancePolicy.Instance(pid: 100, launchedAt: Date(timeIntervalSince1970: 2))
        XCTAssertEqual(SpiraInstancePolicy.winner(in: [older, newer]), 100)
        XCTAssertEqual(SpiraInstancePolicy.winner(in: [newer, older]), 100)
    }
    func testSimultaneousLaunchesChooseOneOwnerIndependentOfEnumerationOrder() {
        let date = Date(timeIntervalSince1970: 1)
        let first = SpiraInstancePolicy.Instance(pid: 100, launchedAt: date)
        let second = SpiraInstancePolicy.Instance(pid: 200, launchedAt: date)
        XCTAssertEqual(SpiraInstancePolicy.winner(in: [first, second]), 200)
        XCTAssertEqual(SpiraInstancePolicy.winner(in: [second, first]), 200)
    }
    func testSingleLaunchAndEmptyEnumeration() {
        XCTAssertNil(SpiraInstancePolicy.winner(in: []))
        XCTAssertEqual(SpiraInstancePolicy.winner(in: [.init(pid: 100, launchedAt: .distantPast)]), 100)
    }
}
