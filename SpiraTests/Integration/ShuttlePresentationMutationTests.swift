import XCTest
import SpiraExtensionKit

final class ShuttlePresentationMutationTests: XCTestCase {
    func testEditorPresentationChangesPreserveTheCompiledShuttleContract() throws {
        let control = ShuttleControl(reverseActionID: "reverse", stopActionID: "stop", forwardActionID: "forward")
        let source = GestureBinding(id: "shuttle", startRegion: .top, fingerCount: 1,
            triggerSize: .init(depth: 0.08, length: 1), axis: .horizontal,
            interaction: .shuttle(control), tuning: .init(fullRangeDistance: 0.25),
            armingSeconds: 0, isEnabled: true, hapticEnabled: false, freezePointer: true)
        let original = try XCTUnwrap(source.resolvedGesture())
        for presentation in [InteractionDefinition.Presentation.regions, .rail] {
            var edited = source; edited.setPresentation(presentation)
            let resolved = try XCTUnwrap(edited.resolvedGesture())
            XCTAssertEqual(resolved.snapshot.interaction.presentation, presentation)
            XCTAssertEqual(resolved.snapshot.interaction.operation, original.snapshot.interaction.operation)
            XCTAssertEqual(edited.triggerConfiguration, source.triggerConfiguration)
            XCTAssertEqual(edited.neutralDistance, source.neutralDistance)
        }
    }
}
