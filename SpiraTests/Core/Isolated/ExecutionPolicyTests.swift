import XCTest

final class ExecutionPolicyTests: XCTestCase {
    func testDebugModeSuppressesAllActionExecution() {
        XCTAssertEqual(ExecutionPolicy.decision(debugModeEnabled: true), .suppress)
        XCTAssertEqual(ExecutionPolicy.decision(debugModeEnabled: false), .run)
    }

}
