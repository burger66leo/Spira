import XCTest

/// Fixture construction is explicitly custom; it never exercises the product's source conversion transaction.
extension GestureBinding {
    mutating func configureCustomFixture(_ edit: (inout InteractionDefinition) -> Void) {
        var definition = interaction
        edit(&definition)
        tuning = tuningForReplacement(with: definition)
        interaction = definition.editableCopy
        editingPolicy = .unrestricted
    }
    mutating func configureCustomFixture(mode: GestureMode) {
        guard self.mode != mode else { return }
        configureCustomFixture { $0 = mode == .continuous ? .continuous(.init()) : .staged([]) }
    }
    mutating func configureCustomFixture(stageCount: Int) {
        configureCustomFixture { _ in }
        self = try! GestureCustomMutation.settingStageCount(stageCount, in: self)
    }
    mutating func configureCustomFixture(actionIDs: [String], negative: Bool) {
        configureCustomFixture { definition in
            guard case .staged(var stages) = definition.operation else { return }
            for index in stages.indices {
                let id = actionIDs.indices.contains(index) ? actionIDs[index] : ""
                if negative { stages[index].negativeActionID = id } else { stages[index].positiveActionID = id }
            }
            definition.operation = .staged(stages)
        }
    }
}

final class FixedEdgeGestureTests: XCTestCase {
    private let actions = SpiraConfiguration.demo.actions
    private var bindings: [GestureBinding] { SpiraConfiguration.demo.defaultProfile.gestureBindings }
    private func frame(_ binding: GestureBinding, _ coordinate: Double, time: Double, lifted: Bool = false) -> TouchFrame {
        let center = binding.fixedOrigin
        return .init(deviceID: 1, time: time, fingers: [Finger(id: 1,
            x: binding.axis == .horizontal ? coordinate : center.x,
            y: binding.axis == .vertical ? coordinate : center.y, state: lifted ? 5 : 4)])
    }
    func testAllEdgesSelectTheSameStageAtTheSamePositionDespiteDifferentInitialPoints() {
        for var binding in bindings {
            binding.configureCustomFixture(mode: .discrete); binding.configureCustomFixture(stageCount: 3)
            binding.configureCustomFixture(actionIDs: ["window.leftThird", "window.leftHalf", "window.leftTwoThirds"], negative: true)
            binding.configureCustomFixture(actionIDs: ["window.rightThird", "window.rightHalf", "window.rightTwoThirds"], negative: false)
            let candidate = ResolvedGesture(binding: binding, actions: actions)!
            for destination in [0.08, 0.3, 0.65, 0.92] {
                var stages: [Int] = []
                for start in [0.43, 0.5, 0.57] {
                    let recognizer = TrackGestureSession()
                    XCTAssertNil(recognizer.process(frame(binding, start, time: 0), candidates: [candidate]))
                    guard case .selection? = recognizer.process(frame(binding, destination, time: 0.01)) else {
                        XCTFail("No stage selected for \(binding.id)"); continue
                    }
                    stages.append(recognizer.observationSnapshot.signedStage)
                }
                XCTAssertEqual(Set(stages).count, 1)
            }
        }
    }
    func testSideStartNeverAcquiresWhenItDriftsIntoTheFixedCenter() {
        let resolved = SpiraConfiguration.demo.resolvedGestures(for: nil)
        for binding in bindings {
            let router = ContactRouter()
            let side = frame(binding, 0.72, time: 0)
            XCTAssertEqual(router.process(side, gestures: { resolved }).owner, .passthrough)
            XCTAssertFalse(router.ownsTrack)
            XCTAssertEqual(router.process(frame(binding, 0.5, time: 0.01), gestures: { resolved }).owner, .passthrough)
            XCTAssertEqual(router.process(frame(binding, 0.15, time: 0.02), gestures: { resolved }).owner, .passthrough)
            XCTAssertFalse(router.ownsTrack)
        }
    }
    func testContinuousValueUsesFixedCenterAndCannotJumpOnInitialContact() {
        var binding = bindings.first { $0.startRegion == .bottom }!
        binding.interaction = .continuous(.init(actionID: "fixture.volume")); binding.editingPolicy = .unrestricted
        binding.tuning = .init()
        let fixtureActions = actions + [SpiraAction(id: "fixture.volume", name: "Volume", icon: "speaker", configuration: .volume)]
        for start in [0.48, 0.5, 0.52, 0.53] {
            let recognizer = TrackGestureSession()
            let initial = frame(binding, start, time: 0)
            XCTAssertNil(recognizer.process(initial, candidates: [.init(binding: binding, actions: fixtureActions)!]))
            XCTAssertNil(recognizer.process(initial)) // Router can process the first frame twice.
            guard case .continuous(_, let delta, _)? = recognizer.process(frame(binding, 0.7, time: 0.01)) else {
                XCTFail("Expected continuous value"); continue
            }
            XCTAssertEqual(delta, 0.1, accuracy: 0.000001)
        }
    }
    func testConfiguredOriginAndRegionDefineTheOnlyStartArea() {
        var binding = bindings[0]
        binding.triggerSize.length = 0.5
        XCTAssertEqual(binding.fixedAxisOrigin, 0.5, accuracy: 0.000001)
        XCTAssertEqual(binding.activationRect, binding.startRect)
        XCTAssertFalse(binding.acceptsStart(Finger(id: 1, x: 0.2, y: 0.98)))
        XCTAssertTrue(binding.acceptsStart(Finger(id: 1, x: 0.5, y: 0.98)))
        XCTAssertFalse(binding.acceptsStart(Finger(id: 1, x: 0.7, y: 0.5)))
        XCTAssertTrue(binding.acceptsStart(Finger(id: 1, x: 0.7, y: 0.98)))
        binding.triggerSize.length = 0.08
        XCTAssertEqual(binding.activationRect, binding.startRect)
    }
    func testGeometryKeepsItsRegionsFixedWhileReportingActualTouchPositions() {
        let binding = bindings[0]
        var snapshot = TrackpadPresentationSnapshot(gestures: bindings, selection: binding, stage: nil,
            dialActions: [], isDialSelected: false, isDialEnabled: true)
        let expected = TrackpadSurfaceGeometry(snapshot: snapshot)
        for x in [0.43, 0.5, 0.57] {
            var debug = TrackpadObservationSnapshot()
            debug.binding = binding; debug.start = CGPoint(x: x, y: 0.98)
            debug.fingers = [Finger(id: 1, x: x, y: 0.98)]
            snapshot.debug = debug
            let actual = TrackpadSurfaceGeometry(snapshot: snapshot)
            XCTAssertEqual(actual.zones.map(\.rect), expected.zones.map(\.rect))
            XCTAssertEqual(actual.selectedRegion, expected.selectedRegion)
        }
    }
}
