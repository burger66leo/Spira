import XCTest

@MainActor final class ActionExecutorTests: XCTestCase {
    private let context = ActionContext(frontmostPID: 42, frontmostBundleIdentifier: "example.app")
    private var volume: SpiraAction { .init(name: "Volume", icon: "speaker", configuration: .volume) }
    private var window: SpiraAction { .init(name: "Window", icon: "window", configuration: .windowCommand(.leftHalf)) }
    private var launch: SpiraAction { .init(name: "App", icon: "app", configuration: .launchApplication(bundleIdentifier: "example.app")) }

    @MainActor private final class Fixture {
        var policy = ExecutionDecision.run
        var requests = 0
        var captures = 0
        var foreground: String? = "example.app"
        var foregroundPID: Int32? = 42
        var windowValidity: (() -> Bool)?
        var windowCompletion: ((ActionResult) -> Void)?
        var captureResult: Result<ContinuousActionSession.ValueProvider, ContinuousActionSession.Failure> = .failure(.targetUnavailable)
        var afterCapture: (() -> Void)?
        lazy var executor = ActionExecutor(dependencies: .init(policy: { self.policy }, request: { _, _, _, completion in
            self.requests += 1; completion(.requested)
        }, executeWindow: { _, _, valid, completion in
            self.windowValidity = valid; self.windowCompletion = completion
        }, foreground: { self.foreground }, foregroundPID: { self.foregroundPID }, captureControl: { _ in
            self.captures += 1; self.afterCapture?(); return self.captureResult
        }))
    }

    @MainActor func testEligibilityDiagnosticsRemainTypedUntilPresentation() {
        let executor = ActionExecutor(dependencies: .init(policy: { .run },
            request: { _, _, _, _ in XCTFail("Rejected action reached the platform") },
            executeWindow: { _, _, _, _ in XCTFail("Rejected action reached window execution") },
            captureControl: { _ in .failure(.unsupportedAction) }))
        let action = SpiraAction(name: "fixture", icon: "keyboard", configuration: .macOSShortcut(""))
        // Use the same local-setup fixture contract as ordinary editor validation.
        var result: ActionResult?
        executor.execute(action, context: .init(frontmostPID: nil, frontmostBundleIdentifier: nil), valid: { true }) { result = $0 }
        XCTAssertEqual(result, .eligibility(.localSetupRequired))
        XCTAssertEqual(result?.receipt.status, .unavailable)
        XCTAssertEqual(result?.errorMessage, String(localized: L10n.System.localSetupRequired))
    }

    func testSuppressionAndInvalidContactsDoNotReachAdapters() {
        let f = Fixture()
        f.policy = .suppress
        f.executor.execute(launch, context: context, valid: { true }) { XCTAssertEqual($0, .suppressed) }
        assertStartFailure(.suppressed, f.executor.beginContinuous(volume, valid: { true }))
        f.policy = .run
        f.executor.execute(launch, context: context, valid: { false }) { XCTAssertEqual($0, .suppressed) }
        assertStartFailure(.suppressed, f.executor.beginContinuous(volume, valid: { false }))
        XCTAssertEqual(f.requests, 0); XCTAssertEqual(f.captures, 0)
    }

    func testRestrictedEffectsRequireCapturedAndActualAppAndNeverReviveAnOldContact() {
        let f = Fixture()
        var restricted = window; restricted.scope = .applications(bundleIdentifiers: ["example.app"])
        let permit = InteractionExecutionPermit(); permit.setEnabled(true)
        let ticket = permit.capture()
        f.executor.execute(restricted, context: context, valid: { permit.isValid(ticket) }) { _ in }
        XCTAssertTrue(f.windowValidity?() == true)
        f.foreground = "other.app"; permit.setEnabled(false); permit.setEnabled(true)
        XCTAssertFalse(f.windowValidity?() == true)
        f.foreground = "example.app"
        XCTAssertFalse(f.windowValidity?() == true)
        f.windowValidity = nil
        f.foregroundPID = 99
        f.executor.execute(restricted, context: context, valid: { true }) { XCTAssertEqual($0, .suppressed) }
        XCTAssertNil(f.windowValidity)
        f.foregroundPID = 42; f.foreground = nil
        f.executor.execute(restricted, context: context, valid: { true }) { XCTAssertEqual($0, .suppressed) }
        XCTAssertNil(f.windowValidity)
        var scalar = volume; scalar.scope = restricted.scope
        assertStartFailure(.suppressed, f.executor.beginContinuous(scalar, context: context, valid: { true }))
        f.foreground = "example.app"
        assertStartFailure(.suppressed, f.executor.beginContinuous(scalar, valid: { true }))
        XCTAssertEqual(f.captures, 0)
    }

    func testRestrictedContinuousCaptureRechecksPIDBeforeStartingTheSession() {
        let f = Fixture()
        var scoped = volume; scoped.scope = .applications(bundleIdentifiers: ["example.app"])
        f.afterCapture = { f.foregroundPID = 99 }
        assertStartFailure(.suppressed, f.executor.beginContinuous(scoped, context: context, valid: { true }))
        XCTAssertEqual(f.captures, 1)
        XCTAssertEqual(f.requests, 0)
    }

    func testWindowWorkerReceivesLiveValidityAndPolicyAndFinalReceipt() {
        let f = Fixture(); var valid = true; var result: ActionResult?
        f.executor.execute(window, context: context, valid: { valid }) { result = $0 }
        XCTAssertTrue(f.windowValidity?() == true)
        f.policy = .suppress
        XCTAssertFalse(f.windowValidity?() == true)
        f.policy = .run; valid = false
        XCTAssertFalse(f.windowValidity?() == true)
        XCTAssertNil(result)
        f.windowCompletion?(.suppressed)
        XCTAssertEqual(result, .suppressed)
        XCTAssertEqual(f.requests, 0)
    }

    func testOneShotRequestPreservesRequestedReceipt() {
        let f = Fixture()
        f.executor.execute(launch, context: context, valid: { true }) { XCTAssertEqual($0, .requested) }
        XCTAssertEqual(f.requests, 1)
    }

    func testEligibilityAndUnsupportedContinuousActionNeverCapture() {
        let f = Fixture(); var disabled = volume; disabled.isEnabled = false
        assertStartFailure(.actionDisabled, f.executor.beginContinuous(disabled, valid: { true }))
        let setup = SpiraAction(name: "Setup", icon: "app", configuration: .needsLocalSetup(.shellCommand))
        assertStartFailure(.localSetupRequired, f.executor.beginContinuous(setup, valid: { true }))
        assertStartFailure(.control(.unsupportedAction), f.executor.beginContinuous(launch, valid: { true }))
        XCTAssertEqual(f.captures, 0)
    }

    func testStartFailuresRemainDistinctAndSuccessfulStartDoesNotWrite() throws {
        let f = Fixture(); var writes = 0
        assertStartFailure(.control(.targetUnavailable), f.executor.beginContinuous(volume, valid: { true }))
        f.captureResult = .success(.init(read: { nil }, write: { _ in writes += 1; return true }))
        assertStartFailure(.control(.readUnavailable), f.executor.beginContinuous(volume, valid: { true }))
        f.captureResult = .success(.init(read: { 0.4 }, write: { _ in writes += 1; return true }))
        _ = try f.executor.beginContinuous(volume, valid: { true }).get()
        XCTAssertEqual(writes, 0)
    }

    func testPolicyAndContactAreRecheckedAfterCapture() {
        let f = Fixture(); var reads = 0; var valid = true
        f.captureResult = .success(.init(read: { reads += 1; return 0.4 }, write: { _ in XCTFail("Unexpected write"); return false }))
        f.afterCapture = { f.policy = .suppress }
        assertStartFailure(.suppressed, f.executor.beginContinuous(volume, valid: { valid }))
        f.policy = .run; f.afterCapture = { valid = false }
        assertStartFailure(.suppressed, f.executor.beginContinuous(volume, valid: { valid }))
        XCTAssertEqual(reads, 0)
    }

    private func assertStartFailure(_ expected: ActionExecutor.ContinuousStartFailure,
                                    _ result: Result<ContinuousActionSession, ActionExecutor.ContinuousStartFailure>,
                                    file: StaticString = #filePath, line: UInt = #line) {
        guard case .failure(let actual) = result else { return XCTFail("Expected start failure", file: file, line: line) }
        XCTAssertEqual(actual, expected, file: file, line: line)
    }
}


@MainActor final class ApplicationCatalogModelTests: XCTestCase {
    private final class Loader {
        var calls = 0
        var pending: [CheckedContinuation<[SettingsApplication], Never>] = []
        var started: (() -> Void)?
        var catalog: SettingsApplicationCatalog { .init(load: { _ in
            self.calls += 1
            return await withCheckedContinuation { continuation in
                self.pending.append(continuation); self.started?()
            }
        }) }
        func reply(_ index: Int, name: String) {
            pending[index].resume(returning: [.init(name: name, bundleIdentifier: "fixture.app")])
        }
    }

    func testConcurrentWaitersShareScanAndCancelledWaiterDoesNotCancelOwner() async {
        let model = ApplicationCatalogModel(), loader = Loader()
        let started = expectation(description: "One scan")
        loader.started = { started.fulfill() }
        let first = Task { await model.refresh(selectedIDs: ["fixture.app"], catalog: loader.catalog) }
        await fulfillment(of: [started], timeout: 2)
        let joined = expectation(description: "Second waiter joined")
        let second = Task {
            joined.fulfill()
            await model.refresh(selectedIDs: ["fixture.app"], catalog: loader.catalog)
        }
        await fulfillment(of: [joined], timeout: 2); second.cancel()
        XCTAssertEqual(loader.calls, 1)
        loader.reply(0, name: "Latest")
        await first.value; await second.value
        XCTAssertEqual(model.applications.first?.name, "Latest"); XCTAssertTrue(model.loaded)
    }

    func testCloseCancelsScanAndRejectsLateReply() async {
        let model = ApplicationCatalogModel(), loader = Loader()
        let started = expectation(description: "Scan started")
        loader.started = { started.fulfill() }
        let request = Task { await model.refresh(selectedIDs: ["fixture.app"], catalog: loader.catalog) }
        await fulfillment(of: [started], timeout: 2)
        model.cancel(); loader.reply(0, name: "Stale"); await request.value
        XCTAssertFalse(model.loaded); XCTAssertTrue(model.applications.isEmpty)
    }

    func testChangedTargetRejectsOldGenerationEvenIfOldReplyArrivesLast() async {
        let model = ApplicationCatalogModel(), loader = Loader()
        let firstStarted = expectation(description: "Old scan")
        loader.started = { firstStarted.fulfill() }
        let old = Task { await model.refresh(selectedIDs: ["old.app"], catalog: loader.catalog) }
        await fulfillment(of: [firstStarted], timeout: 2)
        let newStarted = expectation(description: "New scan")
        loader.started = { newStarted.fulfill() }
        let new = Task { await model.refresh(selectedIDs: ["new.app"], catalog: loader.catalog) }
        await fulfillment(of: [newStarted], timeout: 2)
        loader.reply(1, name: "New"); await new.value
        loader.reply(0, name: "Old"); await old.value
        XCTAssertEqual(model.applications.first?.name, "New"); XCTAssertTrue(model.loaded)
    }

    func testRefreshReplacesMetadataAndRemovalClearsOldTarget() async {
        let model = ApplicationCatalogModel()
        await model.refresh(selectedIDs: ["fixture.app"], catalog: .init(load: { _ in [.init(name: "Before", bundleIdentifier: "fixture.app")] }))
        await model.refresh(selectedIDs: ["fixture.app"], catalog: .init(load: { _ in [.init(name: "Renamed", bundleIdentifier: "fixture.app")] }))
        XCTAssertEqual(model.applications.first?.name, "Renamed")
        await model.refresh(selectedIDs: ["fixture.app"], catalog: .init(load: { _ in [] }))
        XCTAssertTrue(model.loaded); XCTAssertTrue(model.applications.isEmpty)
    }
}
