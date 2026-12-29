import SpiraExtensionIO
import XCTest
import SpiraExtensionKit

/// Synthetic low-level replay for deferred trigger mechanics. Product validation and resolution still reject these routes.
@MainActor final class GestureTriggerTests: XCTestCase {
    private func binding(_ edge: GestureStartRegion = .bottom) -> GestureBinding {
        var value = SpiraConfiguration.demo.defaultProfile.gestureBindings.first { $0.startRegion == edge }!
        value.interaction = .continuous(.init(actionID: "control.volume")); value.editingPolicy = .unrestricted
        value.tuning = .init()
        value.armingSeconds = 0
        return value
    }
    private func frame(_ point: CGPoint, time: Double, lift: Bool = false) -> TouchFrame {
        .init(deviceID: 1, time: time, fingers: [.init(id: 1, x: point.x, y: point.y, state: lift ? 5 : 4)])
    }
    private func candidate(_ binding: GestureBinding) -> ResolvedGesture {
        .init(binding: binding, actions: SpiraConfiguration.demo.actions + [
            .init(id: "control.volume", name: "Volume", icon: "speaker", configuration: .volume)
        ])!
    }
    private func point(_ binding: GestureBinding, coordinate: Double) -> CGPoint {
        let rect = binding.resolvedTrigger.activationRect
        return binding.axis == .horizontal ? .init(x: coordinate, y: rect.y + rect.height / 2)
            : .init(x: rect.x + rect.width / 2, y: coordinate)
    }
    private func geometry(_ binding: GestureBinding, debug: TrackpadObservationSnapshot? = nil) -> TrackpadSurfaceGeometry {
        .init(snapshot: .init(gestures: [binding], selection: binding, stage: nil, dialActions: [],
                             isDialSelected: false, isDialEnabled: false, debug: debug))
    }

    func testDefaultTriggerPreservesLegacyGeometryAndWireFormat() async throws {
        let old = binding()
        XCTAssertEqual(old.resolvedTrigger.activationRect, old.startRect)
        XCTAssertEqual(old.resolvedTrigger.origin(contact: .init(x: 0.2, y: 0.01)), old.fixedOrigin)
        let data = try JSONEncoder().encode(old)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(object["triggerConfiguration"])
        XCTAssertEqual(try JSONDecoder().decode(GestureBinding.self, from: data), old)
        let session = TrackGestureSession(), start = point(old, coordinate: 0.5)
        XCTAssertNil(session.process(frame(start, time: 0), candidates: [candidate(old)]))
        guard case .continuous(_, let delta, _)? = session.process(frame(point(old, coordinate: 0.62), time: 0.01)) else {
            return XCTFail("Legacy movement must still activate")
        }
        XCTAssertEqual(delta, 0.02, accuracy: 0.000001)
    }

    func testWholeEdgeRelativeMotionUsesContactOriginOnAllEdgesAndRestoresNeutral() async throws {
        for edge in GestureStartRegion.edges {
            var value = binding(edge)
            try value.setTriggerConfiguration(.init(coverage: .wholeEdge, reference: .contact))
            let rect = value.resolvedTrigger.activationRect
            let drawn = try XCTUnwrap(geometry(value).activationBounds)
            XCTAssertEqual(drawn, CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height))
            for coordinate in [0.18, 0.5, 0.72] {
                let start = point(value, coordinate: coordinate), session = TrackGestureSession()
                XCTAssertTrueValue(value.acceptsStart(.init(id: 1, x: start.x, y: start.y)))
                XCTAssertNil(session.process(frame(start, time: 0), candidates: [candidate(value)]))
                XCTAssertNil(session.process(frame(start, time: 0.01)))
                let moved = point(value, coordinate: coordinate + value.motionThreshold + 0.02)
                guard case .continuous(_, let delta, _)? = session.process(frame(moved, time: 0.02)) else {
                    XCTFail("Expected contact-relative movement on \(edge)"); continue
                }
                XCTAssertEqual(delta, 0.02, accuracy: 0.000001)
                XCTAssertEqual(geometry(value, debug: session.observationSnapshot).triggerFeedback?.origin, start)
                guard case .continuous(_, let neutral, _)? = session.process(frame(start, time: 0.03)) else {
                    XCTFail("Returning to contact origin must restore"); continue
                }
                XCTAssertEqual(neutral, 0, accuracy: 0.000001)
                guard case .finished(nil, false)? = session.process(frame(start, time: 0.04, lift: true)) else {
                    XCTFail("Neutral release must cancel"); continue
                }
            }
        }
    }

    func testExcludedCornersRemainUnclaimedOnAllEdges() async throws {
        for edge in GestureStartRegion.edges {
            var value = binding(edge)
            try value.setTriggerConfiguration(.init(coverage: .wholeEdge, reference: .contact))
            for coordinate in [0.01, 0.99] {
                let contact = point(value, coordinate: coordinate)
                XCTAssertFalseValue(value.acceptsStart(.init(id: 1, x: contact.x, y: contact.y)))
                let session = TrackGestureSession()
                XCTAssertNil(session.process(frame(contact, time: 0), candidates: [candidate(value)]))
                XCTAssertNil(session.gesture)
            }
        }
    }

    func testQuickPassCannotArmAndProgressMatchesPreview() async throws {
        var value = binding(); value.armingSeconds = 0.1
        try value.setTriggerConfiguration(.init(coverage: .wholeEdge, reference: .contact))
        let start = point(value, coordinate: 0.3), session = TrackGestureSession()
        _ = session.process(frame(start, time: 0), candidates: [candidate(value)])
        XCTAssertNil(session.process(frame(start, time: 0.05)))
        XCTAssertEqual(session.observationSnapshot.armingProgress, 0.5, accuracy: 0.000001)
        XCTAssertEqual(geometry(value, debug: session.observationSnapshot).triggerFeedback?.armingProgress, 0.5)
        guard case .cancelled(.movedBeforeArming)? = session.process(frame(point(value, coordinate: 0.4), time: 0.06)) else {
            return XCTFail("A quick pass must not activate")
        }
    }

    func testActiveReplayCancelsOnTimeoutAndAdditionalFinger() async throws {
        for timeout in [false, true] {
            var value = binding()
            try value.setTriggerConfiguration(.init(coverage: .wholeEdge, reference: .contact))
            let start = point(value, coordinate: 0.3), session = TrackGestureSession()
            _ = session.process(frame(start, time: 0), candidates: [candidate(value)])
            _ = session.process(frame(point(value, coordinate: 0.5), time: 0.01))
            var invalid = frame(point(value, coordinate: 0.5), time: 0.02)
            if timeout { invalid.isTimeout = true }
            else { invalid = .init(deviceID: 1, time: 0.02, fingers: [
                .init(id: 1, x: 0.5, y: start.y), .init(id: 2, x: 0.6, y: start.y)]) }
            guard case .cancelled(let reason)? = session.process(invalid) else { XCTFail("Expected cancellation"); continue }
            XCTAssertEqual(reason, timeout ? .timeout : .extraFinger)
            XCTAssertNil(session.process(frame(start, time: 0.03, lift: true)))
        }
    }
}

extension GestureTriggerTests {
    func testTapCommitsOnlyOnReleaseAndPartitionsOwnBoundaryOnce() async throws {
        var value = binding()
        let zones: [GestureTriggerZone] = [
            .init(id: "first", lower: 0.12, upper: 0.5, actionID: "default.finder"),
            .init(id: "second", lower: 0.5, upper: 0.88, actionID: "default.screenshot")]
        try value.setTriggerConfiguration(.init(coverage: .wholeEdge, activation: .tap, tapZones: zones))
        for (coordinate, expected) in [(0.3, "default.finder"), (0.5, "default.screenshot"), (0.7, "default.screenshot")] {
            let session = TrackGestureSession(), contact = point(value, coordinate: coordinate)
            XCTAssertNil(session.process(frame(contact, time: 0), candidates: [candidate(value)]))
            XCTAssertNil(session.process(frame(contact, time: 0.1)))
            guard case .finished(let action, false)? = session.process(frame(contact, time: 0.15, lift: true)) else {
                XCTFail("Tap must commit only at release"); continue
            }
            XCTAssertEqual(action?.id, expected)
            XCTAssertNil(session.process(frame(contact, time: 0.16, lift: true)))
        }
        XCTAssertNil(value.resolvedTrigger.tapAction(at: point(value, coordinate: 0.88)))
    }

    func testTapRejectsMovementExpiredAndPrematureRelease() async throws {
        for reason in [GestureCancellationReason.tapMoved, .tapExpired, .releasedBeforeArming, .outsideTrigger] {
            var value = binding()
            value.armingSeconds = reason == .releasedBeforeArming ? 0.1 : 0
            try value.setTriggerConfiguration(.init(coverage: .wholeEdge, activation: .tap, tapActionID: "default.finder"))
            let start = point(value, coordinate: reason == .outsideTrigger ? 0.121 : 0.4), session = TrackGestureSession()
            _ = session.process(frame(start, time: 0), candidates: [candidate(value)])
            let event: TrackGestureEvent?
            switch reason {
            case .tapMoved:
                event = session.process(frame(point(value, coordinate: 0.42), time: 0.01))
            case .outsideTrigger:
                event = session.process(frame(point(value, coordinate: 0.119), time: 0.01, lift: true))
            case .tapExpired:
                XCTAssertNil(session.process(frame(start, time: 0.15)))
                XCTAssertNil(session.process(frame(start, time: 0.3)))
                event = session.process(frame(start, time: 0.36, lift: true))
            default:
                event = session.process(frame(start, time: 0.05, lift: true))
            }
            guard case .cancelled(let actual)? = event else { XCTFail("Expected \(reason)"); continue }
            XCTAssertEqual(actual, reason)
        }
    }

    func testAPIRejectsRetiredTapTriggerWithoutChangingConfiguration() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let store = ConfigurationStore(fileURL: directory.appendingPathComponent("configuration.json"))
        let service = GestureConfigurationTestHarness(store: store), original = store.snapshot()
        let trigger = GestureTriggerConfiguration(coverage: .wholeEdge, activation: .tap, tapActionID: "default.finder")
        let read = service.handle(.init(operation: .describeGesture, gesture: .init(profileID: "default", edge: "bottom")))
        for preview in [true, false] {
            let response = service.handle(.init(operation: .tuneGesture, expectedRevision: read.revision,
                gesture: .init(profileID: "default", edge: "bottom", preview: preview, trigger: trigger)))
            XCTAssertFalseValue(response.success)
            XCTAssertEqual(store.snapshot(), original)
        }
    }

}

extension GestureTriggerTests {
    func testEngineTapCapturesExecutionContextOnlyAtSuccessfulRelease() async throws {
        var value = binding()
        try value.setTriggerConfiguration(.init(coverage: .wholeEdge, activation: .tap, tapActionID: "default.finder"))
        let engine = InteractionEngine(), contact = point(value, coordinate: 0.4)
        let dial = ResolvedDial(configuration: .init(actionIDs: []), actions: [], isEnabled: false)
        func effects(_ time: Double, lift: Bool = false) -> [InteractionEffect] {
            engine.process(frame(contact, time: time, lift: lift),
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [self.candidate(value)], dial: dial) })
        }
        for time in [0.0, 0.1] {
            for effect in effects(time) {
                switch effect {
                case .begin, .continuous, .finish: XCTFail("Tap must not execute before release")
                default: break
                }
            }
        }
        let released = effects(0.15, lift: true)
        let beginIndex = released.firstIndex { if case .begin(.track, _) = $0 { return true }; return false }
        let finishIndex = released.firstIndex {
            if case .finish(let completion) = $0 { return completion.action?.id == "default.finder" && completion.cancellationReason == nil }
            return false
        }
        XCTAssertNotNil(beginIndex, "Controller needs begin to capture action execution context")
        XCTAssertNotNil(finishIndex)
        if let beginIndex, let finishIndex { XCTAssertLessThan(beginIndex, finishIndex) }
        XCTAssertEqual(engine.observationSnapshot.phase, .committed)
    }

    func testCancelledTapCannotRestartUntilContactEnds() async throws {
        var value = binding()
        try value.setTriggerConfiguration(.init(coverage: .wholeEdge, activation: .tap, tapActionID: "default.finder"))
        let session = TrackGestureSession(), contact = point(value, coordinate: 0.4)
        _ = session.process(frame(contact, time: 0), candidates: [candidate(value)])
        guard case .cancelled(.tapMoved)? = session.process(frame(point(value, coordinate: 0.43), time: 0.01)) else {
            return XCTFail("Moving must cancel tap")
        }
        XCTAssertNil(session.process(frame(contact, time: 0.02), candidates: [candidate(value)]))
        XCTAssertNil(session.process(frame(contact, time: 0.03, lift: true)))
        XCTAssertEqual(session.observationSnapshot.phase, .cancelled)
    }

    func testValidatorRejectsTapHoldLongerThanTapDurationAndScalarTapAction() async throws {
        var configuration = SpiraConfiguration.demo
        let index = try XCTUnwrap(configuration.profiles[0].gestureBindings.firstIndex { $0.id == "bottom" })
        configuration.profiles[0].fixtureGesture(index) { $0.triggerConfiguration = .init(activation: .tap, tapActionID: "default.finder") }
        configuration.profiles[0].fixtureGesture(index) { $0.armingSeconds = 0.4 }
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
        configuration.profiles[0].fixtureGesture(index) { $0.armingSeconds = 0 }
        configuration.profiles[0].fixtureGesture(index) { $0.triggerConfiguration.tapActionID = "control.volume" }
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
    }
}

extension GestureTriggerTests {
    func testTapHoldArmsWithoutExecutionAndLaterReleaseCommits() async throws {
        var value = binding(); value.armingSeconds = 0.1
        try value.setTriggerConfiguration(.init(coverage: .wholeEdge, activation: .tap, tapActionID: "default.finder"))
        let contact = point(value, coordinate: 0.4), session = TrackGestureSession()
        _ = session.process(frame(contact, time: 0), candidates: [candidate(value)])
        XCTAssertNil(session.process(frame(contact, time: 0.05)))
        XCTAssertEqual(session.observationSnapshot.armingProgress, 0.5, accuracy: 0.000001)
        XCTAssertNil(session.process(frame(contact, time: 0.12)))
        XCTAssertEqual(session.observationSnapshot.armingProgress, 1)
        guard case .finished(let action, false)? = session.process(frame(contact, time: 0.14, lift: true)) else {
            return XCTFail("An armed tap must commit on eventual release")
        }
        XCTAssertEqual(action?.id, "default.finder")
    }
}

extension GestureTriggerTests {
    func testWindowTemplateAppliesSavesAndReopensWithoutAuthorPackage() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let package = try ExtensionPackageLoader.load(from: root.appendingPathComponent("Packages/SpiraExtensionKit/Examples/WindowHalves"))
        let definitions = try GestureSourceAdapter.definitions(from: package, locale: "zh-Hant")
        let definition = try XCTUnwrap(definitions.first)
        var configuration = SpiraConfiguration.demo
        configuration.sourceEntries.append(.init(package: package, acquisition: .externalFile))
        let dependencies = SettingsDependencies(load: { configuration }, configurationAccess: .memory(load: { configuration }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                guard configuration == previous else { throw ConfigurationStorageError.conflict }
            try ConfigurationValidator.validate(next); configuration = next
            }), chooseApplication: { nil }, contentCatalog: { config, locale, _ in try .fixture(configuration: config, locale: locale, gestures: definitions) })
        let model = SettingsFeatureModel(dependencies: dependencies)
        await model.requestNavigation(.gesture("bottom"))
        XCTAssertTrueValue(await model.applyGesture(definition.reference, to: try XCTUnwrap(model.selectedGesture), profileID: model.selectedProfileID))
        let applied = try XCTUnwrap(model.selectedGesture)
        XCTAssertEqual(applied.triggerConfiguration, .init())
        var restored = try JSONDecoder().decode(SpiraConfiguration.self, from: JSONEncoder().encode(configuration))
        restored = PackageSourceLifecycle.removing(package.manifest.id, from: restored)
        try ConfigurationValidator.validate(restored)
        XCTAssertEqual(restored.defaultProfile.gestureBindings.first { $0.id == "bottom" }?.triggerConfiguration, .init())
        let sourceFree = SettingsFeatureModel(dependencies: .init(load: { restored }, configurationAccess: .memory(load: { restored }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous

            }), chooseApplication: { nil },
            contentCatalog: { config, locale, _ in try .fixture(configuration: config, locale: locale, gestures: []) }))
        await sourceFree.requestNavigation(.gesture("bottom"))
        XCTAssertTrueValue(sourceFree.selectedGesture?.isBehaviorAvailable == true)
    }
    func testAmbiguousSharedEdgeBoundaryRemainsPassthrough() async throws {
        var first = binding(.right), second = binding(.top)
        first.triggerSize = .init(depth: 0.12, length: 0.2)
        second.triggerSize = .init(depth: 0.12, length: 0.2)
        try first.setTriggerConfiguration(.init(coverage: .wholeEdge, reference: .contact))
        try second.setTriggerConfiguration(.init(coverage: .wholeEdge, reference: .contact))
        let router = ContactRouter()
        let route = router.process(frame(.init(x: 0.88, y: 0.88), time: 0), gestures: { [candidate(first), candidate(second)] })
        XCTAssertNil(route.startingGesture)
        if case .passthrough? = route.owner {} else { XCTFail("Ambiguous boundaries must remain unclaimed") }
    }
}

extension GestureTriggerTests {
}
