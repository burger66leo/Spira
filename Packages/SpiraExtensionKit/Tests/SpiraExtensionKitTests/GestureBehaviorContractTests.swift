import Foundation
import XCTest
@testable import SpiraExtensionKit

final class GestureBehaviorContractTests: XCTestCase {

    func testTapOverridesDormantMotionRecipe() {
        let interaction = InteractionDefinition.staged([])
        XCTAssertEqual(interaction.behaviorContract().route, .stageCommand)
        XCTAssertEqual(interaction.behaviorContract(trigger: .init(activation: .tap, tapActionID: "command")).route, .tapCommand)
    }

}
