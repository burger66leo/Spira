import XCTest

// Direct Boolean parameters allow XCTest assertions after an awaited transaction.
func XCTAssertTrueValue(_ value: Bool, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(value, message, file: file, line: line)
}
func XCTAssertFalseValue(_ value: Bool, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertFalse(value, message, file: file, line: line)
}
