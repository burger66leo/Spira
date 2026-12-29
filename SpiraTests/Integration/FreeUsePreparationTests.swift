import XCTest

final class FreeUsePreparationTests: XCTestCase {
    private func edge(_ x: Double = 0.5, time: Double, lift: Bool = false) -> TouchFrame {
        .init(deviceID: 1, time: time, fingers: lift ? [] : [Finger(id: 1, x: x, y: 0.01)])
    }
    private func rotate(_ degrees: Double, time: Double, lift: Bool = false) -> TouchFrame {
        let angle = -degrees * Double.pi / 180
        let x = 0.12 * cos(angle), y = 0.12 * sin(angle)
        return .init(deviceID: 1, time: time, fingers: lift ? [] : [
            Finger(id: 1, x: 0.5 - x, y: 0.5 - y), Finger(id: 2, x: 0.5 + x, y: 0.5 + y)
        ])
    }
    private func feed(_ engine: InteractionEngine, _ frame: TouchFrame) -> [InteractionEffect] {
        engine.process(frame,
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: SpiraConfiguration.demo.resolvedGestures(for: nil), dial: SpiraConfiguration.demo.resolvedDial(for: nil)) })
    }
    private func hasExecution(_ effects: [InteractionEffect]) -> Bool {
        effects.contains { switch $0 {
        case .continuous: return true
        case .finish(let completion): return completion.action != nil || completion.commitContinuous
        default: return false
        } }
    }
    func testEveryEdgeContactCommitsOnReleaseWithoutWaiting() {
        let engine = InteractionEngine()
        for start in [0.0, 0.4] {
            XCTAssertFalse(hasExecution(feed(engine, edge(time: start))))
            XCTAssertFalse(hasExecution(feed(engine, edge(0.65, time: start + 0.1))))
            XCTAssertTrue(hasExecution(feed(engine, edge(0.65, time: start + 0.2, lift: true))))
            XCTAssertFalse(hasExecution(feed(engine, edge(time: start + 0.3, lift: true))))
        }
    }

    func testDialOpensDuringRotationAndCommitsOnRelease() {
        let engine = InteractionEngine()
        var openings = 0
        for index in 0...60 {
            let effects = feed(engine, rotate(Double(index), time: Double(index) / 100))
            for effect in effects {
                if case .show(let snapshot) = effect {
                    openings += 1
                    XCTAssertFalse(snapshot.items.isEmpty)
                }
            }
            XCTAssertFalse(hasExecution(effects))
        }
        XCTAssertEqual(openings, 1)
        XCTAssertTrue(hasExecution(feed(engine, rotate(60, time: 0.7, lift: true))))
    }

    func testCancelledEdgeCannotExecuteLater() {
        let engine = InteractionEngine()
        _ = feed(engine, edge(time: 0))
        _ = feed(engine, edge(0.65, time: 0.1))
        XCTAssertFalse(hasExecution(engine.cancel(.applicationChanged)))
        XCTAssertFalse(hasExecution(feed(engine, edge(0.65, time: 0.2, lift: true))))
        XCTAssertFalse(hasExecution(feed(engine, edge(time: 4, lift: true))))
    }

    func testTapUsesOriginalReleaseWindow() {
        var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings.first { $0.startRegion == .bottom }!
        binding.triggerConfiguration.activation = .tap
        binding.triggerConfiguration.tapActionID = "default.finder"
        let gesture = ResolvedGesture(binding: binding, actions: SpiraConfiguration.demo.actions)!
        for duration in [0.1, 3.1] {
            let engine = InteractionEngine()
            func process(_ sample: TouchFrame) -> [InteractionEffect] {
                engine.process(sample, interceptionReady: true, profile: {
                    .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil),
                          gestures: [gesture], dial: SpiraConfiguration.demo.resolvedDial(for: nil))
                })
            }
            XCTAssertFalse(hasExecution(process(edge(time: 0))))
            XCTAssertEqual(hasExecution(process(edge(time: duration, lift: true))), duration == 0.1)
        }
    }
}
