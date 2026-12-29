import SpiraExtensionIO
import CoreGraphics
import XCTest
import SpiraExtensionKit

@MainActor final class ValueMappingIntegrationTests: XCTestCase {
    func testExecutionSnapshotUsesInjectedRecipesAndDoesNotChangeWithLaterEdits() async throws {
        var binding = try XCTUnwrap(SpiraConfiguration.demo.defaultProfile.gestureBindings.first { $0.startRegion == .bottom })
        binding.interaction = .continuous(.init(actionID: "control.volume", valueMapping: .init(minimum: 0.2, maximum: 0.6)))
        binding.tuning = ContinuousControlTuning.defaults(for: binding.interaction)
        let captured = try XCTUnwrap(ResolvedGesture(binding: binding, actions: SpiraConfiguration.demo.actions)!)
        XCTAssertEqual(captured.snapshot.valueMapping, .init(minimum: 0.2, maximum: 0.6))
        binding.interaction = .continuous(.init(actionID: "control.volume", valueMapping: .init(minimum: 0.1, maximum: 0.9)))
        binding.tuning = ContinuousControlTuning.defaults(for: binding.interaction)
        let next = try XCTUnwrap(ResolvedGesture(binding: binding, actions: captured.actions)!)
        XCTAssertEqual(next.snapshot.valueMapping, .init(minimum: 0.1, maximum: 0.9))
        binding.tuning!.neutralDistance = 0.2
        XCTAssertNotEqual(captured.snapshot.neutralDistance, binding.neutralDistance)
        XCTAssertEqual(captured.snapshot.valueMapping, .init(minimum: 0.2, maximum: 0.6))
    }

    func testMissingOriginDoesNotAffectTheExecutionSnapshot() async throws {
        var binding = try XCTUnwrap(SpiraConfiguration.demo.defaultProfile.gestureBindings.first)
        binding.origin = .init(packageID: "missing.package", packageVersion: "1.0.0", contentKind: .gesture, contentID: "missing")
        XCTAssertNotNil(ResolvedGesture(binding: binding, actions: []))
    }

    func testNativeAndSDKShareMappingPolicyValidation() async throws {
        let policy = ExtensionValueMappingPolicy(editableFields: [.range, .range])
        var configuration = SpiraConfiguration.demo
        let index = configuration.profiles[0].gestureBindings.firstIndex { $0.startRegion == .bottom }!
        configuration.profiles[0].fixtureGesture(index) { $0.interaction = .continuous(.init(
            actionID: "control.volume", valueMapping: .init(), valueMappingPolicy: policy)); $0.editingPolicy = .unrestricted }
        configuration.fixtureAddDialAction(.init(id: "control.volume", name: "Volume", icon: "speaker", configuration: .volume))
        configuration.fixtureConstructOwners()
        XCTAssertFalse(ExtensionValueMappingValidation.diagnostics(mapping: .init(), policy: policy, path: "control").isEmpty)
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
    }

    func testUnmigratedValueControlPackageIsRejectedWithoutChangingSource() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder = root.appendingPathComponent("Extensions/Examples/value-controls")
        let manifest = folder.appendingPathComponent("manifest.json")
        let original = try Data(contentsOf: manifest)
        XCTAssertThrowsError(try ExtensionPackageLoader.load(from: folder))
        XCTAssertEqual(try Data(contentsOf: manifest), original)
    }
    func testCurrentSchemaRejectsOlderAndDisabledContinuousDocuments() throws {
        var configuration = SpiraConfiguration.demo
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(configuration)) as? [String: Any])
        object["schemaVersion"] = 2
        XCTAssertThrowsError(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONSerialization.data(withJSONObject: object)))
        let index = try XCTUnwrap(configuration.profiles[0].gestureBindings.firstIndex { $0.id == "bottom" })
        configuration.profiles[0].fixtureGesture(index) { $0.isEnabled = false }
        configuration.profiles[0].fixtureGesture(index) { $0.interaction = .continuous(.init(actionID: "control.volume")); $0.editingPolicy = .unrestricted }
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
        XCTAssertFalse(configuration.resolvedGestures(for: nil).contains { $0.binding.id == "bottom" })
    }

    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
    private func feature(_ store: ConfigurationStore, catalog: [GestureSourceDefinition]) -> SettingsFeatureModel {
        .init(dependencies: .init(load: { store.snapshot() }, configurationAccess: .memory(load: { store.snapshot() }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                try store.commit(next, previous: previous)
            }),
            chooseApplication: { nil }, contentCatalog: { config, locale, _ in try .fixture(configuration: config, locale: locale, gestures: catalog) }))
    }
    func testValueMappingCannotBeEditedOnCurrentWindowGesture() throws {
        let store = ConfigurationStore(fileURL: try directory().appendingPathComponent("config.json"))
        let before = store.snapshot()
        let service = GestureConfigurationTestHarness(store: store)
        let target = GestureControlTarget(profileID: "default", edge: "bottom", preview: true,
            valueMapping: .init(minimum: 0.2, maximum: 0.8))
        let result = service.handle(.init(operation: .tuneGesture, gesture: target))
        XCTAssertFalseValue(result.success)
        XCTAssertEqual(store.snapshot(), before)
    }
    func testCurrentSchemaKeepsExplicitRegionsAndSnapshotsPreserveMappings() async throws {
        var configuration = SpiraConfiguration.demo
        configuration.profiles[0].fixtureGesture(0) { $0.triggerSize.length = 0.25 }
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(configuration)) as? [String: Any])
        object["schemaVersion"] = SpiraConfiguration.currentSchemaVersion
        let decoded = try JSONDecoder().decode(SpiraConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(decoded.profiles[0].gestureBindings[0].startRect, configuration.profiles[0].gestureBindings[0].startRect)
        XCTAssertEqual(decoded.schemaVersion, SpiraConfiguration.currentSchemaVersion)
    }
    func testEngineCarriesSnapshottedBoundsAndPreservesTravelFeedback() async throws {
        for edge in [GestureStartRegion.bottom, .left] {
            var binding = try XCTUnwrap(SpiraConfiguration.demo.defaultProfile.gestureBindings.first { $0.startRegion == edge })
            binding.interaction = .continuous(.init(actionID: "control.volume", valueMapping: .init(minimum: 0.2, maximum: 0.8))); binding.editingPolicy = .unrestricted
            binding.tuning = ContinuousControlTuning.defaults(for: binding.interaction)
            binding.tuning = .init()
            let resolved = ResolvedGesture(binding: binding, actions: SpiraConfiguration.demo.actions + [
                .init(id: "control.volume", name: "Volume", icon: "speaker", configuration: .volume)
            ])!
            let engine = InteractionEngine()
            let origin = binding.fixedOrigin
            func frame(_ distance: Double, _ time: Double) -> TouchFrame {
                .init(deviceID: 1, time: time, fingers: [.init(id: 1,
                    x: origin.x + (binding.axis == .horizontal ? distance : 0),
                    y: origin.y + (binding.axis == .vertical ? distance : 0), state: 4)])
            }
            _ = engine.process(frame(0, 0),
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [resolved], dial: SpiraConfiguration.demo.resolvedDial(for: nil)) })
            let effects = engine.process(frame(0.2, 0.01),
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [], dial: SpiraConfiguration.demo.resolvedDial(for: nil)) })
            XCTAssertTrueValue(effects.contains { if case .continuous(_, _, let mapping) = $0 { return mapping == .init(minimum: 0.2, maximum: 0.8) }; return false })
            let moved = engine.process(frame(0.35, 0.02),
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [], dial: SpiraConfiguration.demo.resolvedDial(for: nil)) })
            XCTAssertTrueValue(moved.contains { if case .tick = $0 { return true }; return false })
        }
    }
}

/// Captured native display targets collaborating with the generic session boundary.
final class DisplayBrightnessIntegrationTests: XCTestCase {
    func testBrightnessCapabilityStopsBeforeReadingOrWriting() {
        var reads = 0; var writes = 0
        let target = DisplayBrightness.Target(displayID: 42, supportsControl: { false },
            isOnline: { _ in true }, read: { _ in reads += 1; return 0.5 },
            write: { _, _ in writes += 1; return true })
        let provider = ContinuousActionSession.ValueProvider(supportsControl: { target.isControlSupported },
            isAvailable: { target.isAvailable }, read: { target.read() }, write: { target.write($0) })
        let result = ContinuousActionSession.start(action: .init(name: "Brightness", icon: "sun.max", configuration: .brightness), provider: provider)
        guard case .failure(.controlUnsupported) = result else { return XCTFail("Expected unsupported control") }
        XCTAssertNil(target.read()); XCTAssertFalse(target.write(0.6))
        XCTAssertEqual(reads, 0); XCTAssertEqual(writes, 0)
    }

    func testBrightnessCapturedMetadataAndDisconnectDoNotRedirectOrRestore() throws {
        var online = true; var value: Float = 0.5; var touched: [CGDirectDisplayID] = []
        let target = DisplayBrightness.Target(displayID: 42, isBuiltIn: true, isOnline: { _ in online },
            read: { id in touched.append(id); return value },
            write: { next, id in touched.append(id); value = next; return true })
        let provider = ContinuousActionSession.ValueProvider(targetDescription: .display(isBuiltIn: target.isBuiltIn),
            supportsControl: { target.isControlSupported }, isAvailable: { target.isAvailable },
            read: { target.read() }, write: { target.write($0) })
        let session = try ContinuousActionSession.start(action: .init(name: "Brightness", icon: "sun.max", configuration: .brightness), provider: provider).get()
        XCTAssertEqual(session.targetDescription, .display(isBuiltIn: true))
        XCTAssertTrue(session.update(normalizedDelta: 0.05, valid: { true }))
        online = false
        XCTAssertFalse(session.update(normalizedDelta: 0.1, valid: { true }))
        XCTAssertEqual(session.failure, .targetUnavailable)
        let count = touched.count; online = true
        XCTAssertEqual(session.cancel(), .skipped(.targetUnavailable))
        XCTAssertEqual(touched.count, count); XCTAssertEqual(Set(touched), [42])
    }

    func testBrightnessTargetRejectsInvalidProviderValuesAndPropagatesWriteFailure() {
        var current: Float? = 0.4
        let target = DisplayBrightness.Target(displayID: 42, isOnline: { _ in true }, read: { _ in current }, write: { _, _ in false })
        for value: Float in [-0.1, 1.1, .nan, .infinity] {
            current = value
            XCTAssertNil(target.read())
            XCTAssertFalse(target.write(value))
        }
        current = 0.4
        XCTAssertEqual(target.read(), 0.4)
        XCTAssertFalse(target.write(0.5))
    }
}

final class SystemVolumeIntegrationTests: XCTestCase {
    private final class Device {
        var defaultID: UInt32? = 42
        var alive = true
        var value: Float = 0.4
        var discoveryCalls = 0
        var resolutions = 0
        var availabilityReads = 0
        var reads = 0
        var writes = 0
        var observedIDs: [UInt32] = []
        var readOnly = false
        var primaryReadFails = false
        var primaryWriteFails = false
        var readSelectors: [UInt32] = []
        var writeSelectors: [UInt32] = []
        private let primary: UInt32 = 0x766D_7663
        var operations: SystemVolume.Operations { .init(defaultDevice: {
            self.resolutions += 1; return self.defaultID
        }, isAlive: {
            self.observedIDs.append($0); self.availabilityReads += 1; return self.alive
        }, hasProperty: { id, _ in
            self.observedIDs.append(id); self.discoveryCalls += 1; return true
        }, isSettable: { id, _ in
            self.observedIDs.append(id); self.discoveryCalls += 1; return !self.readOnly
        }, read: { id, selector in
            self.observedIDs.append(id); self.reads += 1; self.readSelectors.append(selector)
            return self.alive && !(self.primaryReadFails && selector == self.primary) ? self.value : nil
        }, write: { id, selector, value in
            self.observedIDs.append(id); self.writes += 1; self.writeSelectors.append(selector)
            guard self.alive, !(self.primaryWriteFails && selector == self.primary) else { return false }
            self.value = value; return true
        }) }
        func session() throws -> ContinuousActionSession {
            let target = try XCTUnwrap(SystemVolume.captureTarget(operations: operations))
            return try ContinuousActionSession.start(action: .init(name: "Volume", icon: "speaker", configuration: .volume),
                provider: .init(isAvailable: { target.isAvailable }, read: target.read, write: target.write)).get()
        }
    }

    func testCapabilitiesAreCapturedOnceAndLiveOwnershipUsesThreeCallsPerUpdate() throws {
        let device = Device()
        let session = try device.session()
        XCTAssertEqual(device.discoveryCalls, 4)
        device.defaultID = 99
        for index in 1...120 {
            XCTAssertTrue(session.update(normalizedDelta: Double(index) / 1000, valid: { true }))
        }
        XCTAssertEqual(device.resolutions, 1)
        XCTAssertEqual(device.discoveryCalls, 4, "No property discovery during movement")
        XCTAssertEqual(device.availabilityReads, 121)
        XCTAssertEqual(device.reads, 121, "Ownership still reads actual device state on every update")
        XCTAssertEqual(device.writes, 120)
        XCTAssertTrue(device.observedIDs.allSatisfy { $0 == 42 }, "Default-output changes must not redirect the captured target")
    }

    func testCachedCapabilitiesPreserveFallbackOnReadAndWriteFailure() throws {
        let device = Device()
        device.primaryReadFails = true; device.primaryWriteFails = true
        let session = try device.session()
        XCTAssertTrue(session.update(normalizedDelta: 0.01, valid: { true }))
        XCTAssertEqual(device.readSelectors.count, 4)
        XCTAssertEqual(device.writeSelectors.count, 2)
        XCTAssertNotEqual(device.writeSelectors[0], device.writeSelectors[1])
        XCTAssertEqual(device.discoveryCalls, 4)
        XCTAssertEqual(session.currentValue, device.value)
    }

    func testExternalVolumeChangeStopsWritesAndRollback() throws {
        let device = Device()
        let session = try device.session()
        XCTAssertTrue(session.update(normalizedDelta: 0.01, valid: { true }))
        device.value = 0.9
        XCTAssertFalse(session.update(normalizedDelta: 0.02, valid: { true }))
        XCTAssertEqual(session.failure, .ownershipLost)
        XCTAssertEqual(session.cancel(), .skipped(.ownershipLost))
        XCTAssertEqual(device.writes, 1)
        XCTAssertEqual(device.value, 0.9)
    }

    func testDeviceLossStopsBeforeReadingOrWritingAndNeverRecaptures() throws {
        let device = Device()
        let session = try device.session()
        device.alive = false; device.defaultID = 99
        XCTAssertFalse(session.update(normalizedDelta: 0.01, valid: { true }))
        XCTAssertEqual(session.failure, .targetUnavailable)
        XCTAssertEqual(device.reads, 1)
        XCTAssertEqual(device.writes, 0)
        XCTAssertEqual(device.resolutions, 1)
    }

    func testReadOnlyTargetCannotWriteAndInvalidValuesNeverReachDevice() throws {
        let device = Device()
        device.readOnly = true
        let session = try device.session()
        XCTAssertFalse(session.update(normalizedDelta: 0.01, valid: { true }))
        XCTAssertEqual(session.failure, .writeFailed)
        XCTAssertEqual(device.writes, 0)
        let target = try XCTUnwrap(SystemVolume.captureTarget(operations: Device().operations))
        XCTAssertFalse(target.write(.nan)); XCTAssertFalse(target.write(-0.1)); XCTAssertFalse(target.write(1.1))
    }

    func testMissingDefaultDeviceDoesNotProbeProperties() {
        let device = Device()
        device.defaultID = nil
        XCTAssertNil(SystemVolume.captureTarget(operations: device.operations))
        XCTAssertEqual(device.discoveryCalls, 0)
    }
}
