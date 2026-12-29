import XCTest
import SpiraExtensionKit

final class ContinuousActionSessionTests: XCTestCase {
    func testCapabilityLossAfterWriteStopsRollbackEvenIfRecovered() throws {
        var supported = true; var value: Float = 0.5; var writes = 0
        let session = try ContinuousActionSession.start(action: .init(name: "Brightness", icon: "sun.max", configuration: .brightness),
            provider: .init(supportsControl: { supported },
                            read: { value }, write: { value = $0; writes += 1; return true })).get()
        XCTAssertTrue(session.update(normalizedDelta: 0.05, valid: { true }))
        supported = false
        XCTAssertFalse(session.update(normalizedDelta: 0.1, valid: { true }))
        XCTAssertEqual(session.failure, .controlUnsupported)
        supported = true
        XCTAssertEqual(session.cancel(), .skipped(.controlUnsupported))
        XCTAssertEqual(writes, 1)
    }

    final class FakeControl {
        var value: Float? = 0.4
        var writes: [Float] = []
        var succeeds = true
        var provider: ContinuousActionSession.ValueProvider {
            .init(read: { self.value }, write: {
                guard self.succeeds else { return false }
                self.value = $0
                self.writes.append($0)
                return true
            })
        }
    }

    func testVolumeAndBrightnessShareMappingAndRollbackWithoutInitialWrite() throws {
        for configuration in [ActionConfiguration.volume, .brightness] {
            let fake = FakeControl()
            let action = SpiraAction(name: "Control", icon: "speaker", configuration: configuration)
            let session = try XCTUnwrap(try ContinuousActionSession.start(action: action, provider: fake.provider).get())
            XCTAssertTrue(fake.writes.isEmpty)
            XCTAssertTrue(session.update(normalizedDelta: 0, valid: { true }))
            XCTAssertTrue(fake.writes.isEmpty)
            XCTAssertTrue(session.update(normalizedDelta: 0.11, valid: { true }))
            XCTAssertEqual(session.currentValue, 0.6, accuracy: 0.00001)
            session.cancel()
            XCTAssertEqual(fake.value!, 0.4, accuracy: 0.00001)
        }
    }

    func testContinuousRangeClampsAndNeutralRestoresInitialOutsideRange() throws {
        let fake = FakeControl()
        fake.value = 0.9
        let session = try makeSession(fake, .init(minimum: 0.2, maximum: 0.6))
        XCTAssertTrue(session.update(normalizedDelta: -0.01, valid: { true }))
        XCTAssertEqual(session.currentValue, 0.6, accuracy: 0.00001)
        XCTAssertTrue(session.update(normalizedDelta: -2, valid: { true }))
        XCTAssertEqual(session.currentValue, 0.2, accuracy: 0.00001)
        XCTAssertTrue(session.update(normalizedDelta: 0, valid: { true }))
        XCTAssertEqual(session.currentValue, 0.9, accuracy: 0.00001)
    }

    func testExternalChangesEndOwnershipAndAreNeverOverwrittenByCancel() throws {
        let fake = FakeControl()
        let session = try makeSession(fake, nil)
        XCTAssertTrue(session.update(normalizedDelta: 0.11, valid: { true }))
        fake.value = 0.8
        let writes = fake.writes.count
        XCTAssertFalse(session.update(normalizedDelta: 0.2, valid: { true }))
        XCTAssertFalse(session.isActive)
        XCTAssertEqual(session.failure, .ownershipLost)
        session.cancel()
        XCTAssertEqual(fake.writes.count, writes)
        XCTAssertEqual(fake.value, 0.8)
    }

    func testReadAndWriteFailuresStopSessionAndInvalidInputDoesNotWrite() throws {
        let fake = FakeControl()
        let session = try makeSession(fake, nil)
        XCTAssertFalse(session.update(normalizedDelta: .nan, valid: { true }))
        XCTAssertFalse(session.isActive)
        XCTAssertTrue(fake.writes.isEmpty)
        let failingSession = try makeSession(fake, nil)
        fake.succeeds = false
        XCTAssertFalse(failingSession.update(normalizedDelta: 0.1, valid: { true }))
        XCTAssertFalse(failingSession.isActive)
        failingSession.cancel()
        XCTAssertTrue(fake.writes.isEmpty)
        fake.value = nil
        assertFailure(.readUnavailable, ContinuousActionSession.start(action: action, provider: fake.provider))
    }

    func testInvalidMappingAndUnavailableProviderNeverStart() {
        let fake = FakeControl()
        assertFailure(.invalidInput, ContinuousActionSession.start(action: action,
            valueMapping: .init(minimum: 0.6, maximum: 0.2), provider: fake.provider))
        XCTAssertTrue(fake.writes.isEmpty)
        fake.value = .infinity
        assertFailure(.readUnavailable, ContinuousActionSession.start(action: action, provider: fake.provider))
    }

    func testBrightnessSharesSmoothBoundsAndCancelLifecycle() throws {
        let fake = FakeControl()
        let brightness = SpiraAction(name: "Brightness", icon: "sun.max", configuration: .brightness)
        let session = try XCTUnwrap(try ContinuousActionSession.start(action: brightness,
            valueMapping: .init(minimum: 0.2, maximum: 0.6), provider: fake.provider).get())
        XCTAssertTrue(fake.writes.isEmpty)
        XCTAssertTrue(session.update(normalizedDelta: 0.001, valid: { true }))
        XCTAssertEqual(session.currentValue, 0.4 + 0.001 / 0.55 * 0.4, accuracy: 0.00001)
        session.cancel()
        XCTAssertEqual(fake.value!, 0.4, accuracy: 0.00001)
    }

    func testExternalChangeImmediatelyBeforeCancelIsPreserved() throws {
        let fake = FakeControl()
        let session = try makeSession(fake, nil)
        XCTAssertTrue(session.update(normalizedDelta: 0.11, valid: { true }))
        fake.value = 0.7
        let writes = fake.writes.count
        session.cancel()
        XCTAssertEqual(fake.value, 0.7)
        XCTAssertEqual(fake.writes.count, writes)
        XCTAssertFalse(session.isActive)
    }

    func testRecoveredWriteFailureCanRollbackButCannotResumeUpdates() throws {
        let fake = FakeControl()
        let session = try makeSession(fake, nil)
        XCTAssertTrue(session.update(normalizedDelta: 0.11, valid: { true }))
        fake.succeeds = false
        XCTAssertFalse(session.update(normalizedDelta: 0.2, valid: { true }))
        fake.succeeds = true
        XCTAssertFalse(session.update(normalizedDelta: 0.3, valid: { true }))
        session.cancel()
        XCTAssertEqual(fake.value!, 0.4, accuracy: 0.00001)
        let writes = fake.writes.count
        session.cancel()
        XCTAssertEqual(fake.writes.count, writes)
    }

    func testFailureReasonRemainsAvailableAndDoesNotAdvanceDisplayedValue() throws {
        let fake = FakeControl()
        let session = try makeSession(fake, nil)
        XCTAssertTrue(session.update(normalizedDelta: 0.11, valid: { true }))
        let value = session.currentValue
        fake.succeeds = false
        XCTAssertFalse(session.update(normalizedDelta: 0.2, valid: { true }))
        XCTAssertEqual(session.failure, .writeFailed)
        XCTAssertEqual(session.currentValue, value)
        fake.value = nil
        session.cancel()
        XCTAssertEqual(session.failure, .writeFailed)
    }

    func testCapturedTargetLossAndLateUpdatesNeverWrite() throws {
        let fake = FakeControl()
        var available = true
        let provider = ContinuousActionSession.ValueProvider(isAvailable: { available },
            read: { fake.value }, write: { fake.value = $0; fake.writes.append($0); return true })
        let session = try XCTUnwrap(try ContinuousActionSession.start(action: action, provider: provider).get())
        XCTAssertTrue(session.update(normalizedDelta: 0.1, valid: { true }))
        let writes = fake.writes.count
        available = false
        XCTAssertFalse(session.update(normalizedDelta: 0.2, valid: { true }))
        XCTAssertEqual(session.failure, .targetUnavailable)
        available = true
        session.cancel()
        XCTAssertFalse(session.update(normalizedDelta: 0.3, valid: { true }))
        XCTAssertEqual(fake.writes.count, writes)
    }

    func testRepeatedMappedValuesDeduplicateAndCancelIsTerminal() throws {
        let fake = FakeControl()
        let session = try makeSession(fake, .init(minimum: 0.2, maximum: 0.8))
        XCTAssertTrue(session.update(normalizedDelta: 0.01, valid: { true }))
        let writes = fake.writes.count
        for _ in 0..<100 { XCTAssertTrue(session.update(normalizedDelta: 0.01, valid: { true })) }
        XCTAssertEqual(fake.writes.count, writes)
        session.cancel()
        let afterCancel = fake.writes.count
        XCTAssertFalse(session.update(normalizedDelta: 0.5, valid: { true }))
        session.cancel()
        XCTAssertEqual(fake.writes.count, afterCancel)
    }

    func testUnavailableAndUnsupportedTargetsDoNotReadOrWrite() {
        let provider = ContinuousActionSession.ValueProvider(isAvailable: { false },
            read: { XCTFail("Unavailable target must not read"); return nil },
            write: { _ in XCTFail("Start must not write"); return false })
        assertFailure(.targetUnavailable, ContinuousActionSession.start(action: action, provider: provider))
        let oneShot = SpiraAction(name: "App", icon: "app", configuration: .launchApplication(bundleIdentifier: "example.app"))
        assertFailure(.unsupportedAction, ContinuousActionSession.start(action: oneShot, provider: provider))
    }

    func testInvalidInitialValuesAreReadFailures() {
        let fake = FakeControl()
        for value: Float in [-0.1, 1.1, .nan, .infinity] {
            fake.value = value
            assertFailure(.readUnavailable, ContinuousActionSession.start(action: action, provider: fake.provider))
        }
        XCTAssertTrue(fake.writes.isEmpty)
    }

    func testRestoreResultIsIdempotentAndReportsWriteFailure() throws {
        let fake = FakeControl()
        let session = try makeSession(fake, nil)
        XCTAssertTrue(session.update(normalizedDelta: 0.1, valid: { true }))
        fake.succeeds = false
        XCTAssertEqual(session.cancel(), .failed(.writeFailed))
        let value = fake.value
        fake.succeeds = true
        XCTAssertEqual(session.cancel(), .failed(.writeFailed))
        XCTAssertEqual(fake.value, value)
    }

    private func assertFailure(_ expected: ContinuousActionSession.Failure,
                               _ result: Result<ContinuousActionSession, ContinuousActionSession.Failure>,
                               file: StaticString = #filePath, line: UInt = #line) {
        guard case .failure(let actual) = result else { return XCTFail("Expected failure", file: file, line: line) }
        XCTAssertEqual(actual, expected, file: file, line: line)
    }

    private var action: SpiraAction {
        SpiraAction(name: "Volume", icon: "speaker", configuration: .volume)
    }

    private func makeSession(_ fake: FakeControl, _ mapping: ExtensionValueMapping?) throws -> ContinuousActionSession {
        try XCTUnwrap(try ContinuousActionSession.start(action: action, valueMapping: mapping, provider: fake.provider).get())
    }
}

extension ContinuousActionSessionTests {
    func testDeviceObservationSeparatesNoOpWriteAndRollback() throws {
        let fake = FakeControl()
        var events: [String] = []
        let observe: ContinuousActionSession.Observer = { events.append(String(describing: $0)) }
        let session = try ContinuousActionSession.start(action: .init(name: "Volume", icon: "speaker", configuration: .volume),
            provider: fake.provider, observe: observe).get()
        XCTAssertEqual(events, ["readBegin", "readEnd"])
        events.removeAll()
        XCTAssertTrue(session.update(normalizedDelta: 0, valid: { true }, observe: observe))
        XCTAssertEqual(events, ["readBegin", "readEnd"])
        events.removeAll()
        XCTAssertTrue(session.update(normalizedDelta: 0.1, valid: { true }, observe: observe))
        XCTAssertEqual(events, ["readBegin", "readEnd", "writeBegin", "writeEnd"])
        events.removeAll()
        XCTAssertEqual(session.cancel(observe: observe), .restored)
        XCTAssertEqual(events, ["readBegin", "readEnd", "writeBegin", "writeEnd"])
        events.removeAll()
        XCTAssertEqual(session.cancel(observe: observe), .restored)
        XCTAssertTrue(events.isEmpty, "A repeated cancel must not write or fabricate another observation")
    }
}
