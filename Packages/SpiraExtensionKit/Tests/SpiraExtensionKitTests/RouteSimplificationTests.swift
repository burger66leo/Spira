import Foundation
import XCTest
@testable import SpiraExtensionKit

final class RouteSimplificationTests: XCTestCase {
    func testRoutesAndVersionedReceipt() throws {
        XCTAssertEqual(Set(GestureBehaviorContract.Route.allCases), [.tapCommand, .stageCommand, .continuousValue, .shuttleControl])
        for route in GestureBehaviorContract.Route.allCases {
            let contract = GestureBehaviorContract(route: route)
            XCTAssertEqual(try JSONDecoder().decode(GestureBehaviorContract.self, from: JSONEncoder().encode(contract)), contract)
            XCTAssertEqual(contract.version, 3)
            XCTAssertEqual(contract.requiresValueSession, route == .continuousValue)
        }
        for wire in [#"{"version":1,"route":"continuousValue"}"#, #"{"version":2,"route":"stageValue"}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(GestureBehaviorContract.self, from: Data(wire.utf8)))
        }
    }
    func testRetiredFieldsCannotDisappearDuringDecode() {
        XCTAssertThrowsError(try JSONDecoder().decode(InteractionDefinition.self,
            from: Data(#"{"type":"stagedScalar","control":{"actionID":"volume","stages":[]}}"#.utf8)))
        for field in ["stagedScalar", "stageParameters", "scalarMode"] {
            let wire = "{\"profileID\":\"default\",\"edge\":\"bottom\",\"\(field)\":null}"
            XCTAssertThrowsError(try JSONDecoder().decode(GestureControlTarget.self, from: Data(wire.utf8)))
        }
    }
    func testOmissionAndExplicitNullHaveDistinctMeaning() throws {
        let target = try JSONDecoder().decode(GestureControlTarget.self,
            from: Data(#"{"profileID":"default","edge":"bottom"}"#.utf8))
        XCTAssertFalse(target.preview)
        XCTAssertNil(target.parameters)
        for field in ["parameters", "preview"] {
            XCTAssertThrowsError(try JSONDecoder().decode(GestureControlTarget.self,
                from: Data("{\"profileID\":\"default\",\"edge\":\"bottom\",\"\(field)\":null}".utf8)))
        }
        XCTAssertEqual(try JSONDecoder().decode(ExtensionContinuousControl.self,
            from: Data(#"{"actionID":"volume"}"#.utf8)).actionID, "volume")
        XCTAssertThrowsError(try JSONDecoder().decode(ExtensionContinuousControl.self,
            from: Data(#"{"actionID":"volume","activationDistance":null}"#.utf8)))
    }
    func testRetiredWindowProvidersReject() throws {
        for wire in [#"{"type":"rectangleCommand","command":"left-half"}"#, #"{"type":"windowLayout","layout":"leftHalf"}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(ExtensionActionConfiguration.self, from: Data(wire.utf8)))
        }
        XCTAssertEqual(ActionRegistry.descriptor(.volume).supportedRoutes, [.continuousValue])
        XCTAssertEqual(ActionRegistry.descriptor(.brightness).scalarAdapterContract?.runtimeRegistrationAvailable, false)
    }
}
