import XCTest
import SpiraExtensionKit

final class ShuttleGestureTests: XCTestCase {
    private func fixture(arming: Double = 0, presentation: InteractionDefinition.Presentation = .rail) -> ResolvedGesture {
        let control = ShuttleControl(reverseActionID: "reverse", stopActionID: "stop", forwardActionID: "forward")
        var binding = GestureBinding(id: "shuttle", startRegion: .top, fingerCount: 1,
            triggerSize: .init(depth: 0.08, length: 1), axis: .horizontal,
            interaction: .init(operation: .shuttle(control), presentation: presentation), tuning: .init(fullRangeDistance: 0.25), armingSeconds: arming,
            isEnabled: true, hapticEnabled: true, freezePointer: true)
        binding.triggerConfiguration = .init(coverage: .wholeEdge, reference: .contact, activation: .motion)
        let actions = zip(control.actionIDs, [38, 40, 37]).map { id, code in
            SpiraAction(id: id, name: id, icon: "play", configuration: .keyboardShortcut(.init(keyCode: UInt16(code), modifiers: [], display: id)))
        }
        return ResolvedGesture(binding: binding, actions: actions)!
    }
    func testCompiledShuttlePreservesEachEffectiveOperationWithoutNarrowingSiblings() throws {
        let original = fixture()
        var binding = original.binding
        let resolve = "com.blackmagic-design.DaVinciResolve"
        binding.scope = .applications(bundleIdentifiers: [resolve, "com.example.Other"])
        var actions = original.actions
        actions[0].scope = .applications(bundleIdentifiers: [resolve])
        actions[0].appearance = .init(icon: .systemSymbol("backward.fill"))
        actions[0].origin = .init(packageID: "org.example.shuttle", packageVersion: "1.0.0", contentKind: .operation, contentID: "reverse")
        let compiled = try XCTUnwrap(ResolvedGesture(binding: binding, actions: actions)?.shuttleCommands)
        XCTAssertEqual(compiled.action(for: .reverse), actions[0])
        XCTAssertEqual(compiled.action(for: .stop).scope, binding.scope)
        XCTAssertEqual(compiled.action(for: .forward).scope, binding.scope)
        XCTAssertEqual(actions[1].scope, .universal)
        XCTAssertEqual(actions[2].scope, .universal)
        XCTAssertEqual(compiled.action(for: .reverse).appearance, actions[0].appearance)
        XCTAssertEqual(compiled.action(for: .reverse).origin, actions[0].origin)
    }
    private func frame(_ x: Double?, _ time: Double) -> TouchFrame {
        .init(deviceID: 1, time: time, fingers: x.map { [.init(id: 1, x: $0, y: 0.97)] } ?? [])
    }
    private func tier(_ event: TrackGestureEvent?) -> Int? {
        if case .shuttle(_, let tier, _) = event { return tier }; return nil
    }
    func testRendererChangesDoNotChangeLiveRequestsOrCompletion() throws {
        var sequences: [[Int]] = []
        for presentation in [InteractionDefinition.Presentation.regions, .rail] {
            let gesture = fixture(presentation: presentation)
            XCTAssertEqual(gesture.snapshot.interaction.presentation, presentation)
            let session = TrackGestureSession()
            var requests: [Int] = []
            for (index, x) in [0.4, 0.75, 0.75, 0.55, 0.4, 0.05].enumerated() {
                if let stage = tier(session.process(frame(x, Double(index) * 0.01), candidates: [gesture])) { requests.append(stage) }
            }
            guard case .finished = session.process(frame(nil, 0.07)) else { return XCTFail("Missing release") }
            sequences.append(requests)
        }
        XCTAssertEqual(sequences, [[3, 1, 0, -3], [3, 1, 0, -3]])
    }
    func testCompiledSpatialLayoutAndSessionAgreeForLiveSegments() {
        let gesture = fixture(), layout = GestureStageLayout(binding: gesture.snapshot)
        XCTAssertEqual(layout.stages.count, 6)
        let session = TrackGestureSession(); _ = session.process(frame(0.4, 0), candidates: [gesture])
        var previous = 0
        for (index, x) in [0.52, 0.70, 0.58, 0.4, 0.1].enumerated() {
            let expected = layout.selected(displacement: x - 0.4, previous: previous)?.signedIndex ?? 0
            _ = session.process(frame(x, Double(index + 1) * 0.01))
            XCTAssertEqual(session.observationSnapshot.requestedStage, expected)
            previous = expected
        }
    }
    func testTopEdgeUsesContactOriginThenNeutralAndBothDirections() {
        let gesture = fixture(); let session = TrackGestureSession()
        XCTAssertNil(session.process(frame(0.4, 0), candidates: [gesture]))
        XCTAssertEqual(tier(session.process(frame(0.75, 0.01))), 3)
        XCTAssertEqual(tier(session.process(frame(0.55, 0.02))), 1)
        XCTAssertEqual(tier(session.process(frame(0.4, 0.03))), 0)
        XCTAssertEqual(tier(session.process(frame(0.05, 0.04))), -3)
        guard case .finished(let action, let commit) = session.process(frame(nil, 0.05)) else { return XCTFail("Missing completion") }
        XCTAssertNil(action); XCTAssertFalse(commit)
        XCTAssertNil(session.process(frame(0.75, 0.06)))
    }
    func testArmingDoesNotEmitCommandsAndKeepsContactOrigin() {
        let gesture = fixture(arming: 0.15); let session = TrackGestureSession()
        _ = session.process(frame(0.4, 0), candidates: [gesture])
        XCTAssertNil(session.process(frame(0.4, 0.05)))
        XCTAssertNil(session.process(frame(0.4, 0.15)))
        XCTAssertEqual(tier(session.process(frame(0.75, 0.16))), 3)
        XCTAssertEqual(tier(session.process(frame(0.4, 0.17))), 0)
    }
    func testForegroundChangeEndsContactUntilLiftAndFreshTouch() {
        let gesture = fixture(); let engine = InteractionEngine()
        let profile = ResolvedInteractionProfile(context: .init(profileID: "resolve", bundleIdentifier: "com.blackmagic-design.DaVinciResolve"), gestures: [gesture], dial: .init(configuration: .init(actionIDs: []), actions: []))
        func feed(_ x: Double?, _ time: Double, app: String = "com.blackmagic-design.DaVinciResolve") -> [InteractionEffect] {
            engine.process(frame(x, time), interceptionReady: true, application: app, profile: { profile })
        }
        _ = feed(0.4, 0)
        XCTAssertTrue(feed(0.75, 0.01).contains { if case .shuttle(_, 3) = $0 { return true }; return false })
        let cancelled = feed(0.75, 0.02, app: "com.apple.finder")
        XCTAssertTrue(cancelled.contains { if case .finish(let c) = $0 { return c.cancellationReason == .applicationChanged }; return false })
        XCTAssertFalse(feed(0.75, 0.03).contains { if case .shuttle = $0 { return true }; return false })
        _ = feed(nil, 0.04); _ = feed(0.4, 0.05)
        XCTAssertTrue(feed(0.75, 0.06).contains { if case .shuttle = $0 { return true }; return false })
    }
    func testExecutionFailureEndsOnlyMatchingContactUntilLift() {
        let gesture = fixture(); let engine = InteractionEngine()
        let profile = ResolvedInteractionProfile(context: .init(profileID: "resolve", bundleIdentifier: "resolve"),
            gestures: [gesture], dial: .init(configuration: .init(actionIDs: []), actions: []))
        func feed(_ x: Double?, _ time: Double) -> [InteractionEffect] {
            engine.process(frame(x, time), interceptionReady: true, application: "resolve", profile: { profile })
        }
        _ = feed(0.4, 0); _ = feed(0.75, 0.01)
        let old = engine.contactID
        let failed = engine.executionFailed(contactID: old)
        XCTAssertTrue(failed.contains { if case .finish(let c) = $0 { return c.cancellationReason == .executionFailed }; return false })
        XCTAssertNil(engine.observationSnapshot.requestedStage)
        XCTAssertTrue(engine.executionFailed(contactID: old).isEmpty)
        XCTAssertFalse(feed(0.1, 0.02).contains { if case .shuttle = $0 { return true }; return false })
        _ = feed(nil, 0.03); _ = feed(0.4, 0.04)
        XCTAssertNotEqual(engine.contactID, old)
        XCTAssertTrue(engine.executionFailed(contactID: old).isEmpty)
        XCTAssertTrue(feed(0.75, 0.05).contains { if case .shuttle = $0 { return true }; return false })
    }

}
