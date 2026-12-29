import XCTest

final class TrackFeedbackMotionTests: XCTestCase {
    private func deferredContinuousFixture() -> GestureBinding {
        var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings.first { $0.startRegion == .bottom }!
        binding.interaction = .continuous(.init(actionID: "fixture.volume")); binding.editingPolicy = .unrestricted
        binding.tuning = .init()
        return binding
    }
    func testConfiguredFullRangeReachesRailEndpointsForBothAxesAndSpeeds() {
        for axis in [GestureAxis.horizontal, .vertical] {
            var binding = deferredContinuousFixture()
            binding.axis = axis
            for distance in [0.2, 0.55, 1.0] {
                binding.setContinuousTuning(.init(fullRangeDistance: distance))
                for sign in [-1.0, 1.0] {
                    let delta = binding.normalizedContinuousDelta(for: sign * (distance + 0.1))
                    XCTAssertEqual(TrackFeedbackMotion.continuousPosition(normalizedDelta: delta), sign < 0 ? 0 : 1, accuracy: 0.000001)
                    var mapper = ContinuousValueMapper(initial: sign < 0 ? 1 : 0, mapping: nil)!
                    XCTAssertEqual(mapper.update(normalizedDelta: delta)!.value, sign < 0 ? 0 : 1, accuracy: 0.000001)
                }
                XCTAssertEqual(TrackFeedbackMotion.continuousPosition(normalizedDelta: binding.normalizedContinuousDelta(for: 0.05)), 0.5)
            }
        }
    }

    func testLiveEngineAndCanvasUseTheSameConfiguredResponseOnBothAxes() throws {
        for axis in [GestureAxis.horizontal, .vertical] {
            var binding = deferredContinuousFixture()
            binding.axis = axis
            binding.triggerConfiguration.reference = .contact
            binding.armingSeconds = 0
            binding.setContinuousTuning(.init(fullRangeDistance: 0.2))
            let resolved = ResolvedGesture(binding: binding, actions: SpiraConfiguration.demo.actions + [
                .init(id: "fixture.volume", name: "Volume", icon: "speaker", configuration: .volume)
            ])!
            let engine = InteractionEngine()
            var simulation = TrackFeedbackSimulationSession(binding: try XCTUnwrap(binding.resolvedSnapshot))
            var simulated = TrackInteractionPresentation(axis: axis, region: binding.startRegion,
                action: nil, position: 0.5, selectedStage: 0, stages: [])
            let rect = binding.activationRect
            let start = CGPoint(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2)
            let sign = (axis == .horizontal ? start.x : start.y) > 0.5 ? -1.0 : 1.0
            func frame(_ displacement: Double, time: Double) -> TouchFrame {
                .init(deviceID: 1, time: time, fingers: [.init(id: 1,
                    x: axis == .horizontal ? start.x + displacement : start.x,
                    y: axis == .vertical ? start.y + displacement : start.y)])
            }
            _ = engine.process(frame(0, time: 0),
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [resolved], dial: SpiraConfiguration.demo.resolvedDial(for: nil)) })
            for (index, displacement) in [0.15, 0.2, 0.3].enumerated() {
                let effects = engine.process(frame(displacement * sign, time: Double(index + 1) / 10),
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [resolved], dial: SpiraConfiguration.demo.resolvedDial(for: nil)) })
                let presentation = effects.compactMap { effect -> TrackInteractionPresentation? in
                    if case .trackPresentation(let value) = effect { return value }; return nil
                }.last
                simulated = simulation.move(to: displacement * sign, presentation: simulated).track
                guard let presentation else {
                    XCTFail("Missing feedback: \(engine.observationSnapshot.phase)")
                    continue
                }
                XCTAssertEqual(presentation.position, simulated.position, accuracy: 0.000001)
            }
            XCTAssertEqual(simulated.position, sign < 0 ? 0 : 1, accuracy: 0.000001)
        }
    }

    func testCanvasSimulationRetainsBoundedValueHistory() throws {
        var binding = deferredContinuousFixture()
        binding.interaction = .continuous(.init(actionID: binding.continuousActionID,
            valueMapping: .init(minimum: 0.2, maximum: 0.8))); binding.editingPolicy = .unrestricted
        var session = TrackFeedbackSimulationSession(binding: try XCTUnwrap(binding.resolvedSnapshot))
        var track = TrackInteractionPresentation(axis: binding.axis, region: binding.startRegion,
            action: nil, position: 0.5, selectedStage: 0, stages: [])
        var mapper = ContinuousValueMapper(initial: 0.5, mapping: binding.valueMapping)!
        for movement in [0.12, 0.3, 0.5, 0.48, 0.31, -0.15, -0.3, 0.0] {
            let output = session.move(to: movement, presentation: track)
            track = output.track
            let expected = mapper.update(normalizedDelta: binding.normalizedContinuousDelta(for: movement))!.value
            XCTAssertEqual(output.value!, expected, accuracy: 0.000001)
        }
    }

    func testRailProjectionPreservesStandardUnitsAndRejectsInvalidNumbers() {
        XCTAssertEqual(TrackFeedbackMotion.continuousPosition(normalizedDelta: 0.275), 0.925, accuracy: 0.000001)
        XCTAssertEqual(TrackFeedbackMotion.continuousPosition(normalizedDelta: -0.275), 0.075, accuracy: 0.000001)
        XCTAssertEqual(TrackFeedbackMotion.continuousPosition(normalizedDelta: 0.1375), 0.7125, accuracy: 0.000001)
        XCTAssertEqual(TrackFeedbackMotion.continuousPosition(normalizedDelta: -0.1375), 0.2875, accuracy: 0.000001)
        XCTAssertEqual(TrackFeedbackMotion.continuousPosition(normalizedDelta: .nan), 0.5)
        XCTAssertEqual(TrackFeedbackMotion.continuousPosition(normalizedDelta: 5), 1)
        XCTAssertEqual(TrackFeedbackMotion.continuousPosition(normalizedDelta: -5), 0)
    }

    func testSoftenedTravelStillReachesSafeCapsuleEndsWithoutChangingExecutionResponse() {
        for axis in [GestureAxis.horizontal, .vertical] {
            let layout = TrackFeedbackLayout(axis: axis, stageCounts: .init(negative: 0, positive: 0))
            var binding = deferredContinuousFixture()
            binding.axis = axis
            binding.setContinuousTuning(.init(fullRangeDistance: 0.55))
            for sign in [-1.0, 1.0] {
                let delta = binding.normalizedContinuousDelta(for: sign * (0.1 + 0.55 / 1.7))
                let position = TrackFeedbackMotion.continuousPosition(normalizedDelta: delta)
                XCTAssertEqual(position, sign < 0 ? 0 : 1, accuracy: 0.000001)
                let point = TrackRailGeometry.point(position, in: layout.railSize, axis: axis, inset: layout.railInset)
                let coordinate = axis == .horizontal ? point.x : point.y
                let extent = axis == .horizontal ? layout.railSize.width : layout.railSize.height
                XCTAssertEqual(min(coordinate, extent - coordinate), 12, accuracy: 0.000001)
                // Including Capsule padding, the center reaches beyond the former 20–80% band.
                let padding = axis == .horizontal ? layout.horizontalPadding : layout.verticalPadding
                XCTAssertLessThan((padding + 12) / (extent + padding * 2), 0.15)
                var mapper = ContinuousValueMapper(initial: 0.5, mapping: nil)!
                XCTAssertEqual(mapper.update(normalizedDelta: delta)!.value, sign < 0 ? 0 : 1, accuracy: 0.000001)
            }
            XCTAssertEqual(TrackFeedbackLayout(axis: axis, stageCounts: .init(negative: 1, positive: 2)).railInset, 24)
        }
    }

    func testPixelAdaptersUseActualRailGeometryForBothAxes() {
        XCTAssertEqual(TrackFeedbackLayout(axis: .horizontal, stageCounts: .init(negative: 0, positive: 0)).dragDisplacement(translation: 276), 1)
        XCTAssertEqual(TrackFeedbackLayout(axis: .vertical, stageCounts: .init(negative: 0, positive: 0)).dragDisplacement(translation: 156), 1)
        XCTAssertEqual(TrackRailGeometry.point(0, in: CGSize(width: 300, height: 48), axis: .horizontal).x, 24)
        XCTAssertEqual(TrackRailGeometry.point(1, in: CGSize(width: 48, height: 180), axis: .vertical).y, 24)
    }
}
