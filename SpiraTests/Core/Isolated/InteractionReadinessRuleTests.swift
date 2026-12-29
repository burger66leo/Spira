import XCTest

final class InteractionReadinessRuleTests: XCTestCase {
    private func frame(device: UInt = 1, touching: Bool = true, state: Int32 = 4) -> TouchFrame {
        .init(deviceID: device, time: 1, fingers: touching ? [Finger(id: 1, x: 0.5, y: 0.5, state: state)] : [])
    }
    func testReadinessGateWaitsForExistingContactToFinishBeforeEnablingActions() {
        var gate = InteractionReadinessGate()
        XCTAssertFalse(gate.process(frame()))
        gate.setEnabled(true)
        XCTAssertFalse(gate.process(frame()))
        XCTAssertFalse(gate.process(frame(touching: false)))
        XCTAssertTrue(gate.process(frame()))
        gate.setEnabled(false)
        XCTAssertFalse(gate.process(frame()))
        gate.reset()
        gate.setEnabled(true)
        XCTAssertTrue(gate.process(frame()))
    }

    func testOtherDeviceLiftCannotReleaseTheReadinessBoundary() {
        var gate = InteractionReadinessGate()
        _ = gate.process(frame(device: 1)); gate.setEnabled(true)
        XCTAssertFalse(gate.process(frame(device: 2, touching: false)))
        XCTAssertFalse(gate.process(frame(device: 1)))
        XCTAssertFalse(gate.process(frame(device: 1, state: 5)))
        XCTAssertTrue(gate.process(frame(device: 1)))
    }

    func testInputSessionRecordsOnlyFreshActiveContactsAsTouchEvidence() {
        var tracker = TouchInputReadiness()
        tracker.beginSession(at: 0)
        tracker.receive(frame(touching: false))
        tracker.receive(frame(state: 5))
        tracker.receive(frame(state: 0))
        XCTAssertFalse(tracker.hasReceivedContact)
        XCTAssertTrue(tracker.hasReceivedFrame)
        XCTAssertEqual(tracker.touchSequence, 0)
        tracker.receive(frame())
        XCTAssertEqual(tracker.touchSequence, 1)
        let first = tracker.session
        tracker.beginSession(at: 1)
        XCTAssertFalse(tracker.hasReceivedFrame)
        XCTAssertFalse(tracker.hasReceivedContact)
        XCTAssertGreaterThan(tracker.session, first)
        XCTAssertEqual(tracker.touchSequence, 1)
        tracker.receive(frame())
        XCTAssertEqual(tracker.touchSequence, 2)
    }

    func testInputRecoveryRequiresFreshNativeActivityWithoutRecentContact() {
        var tracker = TouchInputReadiness()
        tracker.beginSession(at: 0)
        tracker.receive(frame())
        XCTAssertFalse(tracker.claimRecovery(afterActivityAt: 1.5, now: 1.6))
        XCTAssertFalse(tracker.claimRecovery(afterActivityAt: 2, now: 3))
        XCTAssertTrue(tracker.claimRecovery(afterActivityAt: 3, now: 3.1))
        tracker.beginSession(at: 3.1)
        XCTAssertFalse(tracker.claimRecovery(afterActivityAt: 4.2, now: 4.3))
        XCTAssertTrue(tracker.claimRecovery(afterActivityAt: 34, now: 34.1))
        tracker.beginSession(at: 36)
        XCTAssertFalse(tracker.claimRecovery(afterActivityAt: 35.9, now: 36.1))
    }

    func testSetupOrPermissionLossInvalidatesActionsAlreadyQueuedBeforeReenable() {
        let permit = InteractionExecutionPermit()
        XCTAssertNil(permit.capture())
        permit.setEnabled(true)
        let queued = permit.capture()
        XCTAssertTrue(permit.isValid(queued))
        permit.setEnabled(false)
        XCTAssertFalse(permit.isValid(queued))
        permit.setEnabled(true)
        XCTAssertFalse(permit.isValid(queued))
        XCTAssertTrue(permit.isValid(permit.capture()))
    }

    func testInputInventoryDetectsReplacementWithTheSameDeviceCount() {
        let registered = TouchDeviceInventory([11, 22])
        // A reconnect replaced the external device while the built-in device stayed.
        XCTAssertNotEqual(registered, TouchDeviceInventory([11, 33]))
        XCTAssertEqual(registered, TouchDeviceInventory([22, 11]))
        XCTAssertNotEqual(registered, TouchDeviceInventory([11]))
        XCTAssertNotEqual(TouchDeviceInventory([11]), TouchDeviceInventory([11, 33]))
        XCTAssertEqual(TouchDeviceInventory([]), TouchDeviceInventory([]))
    }

    func testInputInventoryRetainsDeviceCountWhenHardwareIdentityIsUnavailable() {
        XCTAssertNotEqual(TouchDeviceInventory([nil]), TouchDeviceInventory([nil, nil]))
        XCTAssertNotEqual(TouchDeviceInventory([11, nil]), TouchDeviceInventory([33, nil]))
        XCTAssertNotEqual(TouchDeviceInventory([11, nil]), TouchDeviceInventory([11, 22]))
        XCTAssertEqual(TouchDeviceInventory([11, nil]), TouchDeviceInventory([nil, 11]))
    }

    func testReadinessLossAndRecoveryDrainAllCurrentContactsAndInvalidateQueuedEffects() {
        var gate = InteractionReadinessGate()
        let permit = InteractionExecutionPermit()
        gate.setEnabled(true); permit.setEnabled(true)
        XCTAssertTrue(gate.process(frame(device: 1)))
        let queuedEffect = permit.capture()
        gate.setEnabled(false); permit.setEnabled(false)
        XCTAssertFalse(gate.process(frame(device: 2)))
        gate.setEnabled(true); permit.setEnabled(true)
        XCTAssertFalse(permit.isValid(queuedEffect))
        XCTAssertFalse(gate.process(frame(device: 1, touching: false)))
        XCTAssertFalse(gate.process(frame(device: 2)))
        XCTAssertFalse(gate.process(frame(device: 2, touching: false)))
        XCTAssertTrue(gate.process(frame(device: 1)))
    }
}
