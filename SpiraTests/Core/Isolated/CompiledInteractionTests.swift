import XCTest
import SpiraExtensionKit

final class CompiledInteractionTests: XCTestCase {
    private enum Fixture: CaseIterable { case regions, volume, shuttle }
    private func gesture(_ fixture: Fixture) -> ResolvedGesture {
        let interaction: InteractionDefinition
        let actions: [SpiraAction]
        switch fixture {
        case .regions:
            interaction = .staged([.init(negativeActionID: "left", positiveActionID: "right")])
            actions = commands
        case .volume:
            interaction = .continuous(.init(actionID: "volume", valueMapping: .init(minimum: 0.2, maximum: 0.8)))
            actions = [.init(id: "volume", name: "Volume", icon: "speaker", configuration: .volume)]
        case .shuttle:
            interaction = .shuttle(.init(reverseActionID: "reverse", stopActionID: "stop", forwardActionID: "forward"))
            actions = zip(["reverse", "stop", "forward"], [38, 40, 37]).map {
                .init(id: $0.0, name: $0.0, icon: "play", configuration: .keyboardShortcut(.init(keyCode: UInt16($0.1), modifiers: [], display: $0.0)))
            }
        }
        var binding = GestureBinding(id: "top", startRegion: .top, fingerCount: 1,
            triggerSize: .init(depth: 0.08, length: 0.8), axis: .horizontal,
            interaction: interaction, tuning: fixture == .regions ? nil : .init(fullRangeDistance: fixture == .volume ? 0.4 : 0.25),
            armingSeconds: 0, isEnabled: true, hapticEnabled: false, freezePointer: false)
        if fixture != .regions { binding.triggerConfiguration = .init(coverage: .wholeEdge, reference: .contact) }
        return ResolvedGesture(binding: binding, actions: actions)!
    }
    private var commands: [SpiraAction] {
        ["left", "right"].map { .init(id: $0, name: $0, icon: "link", configuration: .openURL("https://example.com/" + $0)) }
    }
    private var dial: ResolvedDial { .init(configuration: .init(actionIDs: commands.map(\.id)), actions: commands) }
    private func frame(_ x: Double?, _ time: Double) -> TouchFrame {
        .init(deviceID: 1, time: time, fingers: x.map { [.init(id: 1, x: $0, y: 0.97)] } ?? [])
    }
    private func rotation(_ degrees: Double, _ time: Double) -> TouchFrame {
        let angle = -degrees * .pi / 180
        let x = 0.12 * cos(angle), y = 0.12 * sin(angle)
        return .init(deviceID: 1, time: time, fingers: [
            .init(id: 1, x: 0.5 - x, y: 0.5 - y), .init(id: 2, x: 0.5 + x, y: 0.5 + y)])
    }
    func testFourOperationsUseThreeBehaviorFamiliesAndDistinctCompletionPolicies() {
        let regions = gesture(.regions).resolved, volume = gesture(.volume).resolved
        let shuttle = gesture(.shuttle).resolved, rotary = dial.resolved()
        guard case .commandSelection(.linearRegions) = regions.behavior,
              case .commandSelection(.rotaryMenu) = rotary.behavior,
              case .valueAdjustment(let control) = volume.behavior,
              case .shuttle(let mapping) = shuttle.behavior else { return XCTFail("Wrong behavior family") }
        XCTAssertEqual(control.fullRangeDistance, 0.4)
        XCTAssertEqual(control.neutralDistance, 0.10)
        XCTAssertEqual(mapping.fullRangeDistance, 0.25)
        XCTAssertEqual(mapping.neutralDistance, 0.10)
        XCTAssertEqual(regions.completionPolicy, .commandOnRelease)
        XCTAssertEqual(rotary.completionPolicy, .commandOnRelease)
        XCTAssertEqual(volume.completionPolicy, .retainOrRestoreValue)
        XCTAssertEqual(shuttle.completionPolicy, .stopForegroundPlayback)
        XCTAssertEqual(regions.placement, .edge(.top)); XCTAssertEqual(rotary.placement, .dial)
        XCTAssertEqual(volume.valueAction?.id, "volume")
        XCTAssertEqual(volume.valueMapping, .init(minimum: 0.2, maximum: 0.8))
        XCTAssertNotNil(shuttle.shuttleCommands)
        XCTAssertTrue(shuttle.commandActions.isEmpty)
        XCTAssertNil(volume.shuttleCommands)
        XCTAssertEqual(rotary.commandActions.map(\.id), ["left", "right"])
    }
    func testResolvedEdgeInputAndFeedbackPreserveStoredSettings() {
        for fixture in Fixture.allCases {
            let gesture = gesture(fixture)
            guard case .edgeContact(let input) = gesture.resolved.input else { return XCTFail("Missing edge input") }
            XCTAssertEqual(input.region, gesture.binding.startRegion)
            XCTAssertEqual(input.startRect, gesture.binding.startRect)
            XCTAssertEqual(input.geometry.activationRect, gesture.binding.activationRect)
            XCTAssertEqual(input.axis, gesture.binding.axis)
            XCTAssertEqual(input.trigger, gesture.binding.triggerConfiguration)
            XCTAssertEqual(input.fingerCount, 1)
            XCTAssertEqual(input.armingSeconds, 0)
            XCTAssertFalse(gesture.resolved.feedback.hapticEnabled)
            XCTAssertEqual(gesture.resolved.feedback.freezePointer, false)
        }
    }
    func testEngineConsumesCommonSnapshotAndPreservesThreeEdgeEffectAndReleaseTypes() {
        for fixture in Fixture.allCases {
            let gesture = gesture(fixture), engine = InteractionEngine()
            let profile = ResolvedInteractionProfile(context: .init(profileID: "default", bundleIdentifier: nil), gestures: [gesture], dial: dial)
            func feed(_ x: Double?, _ time: Double) -> [InteractionEffect] {
                engine.process(frame(x, time), interceptionReady: true, profile: { profile })
            }
            _ = feed(0.5, 0)
            XCTAssertEqual(engine.resolvedBinding?.placement, .edge(.top))
            let effects = feed(0.8, 0.01)
            XCTAssertFalse(effects.contains { if case .tick = $0 { return true }; return false })
            switch fixture {
            case .regions: XCTAssertTrue(effects.contains { if case .trackPresentation(let track) = $0 { return track.action?.id == "right" }; return false })
            case .volume: XCTAssertTrue(effects.contains { if case .continuous(let a, _, let mapping) = $0 { return a.id == "volume" && mapping?.minimum == 0.2 }; return false })
            case .shuttle: XCTAssertTrue(effects.contains { if case .shuttle(_, 3) = $0 { return true }; return false })
            }
            let completion = feed(nil, 0.02).compactMap { effect -> InteractionCompletion? in
                if case .finish(let completion) = effect { return completion }; return nil
            }.last
            XCTAssertNotNil(completion)
            XCTAssertEqual(completion?.commitContinuous, fixture == .volume)
            XCTAssertEqual(completion?.action?.id, fixture == .regions ? "right" : nil)
            XCTAssertNil(engine.resolvedBinding)
        }
    }
    func testWindowSelectionUsesOnlyTrackFeedbackThroughReversalNeutralAndRelease() throws {
        let pairs: [[ExtensionWindowCommand]] = [[.leftHalf, .rightHalf], [.enterFullScreen, .exitFullScreen]]
        for pair in pairs {
            let actions = zip(["left", "right"], pair).map {
                SpiraAction(id: $0.0, name: $0.0, icon: "rectangle", configuration: .windowCommand($0.1))
            }
            let gesture = try XCTUnwrap(ResolvedGesture(binding: gesture(.regions).binding, actions: actions)!)
            let profile = ResolvedInteractionProfile(context: .init(profileID: "default", bundleIdentifier: nil), gestures: [gesture], dial: dial)
            let engine = InteractionEngine()
            _ = engine.process(frame(0.5, 0), interceptionReady: true, profile: { profile })
            for (index, x) in [0.2, 0.8, 0.5, 0.2, 0.8].enumerated() {
                let effects = engine.process(frame(x, Double(index + 1) * 0.02), interceptionReady: true, profile: { profile })
                var presentations: [TrackInteractionPresentation] = []
                for effect in effects {
                    switch effect {
                    case .trackPresentation(let track): presentations.append(track)
                    case .begin, .captureNativeWindowContext, .inputPolicy, .tick: break
                    default: XCTFail("Window selection must use Track feedback only: \(effect)")
                    }
                }
                XCTAssertEqual(presentations.count, 1)
                XCTAssertEqual(presentations.first?.action?.id, x < 0.5 ? "left" : x > 0.5 ? "right" : nil)
            }
            let effects = engine.process(frame(nil, 0.2), interceptionReady: true, profile: { profile })
            let completion = try XCTUnwrap(effects.compactMap { effect -> InteractionCompletion? in
                if case .finish(let value) = effect { return value }; return nil
            }.last)
            XCTAssertEqual(completion.action?.configuration, .windowCommand(pair[1]))
            XCTAssertNil(completion.cancellationReason)
            XCTAssertFalse(effects.contains { if case .trackPresentation = $0 { return true }; return false })
        }
    }
    func testRotaryInputIsCapturedWithConfigurationAndKeepsSpecializedSelectionMath() {
        var sensitivity = 1.0
        let engine = InteractionEngine(configuration: { .init(rotationSensitivity: sensitivity, dialHandedness: .left) })
        let profile = ResolvedInteractionProfile(context: .init(profileID: "default", bundleIdentifier: nil), gestures: [], dial: dial)
        _ = engine.process(rotation(0, 0), interceptionReady: true, profile: { profile })
        sensitivity = 2
        for i in 1...25 { _ = engine.process(rotation(-Double(i), Double(i) * 0.01), interceptionReady: true, profile: { profile }) }
        guard let resolved = engine.resolvedBinding, case .rotation(let input) = resolved.input else { return XCTFail("Missing common Dial snapshot") }
        XCTAssertEqual(input.sensitivity, 1)
        XCTAssertEqual(input.handedness, .left)
        let fromCommon = RingSession(binding: resolved), fromBridge = RingSession(dial: dial, handedness: .left)
        XCTAssertEqual(fromCommon.select(progress: 0.5), fromBridge.select(progress: 0.5))
        XCTAssertEqual(fromCommon.selectedIndex, fromBridge.selectedIndex)
        let completion = engine.process(frame(nil, 0.26), interceptionReady: true, profile: { profile }).compactMap { effect -> InteractionCompletion? in
            if case .finish(let completion) = effect { return completion }; return nil
        }.last
        XCTAssertNotNil(completion?.action)
        XCTAssertEqual(completion?.commitContinuous, false)
        XCTAssertNil(engine.resolvedBinding)
    }
    func testMissingExecutionTargetsStayInTheirOwnFamilyAndCancelWithoutOutput() {
        for fixture in [Fixture.volume, .shuttle] {
            let original = gesture(fixture)
            let missing = ResolvedGesture(binding: original.binding, actions: [])!
            let session = TrackGestureSession()
            _ = session.process(frame(0.5, 0), candidates: [missing])
            guard case .cancelled(.missingAction) = session.process(frame(0.8, 0.01)) else { return XCTFail("Missing target must cancel") }
            XCTAssertTrue(missing.resolved.commandActions.isEmpty)
        }
    }
    func testTapAdapterUsesCommandSelectionAndCannotExecuteDormantScalarRecipe() {
        var binding = gesture(.volume).binding
        binding.triggerConfiguration = .init(activation: .tap, tapActionID: "left")
        let tap = ResolvedGesture(binding: binding, actions: commands)!
        guard case .commandSelection(.tapTargets) = tap.resolved.behavior else { return XCTFail("Tap must take precedence") }
        XCTAssertEqual(tap.snapshot.behaviorContract.route, .tapCommand)
        XCTAssertNil(tap.resolved.valueAction)
        XCTAssertEqual(tap.resolved.commandActions.map(\.id), ["left"])
        let session = TrackGestureSession()
        _ = session.process(frame(0.5, 0), candidates: [tap])
        guard case .finished(let action, false) = session.process(frame(nil, 0.01)) else { return XCTFail("Tap release missing") }
        XCTAssertEqual(action?.id, "left")
    }
}

extension CompiledInteractionTests {
    func testEngineObservationPairsRoutingAndRecognitionAndResolvesOncePerContact() {
        let resolved = gesture(.regions)
        let profile = ResolvedInteractionProfile(context: .init(profileID: "fixture", bundleIdentifier: nil),
            gestures: [resolved], dial: dial)
        let engine = InteractionEngine()
        var phases: [String] = []
        for sample in [frame(0.5, 0), frame(0.8, 0.01), frame(nil, 0.02)] {
            _ = engine.process(sample, interceptionReady: true, observe: { phases.append(String(describing: $0)) }, profile: { profile })
        }
        XCTAssertEqual(phases.filter { $0 == "resolutionBegin" }.count, 1)
        XCTAssertEqual(phases.filter { $0 == "resolutionEnd" }.count, 1)
        XCTAssertEqual(phases.filter { $0 == "routeBegin" }.count, 3)
        XCTAssertEqual(phases.filter { $0 == "routeEnd" }.count, 3)
        XCTAssertEqual(phases.filter { $0 == "recognitionBegin" }.count, 3)
        XCTAssertEqual(phases.filter { $0 == "recognitionEnd" }.count, 3)
        XCTAssertEqual(Array(phases.prefix(4)), ["resolutionBegin", "resolutionEnd", "routeBegin", "routeEnd"])
    }
}
