import XCTest
import simd

final class TrackpadObservationTests: XCTestCase {
    private func configuration(_ source: SpiraConfiguration = .demo) -> TrackpadObservationConfiguration {
        .init(profileID: source.defaultProfile.id, gestures: source.resolvedGestures(for: nil), dial: source.resolvedDial(for: nil))
    }
    private func frame(_ x: Double, _ y: Double, _ time: Double, state: Int32 = 4, device: UInt = 1) -> TouchFrame {
        .init(deviceID: device, time: time, fingers: [Finger(id: 1, x: x, y: y, state: state)])
    }
    func testCenteredRegionUsesSharedDimensionsOnEveryEdge() {
        for edge in GestureStartRegion.edges {
            let rect = EdgeActivationRegion.centeredRect(for: edge, depth: 0.06, length: 0.4)
            let region = EdgeActivationRegion(edge: edge, rect: rect)
            XCTAssertEqual(region.center, 0.5, accuracy: 0.000001)
            XCTAssertEqual(region.depth, 0.06, accuracy: 0.000001)
            XCTAssertEqual(region.length, 0.4, accuracy: 0.000001)
            switch edge {
            case .left: XCTAssertEqual(rect.x, 0, accuracy: 0.000001)
            case .right: XCTAssertEqual(rect.x + rect.width, 1, accuracy: 0.000001)
            case .top: XCTAssertEqual(rect.y + rect.height, 1, accuracy: 0.000001)
            case .bottom: XCTAssertEqual(rect.y, 0, accuracy: 0.000001)
            case .center: XCTFail("Center is not an edge")
            }
        }
    }
    func testEdgeDepthEditsAnchorToTheCorrectEdge() {
        for edge in GestureStartRegion.edges {
            let old = SpiraConfiguration.demo.defaultProfile.gestureBindings.first { $0.startRegion == edge }!.startRect
            var region = EdgeActivationRegion(edge: edge, rect: old)
            region.depth = 0.03; region.length = 0.4; region.center = 0.7
            let result = region.rect(for: edge)
            if edge == .left || edge == .right {
                XCTAssertEqual(result.width, 0.03, accuracy: 0.000001)
                XCTAssertEqual(result.y, 0.5, accuracy: 0.000001)
                XCTAssertEqual(result.x, edge == .left ? 0 : 0.97, accuracy: 0.000001)
            } else {
                XCTAssertEqual(result.height, 0.03, accuracy: 0.000001)
                XCTAssertEqual(result.x, 0.5, accuracy: 0.000001)
                XCTAssertEqual(result.y, edge == .bottom ? 0 : 0.97, accuracy: 0.000001)
            }
        }
    }
    func testStandardSizesMatchActualStartAreaAndStageWidthOnEveryEdge() throws {
        for binding in SpiraConfiguration.demo.defaultProfile.gestureBindings {
            let region = EdgeActivationRegion(edge: binding.startRegion, rect: binding.startRect)
            XCTAssertEqual(region.depth, 0.08, accuracy: 0.000001)
            XCTAssertEqual(region.length, 0.20, accuracy: 0.000001)
            XCTAssertEqual(region.center, 0.5, accuracy: 0.000001)
        }
        for original in SpiraConfiguration.demo.defaultProfile.gestureBindings {
            for mode in [GestureMode.discrete, .continuous] {
                var binding = original
                binding.configureCustomFixture(mode: mode)
                for depth in EdgeActivationRegion.depthOptions {
                    for length in EdgeActivationRegion.spanOptions {
                        var region = EdgeActivationRegion(edge: binding.startRegion, rect: binding.activationRect)
                        region.depth = depth
                        region.length = length
                        binding.triggerSize = .init(depth: region.depth, length: region.length)
                        let actual = EdgeActivationRegion(edge: binding.startRegion, rect: binding.activationRect)
                        XCTAssertEqual(actual.depth, depth, accuracy: 0.000001)
                        XCTAssertEqual(actual.length, length, accuracy: 0.000001)
                        let center = binding.fixedOrigin
                        XCTAssertTrue(binding.acceptsStart(Finger(id: 1, x: center.x, y: center.y)))
                        let snapshot = TrackpadPresentationSnapshot(gestures: [binding], selection: binding,
                            stage: nil, dialActions: [], isDialSelected: false, isDialEnabled: true)
                        let geometry = TrackpadSurfaceGeometry(snapshot: snapshot)
                        let preview = try XCTUnwrap(geometry.selectedRegion)
                        XCTAssertEqual(preview.width, binding.activationRect.width, accuracy: 0.000001)
                        XCTAssertEqual(preview.height, binding.activationRect.height, accuracy: 0.000001)
                        for zone in geometry.zones {
                            XCTAssertEqual(binding.axis == .vertical ? zone.rect.width : zone.rect.height,
                                           depth, accuracy: 0.000001)
                        }
                    }
                }
            }
        }
        try ConfigurationValidator.validate(.demo)
    }

    func testCompatibleTemplatesRespectTheirEdges() {
        for binding in SpiraConfiguration.demo.defaultProfile.gestureBindings {
            for definition in AppPackageResources.initialGestures where definition.supports(binding.startRegion) {
                XCTAssertTrue(definition.axis == nil || definition.axis == binding.axis)
            }
        }
    }
    func testNarrowRegionRejectsAnOutsideStartEvenIfFingerLaterEnters() {
        var config = SpiraConfiguration.demo
        let index = config.profiles[0].gestureBindings.firstIndex { $0.startRegion == .left }!
        var region = EdgeActivationRegion(edge: .left, rect: config.profiles[0].gestureBindings[index].startRect)
        region.depth = 0.05
        config.profiles[0].fixtureGesture(index) { $0.triggerSize = .init(depth: region.depth, length: region.length) }
        let session = TrackpadObservationSession(configuration: configuration(config))
        XCTAssertEqual(session.process(frame(0.06, 0.5, 0)).phase, .idle)
        XCTAssertEqual(session.process(frame(0.02, 0.7, 0.01)).phase, .idle)
        _ = session.process(.init(deviceID: 1, time: 0.02, fingers: []))
        XCTAssertEqual(session.process(frame(0.02, 0.5, 0.03)).phase, .recognizing)
        XCTAssertEqual(session.process(frame(0.02, 0.7, 0.04)).phase, .active)
    }
    func testPassiveDialObservationUsesInjectedHandConfiguration() {
        var observed = TrackpadObservationSnapshot()
        let observation = TrackpadTouchObservation(gestureConfiguration: { .init(rotationSensitivity: 1, dialHandedness: .left) })
        observation.start(UUID(), configuration: configuration()) { observed = $0 }
        for degrees in 0...45 {
            let angle = Double(degrees) * .pi / 180
            let x = 0.12 * cos(angle), y = 0.12 * sin(angle)
            observation.process(.init(deviceID: 1, time: Double(degrees) * 0.01, fingers: [
                Finger(id: 1, x: 0.5 - x, y: 0.5 - y), Finger(id: 2, x: 0.5 + x, y: 0.5 + y)
            ]))
        }
        XCTAssertEqual(observed.candidateActionID, "default.terminal")
        observation.stopAll()
    }

    func testSessionProducesSameCandidateAndStageAsProductionRecognizer() {
        let config = configuration()
        let session = TrackpadObservationSession(configuration: config)
        let recognizer = TrackGestureSession()
        let start = frame(0.5, 0.98, 0), moved = frame(0.08, 0.98, 0.01)
        _ = session.process(start); _ = recognizer.process(start, candidates: config.gestures)
        let sample = session.process(moved)
        guard case .selection(let action, _)? = recognizer.process(moved) else { return XCTFail("Expected candidate") }
        XCTAssertEqual(sample.candidateActionID, action?.id)
        XCTAssertEqual(sample.signedStage, -3)
        XCTAssertEqual(sample.start, CGPoint(x: 0.5, y: 0.98))
        let foreign = session.process(frame(0.99, 0.8, 0.02, device: 2))
        XCTAssertEqual(foreign, sample)
        XCTAssertEqual(session.process(frame(0.08, 0.98, 0.03, state: 5)).phase, .committed)
        XCTAssertTrue(session.process(.init(deviceID: 1, time: 0.04, fingers: [])).fingers.isEmpty)
    }
    func testCalibratedInverseMappingRejectsPointsOutsideDevice() {
        let surface = TrackpadSurfaceCalibration.magicTrackpad
        let normalized = surface.normalizedPoint(surface.point(CGPoint(x: 0.3, y: 0.7), lift: 0))!
        XCTAssertEqual(normalized.x, 0.3, accuracy: 0.000001)
        XCTAssertEqual(normalized.y, 0.7, accuracy: 0.000001)
        XCTAssertNil(surface.normalizedPoint(surface.point(CGPoint(x: -0.1, y: 0.5), lift: 0)))
    }
    func testLiveRegionEditsApplyAfterLiftWithoutStoppingPositionFeed() {
        let source = SpiraConfiguration.demo
        let session = TrackpadObservationSession(configuration: configuration(source))
        _ = session.process(frame(0.06, 0.5, 0))
        var narrowed = source
        let index = narrowed.profiles[0].gestureBindings.firstIndex { $0.startRegion == .left }!
        var region = EdgeActivationRegion(edge: .left, rect: narrowed.profiles[0].gestureBindings[index].startRect)
        region.depth = 0.05
        narrowed.profiles[0].fixtureGesture(index) { $0.triggerSize = .init(depth: region.depth, length: region.length) }
        session.updateConfiguration(configuration(narrowed))
        let existing = session.process(frame(0.06, 0.7, 0.01))
        XCTAssertEqual(existing.phase, .active)
        XCTAssertEqual(existing.fingers.first?.x, 0.06)
        _ = session.process(frame(0.06, 0.7, 0.02, state: 5))
        let next = session.process(frame(0.06, 0.5, 0.03))
        XCTAssertEqual(next.phase, .idle)
        XCTAssertEqual(next.fingers.first?.x, 0.06)
        XCTAssertNil(next.binding)
    }
    @MainActor func testRealDisplayStopsAndRejectsLateHardwareCallbacks() async {
        let model = TrackpadTouchDisplayModel(), id = UUID()
        var callback: ((TrackpadObservationSnapshot) -> Void)?
        var stopped: UUID?, updated: UUID?
        let transport = TrackpadObservationTransport(available: true, stop: { stopped = $0 }, update: { token, _ in updated = token },
            observe: { _, sink in callback = sink; return id })
        model.configure(configuration: configuration(), transport: transport)
        model.setVisible(true)
        var sample = TrackpadObservationSnapshot()
        sample.fingers = [Finger(id: 1, x: 0.07, y: 0.61)]
        callback?(sample)
        await Task.yield()
        XCTAssertEqual(model.snapshot.fingers, sample.fingers)
        model.update(configuration: configuration())
        XCTAssertEqual(updated, id)
        model.stop()
        XCTAssertEqual(stopped, id)
        callback?(sample)
        await Task.yield()
        XCTAssertFalse(model.isObserving)
        XCTAssertTrue(model.snapshot.fingers.isEmpty)
        model.configure(configuration: configuration(), transport: .unavailable)
        model.setVisible(true)
        XCTAssertFalse(model.isObserving)
    }
    func testPassiveObservationDoesNotOwnNormalInputAndDeliversReleaseImmediately() {
        let observer = TrackpadTouchObservation()
        let engine = InteractionEngine()
        var snapshots: [TrackpadObservationSnapshot] = []
        let token = UUID(), config = configuration()
        observer.start(token, configuration: config) { snapshots.append($0) }
        for sample in [frame(0.5, 0.98, 0), frame(0.08, 0.98, 0.04)] {
            observer.process(sample)
            let result = engine.process(sample,
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: config.gestures, dial: config.dial) })
            if sample.time > 0 { XCTAssertTrue(result.contains { if case .trackPresentation = $0 { return true }; return false }) }
        }
        XCTAssertEqual(snapshots.last?.signedStage, -3)
        let count = snapshots.count
        observer.process(.init(deviceID: 2, time: 0.041, fingers: []))
        XCTAssertEqual(snapshots.count, count)
        observer.process(frame(0.08, 0.98, 0.042, state: 5))
        XCTAssertTrue(snapshots.last!.fingers.isEmpty)
        XCTAssertGreaterThan(snapshots.count, count)
        observer.stop(UUID()) // A stale lifecycle token cannot stop the active observer.
        observer.process(frame(0.5, 0.98, 0.1))
        XCTAssertFalse(snapshots.last!.fingers.isEmpty)
        observer.stop(token)
        let stoppedCount = snapshots.count
        observer.process(frame(0.1, 0.98, 0.2))
        XCTAssertEqual(snapshots.count, stoppedCount)
    }
    @MainActor func testTouchDisplayAutomaticallyObservesAndRestartsWhenVisible() async {
        let model = TrackpadTouchDisplayModel()
        var subscribed = 0, stopped = 0
        var callback: ((TrackpadObservationSnapshot) -> Void)?
        let transport = TrackpadObservationTransport(available: true,
            stop: { _ in stopped += 1 }, observe: { _, sink in subscribed += 1; callback = sink; return UUID() })
        model.configure(configuration: configuration(), transport: transport)
        XCTAssertFalse(model.isObserving)
        model.setVisible(true)
        model.setVisible(true)
        XCTAssertEqual(subscribed, 1)
        var value = TrackpadObservationSnapshot()
        value.fingers = [Finger(id: 1, x: 0.3, y: 0.4)]
        callback?(value)
        await Task.yield()
        XCTAssertEqual(model.snapshot.fingers, value.fingers)
        model.setVisible(false)
        callback?(value)
        await Task.yield()
        XCTAssertFalse(model.isObserving)
        XCTAssertTrue(model.snapshot.fingers.isEmpty)
        XCTAssertEqual(stopped, 1)
        model.setVisible(true)
        XCTAssertEqual(subscribed, 2)
        model.stop()
    }
    @MainActor func testProfileSwitchRestartsPassiveDisplayWithoutMixingItsSnapshots() async {
        let model = TrackpadTouchDisplayModel()
        var subscriptions = 0, stops = 0
        var oldCallback: ((TrackpadObservationSnapshot) -> Void)?
        let transport = TrackpadObservationTransport(available: true, stop: { _ in stops += 1 }, observe: { _, sink in
            subscriptions += 1
            if subscriptions == 1 { oldCallback = sink }
            return UUID()
        })
        model.configure(configuration: configuration(), transport: transport)
        model.setVisible(true)
        let other = TrackpadObservationConfiguration(profileID: "other", gestures: configuration().gestures, dial: configuration().dial)
        model.configure(configuration: other, transport: transport)
        var stale = TrackpadObservationSnapshot()
        stale.profileID = "old"
        oldCallback?(stale)
        await Task.yield()
        XCTAssertEqual(subscriptions, 2)
        XCTAssertEqual(stops, 1)
        XCTAssertEqual(model.snapshot.profileID, "other")
        model.stop()
    }
    func testPassiveObservationReleasesTheOldDeviceAfterInputReconnect() {
        let observer = TrackpadTouchObservation()
        var last = TrackpadObservationSnapshot()
        observer.start(UUID(), configuration: configuration()) { last = $0 }
        observer.process(frame(0.5, 0.98, 0, device: 1))
        XCTAssertEqual(last.deviceID, 1)
        observer.resetInputSession()
        XCTAssertTrue(last.fingers.isEmpty)
        observer.process(frame(0.5, 0.98, 0.1, device: 2))
        XCTAssertEqual(last.deviceID, 2)
        XCTAssertFalse(last.fingers.isEmpty)
    }


}
