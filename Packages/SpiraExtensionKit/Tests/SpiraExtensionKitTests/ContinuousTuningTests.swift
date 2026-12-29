import Foundation
import XCTest
@testable import SpiraExtensionKit

final class ContinuousTuningTests: XCTestCase {
    func testSpeedAndRangeRoundTripWithoutActivationStorage() throws {
        let control = ExtensionContinuousControl(actionID: "volume", valueMapping: .init(minimum: 0.1, maximum: 0.6))
        let data = try JSONEncoder().encode(control)
        XCTAssertEqual(try JSONDecoder().decode(ExtensionContinuousControl.self, from: data), control)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("activationDistance"))
    }
    func testContinuousSafeZoneAvailableWithinDeclaredBounds() {
        XCTAssertTrue(GestureParameterRegistry.definitions.contains { $0.id == .neutralDistance })
        for value in [0.1, 0.2, 0.29] {
            XCTAssertTrue(GestureParameterRegistry.validate(.init(values: [.neutralDistance: .number(value)]), mode: "continuous").isEmpty)
        }
    }
    func testRemovedActivationFieldAndParameterAreRejected() throws {
        for value in ["0.2", "null"] {
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionContinuousControl.self,
                from: Data("{\"actionID\":\"volume\",\"activationDistance\":\(value)}".utf8)))
        }
        XCTAssertThrowsError(try JSONDecoder().decode(GestureParameterPatch.self,
            from: Data(#"{"activationDistance":0.2}"#.utf8)))
        XCTAssertTrue(GestureParameterRegistry.validate(.init(values: [.neutralDistance: .number(0.2)]), mode: "continuous").isEmpty)
        XCTAssertFalse(GestureParameterRegistry.validate(.init(values: [.neutralDistance: .number(0.3)]), mode: "continuous").isEmpty)
    }
}
