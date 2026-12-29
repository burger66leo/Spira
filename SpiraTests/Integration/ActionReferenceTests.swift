import XCTest

final class ActionReferenceTests: XCTestCase {
    func testGestureReferencesDistinguishInheritedDisabledAndRetainedOverrides() throws {
        var configuration = SpiraConfiguration.withSampleAppDials
        let top = try XCTUnwrap(configuration.defaultProfile.gestureBindings.first { $0.startRegion == .top })
        let actionID = try XCTUnwrap(top.referencedActionIDs.first)
        configuration.profiles[1].fixtureDisabledEdges([.top])
        configuration.profiles[2].fixtureGestures([top])
        configuration.profiles[2].isEnabled = false
        let references = configuration.actionReferences(to: actionID).filter { $0.location == .gesture(.top) }
        XCTAssertEqual(references.map(\.profileID), [AppProfile.defaultID, "safari", "finder"])
        XCTAssertEqual(references.map(\.origin), [.direct, .inherited, .direct])
        XCTAssertEqual(references.map(\.isEnabled), [true, false, false])
        XCTAssertEqual(Set(references.map(\.id)).count, 3)
        // Disabled custom data is retained and still protects its dependency.
        configuration.profiles[2].fixtureDisabledEdges([.top])
        XCTAssertEqual(configuration.actionReferences(to: actionID).first { $0.profileID == "finder" }?.origin, .direct)
        var custom = top; custom.interaction = top.interaction.remappingActions([actionID: "default.chatgpt"]); custom.editingPolicy = .unrestricted
        configuration.profiles[1].fixtureGestures([custom])
        XCTAssertFalse(configuration.actionReferences(to: actionID).contains { $0.profileID == "safari" && $0.location == .gesture(.top) })
    }
    func testDialReferencesIncludeDisabledInheritanceButNotAnExplicitEmptyDial() {
        var configuration = SpiraConfiguration.withSampleAppDials
        let actionID = "default.finder"
        configuration.profiles[1].storeDial(nil)
        configuration.profiles[1].setDialEnabled(false)
        configuration.profiles[2].storeDial(.init(actionIDs: []))
        let references = configuration.actionReferences(to: actionID)
        XCTAssertEqual(references.map(\.profileID), [AppProfile.defaultID, "safari"])
        XCTAssertEqual(references.map(\.origin), [.direct, .inherited])
        XCTAssertEqual(references.map(\.isEnabled), [true, false])
        configuration.profiles[0].setDialEnabled(false)
        XCTAssertTrue(configuration.actionReferences(to: actionID).allSatisfy { !$0.isEnabled })
    }
    func testDisabledActionIsStillReferenced() throws {
        var configuration = SpiraConfiguration.demo
        let id = "default.finder"
        configuration.fixtureAction(try XCTUnwrap(configuration.actions.firstIndex { $0.id == id })) { $0.isEnabled = false }
        XCTAssertFalse(configuration.actionReferences(to: id).isEmpty)
        configuration.profiles[0].fixtureDial { $0.actionIDs.removeAll { $0 == id }; $0 = InteractionOwnership.finish($0) }
        XCTAssertTrue(configuration.actionReferences(to: id).isEmpty)
    }
}
