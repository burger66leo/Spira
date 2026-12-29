import XCTest
import CoreGraphics

final class PointerFreezeTests: XCTestCase {
    func testEdgeFreezeOverridesRingPreferenceAndKeepsAnchorThroughActivation() throws {
        var position = CGPoint(x: -420, y: 160)
        var restored: [CGPoint] = []
        let suppressor = ScrollSuppressor(freezePreference: { false }, cursorPosition: { position }, moveCursor: { restored.append($0) })
        suppressor.setPolicy(.init(pointerFrozen: true, freezePointer: true))
        let anchor = position
        position = CGPoint(x: -300, y: 210)
        suppressor.setPolicy(.init(suppress: true, pointerFrozen: true, freezePointer: true))
        for type in [CGEventType.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged] {
            let event = try XCTUnwrap(CGEvent(source: nil))
            event.location = position
            XCTAssertTrue(suppressor.swallow(type, event))
            XCTAssertEqual(event.location, anchor)
        }
        XCTAssertEqual(restored, Array(repeating: anchor, count: 4))
        suppressor.setPolicy(.init())
        XCTAssertFalse(suppressor.swallow(.mouseMoved, try XCTUnwrap(CGEvent(source: nil))))
        XCTAssertEqual(restored.count, 4)
    }

    func testDisabledEdgeFreezeAllowsPointerButStillSuppressesScroll() throws {
        var restores = 0
        let suppressor = ScrollSuppressor(freezePreference: { true }, cursorPosition: { .zero }, moveCursor: { _ in restores += 1 })
        suppressor.setPolicy(.init(suppress: true, pointerFrozen: true, freezePointer: false))
        let event = try XCTUnwrap(CGEvent(source: nil))
        XCTAssertFalse(suppressor.swallow(.mouseMoved, event))
        XCTAssertTrue(suppressor.swallow(.scrollWheel, event))
        XCTAssertEqual(restores, 0)
    }

    func testRingUsesGeneralPreferenceAndStoppingReleasesFreeze() throws {
        for enabled in [true, false] {
            let suppressor = ScrollSuppressor(freezePreference: { enabled }, cursorPosition: { .zero }, moveCursor: { _ in })
            suppressor.setPolicy(.init(suppress: true, pointerFrozen: true))
            let event = try XCTUnwrap(CGEvent(source: nil))
            XCTAssertEqual(suppressor.swallow(.mouseMoved, event), enabled)
            suppressor.stop()
            XCTAssertFalse(suppressor.swallow(.mouseMoved, event))
            XCTAssertFalse(suppressor.swallow(.scrollWheel, event))
        }
    }

    func testNonRotationGesturesPassThroughEvenDuringActiveSuppression() throws {
        let suppressor = ScrollSuppressor(freezePreference: { true }, cursorPosition: { .zero }, moveCursor: { _ in })
        suppressor.setPolicy(.init(suppress: true, pointerFrozen: true))
        let event = try XCTUnwrap(CGEvent(source: nil))
        for rawValue: UInt32 in [18, 19, 20, 29, 30, 32] {
            let type = try XCTUnwrap(CGEventType(rawValue: rawValue))
            XCTAssertFalse(suppressor.swallow(type, event))
            if rawValue == 18 || rawValue == 29 {
                XCTAssertNotEqual(ScrollSuppressor.eventsOfInterest & (CGEventMask(1) << rawValue), 0)
            } else {
                XCTAssertEqual(ScrollSuppressor.eventsOfInterest & (CGEventMask(1) << rawValue), 0)
            }
        }
        XCTAssertTrue(suppressor.swallow(.scrollWheel, event))
    }

    func testRotationReservationDrainsOnDisableAndNeverAcquiresPassingOrOrphanSequences() {
        var sequence = NativeRotationSequence()
        XCTAssertTrue(sequence.process(.began, processID: 1, eligible: true))
        XCTAssertTrue(sequence.process(.changed, processID: 1, eligible: false))
        XCTAssertTrue(sequence.process(.ended, processID: 1, eligible: false))
        XCTAssertFalse(sequence.reserved)
        XCTAssertFalse(sequence.process(.began, processID: 1, eligible: false))
        XCTAssertFalse(sequence.process(.changed, processID: 1, eligible: true))
        XCTAssertFalse(sequence.process(.cancelled, processID: 1, eligible: true))
        for phase in [NativeRotationSequence.Phase.changed, .unspecified, .ended, .cancelled] {
            sequence.reset()
            XCTAssertFalse(sequence.process(phase, processID: 1, eligible: true))
        }
        XCTAssertTrue(sequence.process(.began, processID: 1, eligible: true))
        XCTAssertFalse(sequence.process(.changed, processID: 2, eligible: true))
        XCTAssertTrue(sequence.process(.began, processID: 2, eligible: true))
    }

    func testNativeRotationUsesEffectiveEligibilityAndRejectsWrongRecipient() {
        let suppressor = ScrollSuppressor(freezePreference: { false })
        let target = ScrollSuppressor.RotationTarget(processID: 42, bundleIdentifier: "test.app")
        var interruptions = 0
        suppressor.onRotationInterruption = { interruptions += 1 }
        suppressor.publishRotationEligibility(.init(global: true, applications: ["test.app": false]))
        suppressor.setRotationEnabled(true)
        XCTAssertFalse(suppressor.swallowRotation(phase: .began, target: target))
        suppressor.publishRotationEligibility(.init(global: true))
        XCTAssertFalse(suppressor.swallowRotation(phase: .changed, target: target))
        XCTAssertFalse(suppressor.swallowRotation(phase: .ended, target: target))
        XCTAssertTrue(suppressor.swallowRotation(phase: .began, target: target))
        suppressor.setRotationEnabled(false)
        XCTAssertTrue(suppressor.swallowRotation(phase: .ended, target: target))
        XCTAssertFalse(suppressor.swallowRotation(phase: .began, target: target))
        suppressor.setRotationEnabled(true)
        XCTAssertFalse(suppressor.swallowRotation(phase: .changed, target: target))
        XCTAssertFalse(suppressor.swallowRotation(phase: .ended, target: target))
        XCTAssertFalse(suppressor.swallowRotation(phase: .began, target: target, eventProcessID: 99))
        XCTAssertEqual(interruptions, 1)
        XCTAssertFalse(suppressor.swallowRotation(phase: .changed, target: target))
        XCTAssertEqual(interruptions, 2)
        XCTAssertTrue(suppressor.swallowRotation(phase: .began, target: target))
        suppressor.invalidateRotation(focusChanged: true)
        XCTAssertFalse(suppressor.swallowRotation(phase: .changed, target: target))
        XCTAssertEqual(interruptions, 3)
        XCTAssertTrue(suppressor.swallowRotation(phase: .began, target: target))
        suppressor.stop()
        XCTAssertFalse(suppressor.swallowRotation(phase: .began, target: target))
    }

    func testCallbackRoutesToItsOwnInstanceAndMissingContextPassesThrough() throws {
        var firstClicks = 0, secondClicks = 0
        let first = ScrollSuppressor(freezePreference: { false }, cursorPosition: { .zero }, moveCursor: { _ in })
        let second = ScrollSuppressor(freezePreference: { false }, cursorPosition: { .zero }, moveCursor: { _ in })
        first.onMouseDown = { firstClicks += 1 }; second.onMouseDown = { secondClicks += 1 }
        first.setPolicy(.init(suppress: true))
        let event = try XCTUnwrap(CGEvent(source: nil))
        // The callback does not use the proxy; no event tap or permission is acquired.
        let proxy = try XCTUnwrap(OpaquePointer(bitPattern: 1))
        XCTAssertNil(ScrollSuppressor.eventCallback(proxy, .leftMouseDown, event, Unmanaged.passUnretained(first).toOpaque()))
        XCTAssertEqual(firstClicks, 1); XCTAssertEqual(secondClicks, 0)
        XCTAssertNotNil(ScrollSuppressor.eventCallback(proxy, .leftMouseDown, event, Unmanaged.passUnretained(second).toOpaque()))
        XCTAssertEqual(firstClicks, 1); XCTAssertEqual(secondClicks, 1)
        XCTAssertNotNil(ScrollSuppressor.eventCallback(proxy, .leftMouseDown, event, nil))
        XCTAssertEqual(firstClicks, 1); XCTAssertEqual(secondClicks, 1)
    }

    func testRecoveryObservesOnlyCompletedNativePreciseScrollThatPassesThrough() throws {
        var activity: [TimeInterval] = []
        let suppressor = ScrollSuppressor(freezePreference: { false })
        suppressor.onNativeScrollEnd = { activity.append($0) }
        let context = Unmanaged.passUnretained(suppressor).toOpaque()
        let proxy = try XCTUnwrap(OpaquePointer(bitPattern: 1))
        func scroll(units: CGScrollEventUnit, phase: CGScrollPhase,
                    momentum: CGMomentumScrollPhase = .none) throws -> Bool {
            let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: units,
                wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0))
            event.timestamp = 1_000_000_000
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
            event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: Int64(momentum.rawValue))
            return ScrollSuppressor.eventCallback(proxy, .scrollWheel, event, context) != nil
        }

        XCTAssertTrue(try scroll(units: .pixel, phase: .changed))
        XCTAssertTrue(try scroll(units: .line, phase: .ended))
        XCTAssertTrue(try scroll(units: .pixel, phase: .ended, momentum: .begin))
        suppressor.setPolicy(.init(suppress: true))
        XCTAssertFalse(try scroll(units: .pixel, phase: .ended))
        XCTAssertTrue(activity.isEmpty)
        suppressor.setPolicy(.init())
        XCTAssertTrue(try scroll(units: .pixel, phase: .ended))
        XCTAssertEqual(activity, [1])
    }

    func testInjectedPreferenceIsReadWhenPolicyChangesAndExplicitOverrideWins() throws {
        var freeze = false, reads = 0
        let suppressor = ScrollSuppressor(freezePreference: { reads += 1; return freeze },
            cursorPosition: { .zero }, moveCursor: { _ in })
        let event = try XCTUnwrap(CGEvent(source: nil))
        suppressor.setPolicy(.init(pointerFrozen: true))
        XCTAssertFalse(suppressor.swallow(.mouseMoved, event))
        freeze = true
        suppressor.setPolicy(.init(pointerFrozen: true))
        XCTAssertTrue(suppressor.swallow(.mouseMoved, event))
        XCTAssertEqual(reads, 2)
        suppressor.setPolicy(.init(pointerFrozen: true, freezePointer: false))
        XCTAssertFalse(suppressor.swallow(.mouseMoved, event))
        XCTAssertEqual(reads, 2)
    }

    func testActivationNearNeutralBoundaryFreezesEvenBeforeCandidateTravelThreshold() {
        for enabled in [true, false] {
            var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings.first { $0.id == "top" }!
            binding.freezePointer = enabled
            let engine = InteractionEngine()
            let gestures = [ResolvedGesture(binding: binding, actions: SpiraConfiguration.demo.actions)!]
            let center = binding.fixedOrigin
            func frame(_ x: Double, _ time: Double, lifted: Bool = false) -> TouchFrame {
                .init(deviceID: 1, time: time, fingers: lifted ? [] : [Finger(id: 1, x: x, y: center.y)])
            }
            func process(_ sample: TouchFrame) -> [InteractionEffect] {
                engine.process(sample,
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: gestures, dial: SpiraConfiguration.demo.resolvedDial(for: nil)) })
            }
            let candidate = process(frame(center.x + 0.099, 0))
            // Native-window context is captured on contact before activation.
            XCTAssertTrue(candidate.contains { if case .captureNativeWindowContext = $0 { return true }; return false })
            XCTAssertFalse(candidate.contains { if case .trackPresentation = $0 { return true }; return false })
            XCTAssertFalse(candidate.contains {
                if case .inputPolicy(let policy) = $0 { return policy.suppress || policy.pointerFrozen }
                return false
            })
            let activated = process(frame(center.x + 0.104, 0.01))
            XCTAssertTrue(activated.contains { if case .trackPresentation = $0 { return true }; return false })
            XCTAssertTrue(activated.contains {
                if case .inputPolicy(let policy) = $0 { return policy.suppress && policy.pointerFrozen && policy.freezePointer == enabled }
                return false
            })
            XCTAssertFalse(process(frame(center.x + 0.3, 0.02)).contains { if case .inputPolicy = $0 { return true }; return false })
            XCTAssertTrue(process(frame(0, 0.03, lifted: true)).contains {
                if case .inputPolicy(let policy) = $0 { return !policy.suppress && !policy.pointerFrozen }
                return false
            })
        }
    }
}
