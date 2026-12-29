import XCTest

@MainActor final class OnboardingTests: XCTestCase {
    private final class Memory {
        var status = AppReadinessSnapshot()
        var started = false
        var completed: Int?
        var gates: [Bool] = []
        var accessibilityRequests = 0
        var monitoringRequests = 0
        var restarts = 0
        var refreshes = 0
        var reconnects = 0
        var dependencies: ReadinessDependencies {
            .init(readStatus: { self.status }, refreshRuntime: { self.refreshes += 1 },
                requestAccessibility: { self.accessibilityRequests += 1 },
                requestInputMonitoring: { self.monitoringRequests += 1 },
                reconnect: { self.reconnects += 1; self.status.inputSession += 1; self.status.hasReceivedFrame = false },
                relaunch: { self.restarts += 1 }, completedVersion: { self.completed },
                hasStartedSetup: { self.started }, markSetupStarted: { self.started = true },
                markCompleted: { self.completed = $0 }, setActionsEnabled: { self.gates.append($0) })
        }
        func makeReady() {
            status.accessibility = true; status.inputMonitoring = true
            status.deviceConnected = true; status.eventTapRunning = true
        }
    }
    func testConfigurationFailureStopsExecutionUntilRecovery() {
        var status = AppReadinessSnapshot(accessibility: true, inputMonitoring: true,
            deviceConnected: true, eventTapRunning: true, configurationAvailable: false)
        var enabled = true
        let coordinator = AppReadinessCoordinator(dependencies: .init(readStatus: { status },
            completedVersion: { OnboardingPlan.currentVersion }, setActionsEnabled: { enabled = $0 }))
        coordinator.prepare()
        XCTAssertFalse(enabled)
        XCTAssertFalse(coordinator.canExecute)
        XCTAssertEqual(coordinator.menuStatus, .configuration)
        status.configurationAvailable = true
        coordinator.refresh()
        XCTAssertTrue(enabled)
        XCTAssertTrue(coordinator.canExecute)
        XCTAssertEqual(coordinator.menuStatus, .running)
    }

    func testReconnectUsesOneOwnerRefreshAndRequiresFreshTouch() {
        let memory = Memory(); memory.completed = 1; memory.makeReady()
        let owner = AppReadinessCoordinator(dependencies: memory.dependencies)
        owner.prepare()
        let refreshes = memory.refreshes
        owner.onboarding.reconnect()
        XCTAssertEqual(memory.reconnects, 1)
        XCTAssertEqual(memory.refreshes, refreshes + 1)
        XCTAssertTrue(owner.canExecute)
        XCTAssertFalse(owner.onboarding.status.hasReceivedFrame)
        XCTAssertFalse(owner.onboarding.touchConfirmed)
    }

    func testInputFactsDoNotRefreshSystemPermissionsOrInventTouchFromOldSession() {
        let memory = Memory(); memory.makeReady()
        let owner = AppReadinessCoordinator(dependencies: memory.dependencies)
        owner.prepare(); owner.onboarding.prepare(kind: .review, status: memory.status)
        let refreshes = memory.refreshes
        memory.status.inputSession += 1; memory.status.touchSequence = 100
        owner.receiveInputFacts()
        XCTAssertFalse(owner.onboarding.touchConfirmed)
        memory.status.hasReceivedFrame = true; memory.status.touchSequence += 1
        owner.receiveInputFacts()
        XCTAssertTrue(owner.onboarding.status.hasReceivedFrame)
        XCTAssertTrue(owner.onboarding.touchConfirmed)
        XCTAssertEqual(memory.refreshes, refreshes)
    }

    func testFirstSetupDoesNotRequestPermissionsAutomaticallyAndRequiresAFreshTouch() {
        let memory = Memory()
        let coordinator = AppReadinessCoordinator(dependencies: memory.dependencies)
        coordinator.prepare()
        XCTAssertEqual(coordinator.route, .onboarding)
        XCTAssertEqual(coordinator.onboarding.step, .welcome)
        XCTAssertNil(memory.completed)
        XCTAssertFalse(coordinator.canExecute)
        XCTAssertEqual(memory.accessibilityRequests, 0)
        XCTAssertEqual(memory.monitoringRequests, 0)
        coordinator.onboarding.advance()
        XCTAssertEqual(coordinator.onboarding.step, .permissions)
        coordinator.onboarding.requestAccessibility()
        coordinator.onboarding.requestInputMonitoring()
        XCTAssertEqual(memory.accessibilityRequests, 1)
        XCTAssertEqual(memory.monitoringRequests, 1)
        memory.makeReady(); memory.status.touchSequence = 100
        coordinator.refresh()
        XCTAssertEqual(coordinator.onboarding.step, .permissions) // No automatic page removal.
        coordinator.onboarding.advance()
        XCTAssertEqual(coordinator.onboarding.step, .verification)
        coordinator.refresh()
        XCTAssertFalse(coordinator.onboarding.canAdvance) // Old contacts are not verification.
        XCTAssertFalse(coordinator.finish())
        memory.status.touchSequence += 1; coordinator.refresh()
        XCTAssertTrue(coordinator.onboarding.canAdvance)
        XCTAssertEqual(coordinator.onboarding.step, .verification)
        XCTAssertNil(memory.completed)
        XCTAssertTrue(coordinator.finish())
        XCTAssertEqual(coordinator.route, .workspace)
        XCTAssertTrue(coordinator.canExecute)
        XCTAssertEqual(memory.completed, OnboardingPlan.currentVersion)
        XCTAssertEqual(memory.gates.last, true)
    }
    func testAuthorizedFirstRunShowsAllPagesAndPersistsOnlyAfterVerifiedFinish() {
        let memory = Memory(); memory.makeReady()
        let coordinator = AppReadinessCoordinator(dependencies: memory.dependencies)
        coordinator.prepare()
        XCTAssertNil(memory.completed)
        coordinator.onboarding.advance()
        XCTAssertEqual(coordinator.onboarding.step, .permissions)
        coordinator.onboarding.advance()
        XCTAssertEqual(coordinator.onboarding.step, .verification)
        XCTAssertFalse(coordinator.finish())
        XCTAssertNil(memory.completed)
        memory.status.touchSequence += 1; coordinator.receiveInputFacts()
        XCTAssertEqual(coordinator.onboarding.step, .verification)
        XCTAssertNil(memory.completed)
        XCTAssertTrue(coordinator.finish())
        XCTAssertEqual(memory.completed, OnboardingPlan.currentVersion)
        XCTAssertEqual(coordinator.route, .workspace)
        XCTAssertTrue(coordinator.canExecute)
    }

    func testCompletedIntroductionDoesNotOverrideRevokedPermission() {
        let memory = Memory(); memory.completed = OnboardingPlan.currentVersion
        memory.status.touchSequence = 10
        let coordinator = AppReadinessCoordinator(dependencies: memory.dependencies)
        coordinator.prepare()
        XCTAssertTrue(coordinator.isPermissionRecoveryPresented)
        coordinator.dismissPermissionRecovery()
        XCTAssertEqual(coordinator.route, .workspace)
        XCTAssertFalse(coordinator.canExecute)
        XCTAssertTrue(coordinator.needsAttention)
        memory.makeReady(); coordinator.refresh()
        XCTAssertTrue(coordinator.canExecute)
        memory.status.accessibility = false; coordinator.refresh()
        XCTAssertFalse(coordinator.canExecute)
        XCTAssertEqual(coordinator.route, .workspace) // Repairs do not interrupt an editor.
    }
    func testHealthyReturningUserStartsInWorkspaceWithoutTouchingStoredVersion() {
        let memory = Memory(); memory.completed = 1; memory.started = true; memory.makeReady()
        let coordinator = AppReadinessCoordinator(dependencies: memory.dependencies)
        coordinator.prepare()
        XCTAssertEqual(coordinator.route, .workspace)
        XCTAssertTrue(coordinator.canExecute)
        coordinator.checkPermissionsWhenOpeningSettings()
        XCTAssertFalse(coordinator.isPermissionRecoveryPresented)
        XCTAssertEqual(coordinator.route, .workspace)
        XCTAssertTrue(coordinator.canExecute)
        XCTAssertEqual(memory.completed, 1)
        XCTAssertEqual(memory.restarts, 0)
    }
    func testRelaunchResumesEachMissingPermissionWithoutRequestingAccess() {
        for monitoring in [false, true] {
            for accessibility in [false, true] where !monitoring || !accessibility {
                let memory = Memory()
                let first = AppReadinessCoordinator(dependencies: memory.dependencies)
                first.prepare()
                XCTAssertFalse(memory.started)
                first.onboarding.advance()
                XCTAssertTrue(memory.started)
                memory.status.inputMonitoring = monitoring
                memory.status.accessibility = accessibility
                let next = AppReadinessCoordinator(dependencies: memory.dependencies)
                next.prepare()
                XCTAssertEqual(next.onboarding.step, .permissions)
                XCTAssertEqual(next.onboarding.status.inputMonitoring, monitoring)
                XCTAssertEqual(next.onboarding.status.accessibility, accessibility)
                XCTAssertFalse(next.canExecute)
                XCTAssertFalse(next.finish())
                XCTAssertNil(memory.completed)
                XCTAssertEqual(memory.monitoringRequests, 0)
                XCTAssertEqual(memory.accessibilityRequests, 0)
                XCTAssertEqual(memory.restarts, 0)
            }
        }
    }

    func testExplicitRestartOnPermissionsPreservesProgressWithoutCompletingSetup() {
        let memory = Memory()
        let owner = AppReadinessCoordinator(dependencies: memory.dependencies)
        owner.prepare(); owner.onboarding.advance(); owner.onboarding.restart()
        XCTAssertEqual(memory.restarts, 1)
        XCTAssertTrue(memory.started)
        XCTAssertNil(memory.completed)
        let next = AppReadinessCoordinator(dependencies: memory.dependencies)
        next.prepare()
        XCTAssertEqual(next.onboarding.step, .permissions)
        XCTAssertFalse(next.canExecute)
    }

    func testRelaunchWithGrantedPermissionsRequiresANewTouchBeforeCompletion() {
        let memory = Memory(); memory.makeReady()
        let first = AppReadinessCoordinator(dependencies: memory.dependencies)
        first.prepare(); first.onboarding.advance(); first.onboarding.advance()
        memory.status.touchSequence = 20; first.receiveInputFacts()
        XCTAssertTrue(first.onboarding.touchConfirmed)
        let next = AppReadinessCoordinator(dependencies: memory.dependencies)
        next.prepare()
        XCTAssertEqual(next.onboarding.step, .verification)
        XCTAssertFalse(next.onboarding.touchConfirmed)
        next.refresh()
        XCTAssertFalse(next.finish())
        XCTAssertFalse(next.canExecute)
        memory.status.touchSequence += 1; next.receiveInputFacts()
        XCTAssertTrue(next.finish())
        XCTAssertEqual(memory.completed, OnboardingPlan.currentVersion)
        XCTAssertTrue(next.canExecute)
    }

    func testBackToWelcomeDoesNotEraseStartedSetupAndRevocationResumesPermissions() {
        let memory = Memory(); memory.makeReady()
        let first = AppReadinessCoordinator(dependencies: memory.dependencies)
        first.prepare(); first.onboarding.advance(); first.onboarding.back()
        XCTAssertEqual(first.onboarding.step, .welcome)
        XCTAssertTrue(memory.started)
        memory.status.inputMonitoring = false
        let next = AppReadinessCoordinator(dependencies: memory.dependencies)
        next.prepare()
        XCTAssertEqual(next.onboarding.step, .permissions)
        XCTAssertFalse(next.canExecute)
    }

    func testStartedSetupWithGrantedPermissionsAndStoppedInputResumesVerificationBlocked() {
        let memory = Memory(); memory.makeReady(); memory.started = true
        memory.status.eventTapRunning = false
        let owner = AppReadinessCoordinator(dependencies: memory.dependencies)
        owner.prepare()
        XCTAssertEqual(owner.onboarding.step, .verification)
        XCTAssertFalse(owner.onboarding.canAdvance)
        XCTAssertFalse(owner.finish())
        XCTAssertEqual(memory.restarts, 0)
    }

    func testUnfinishedIntroductionReturnsOnNextLaunch() {
        let memory = Memory(); memory.makeReady()
        let coordinator = AppReadinessCoordinator(dependencies: memory.dependencies)
        coordinator.prepare()
        XCTAssertNil(memory.completed)
        XCTAssertFalse(coordinator.finish())
        let nextLaunch = AppReadinessCoordinator(dependencies: memory.dependencies)
        nextLaunch.prepare()
        XCTAssertEqual(nextLaunch.route, .onboarding)
        XCTAssertEqual(nextLaunch.onboarding.step, .welcome)
        XCTAssertFalse(nextLaunch.isPermissionRecoveryPresented)
        XCTAssertFalse(nextLaunch.canExecute)
    }
    func testUnfinishedIntroductionWithMissingPermissionsReturnsWithoutPrompting() {
        let memory = Memory()
        let firstLaunch = AppReadinessCoordinator(dependencies: memory.dependencies)
        firstLaunch.prepare()
        XCTAssertEqual(firstLaunch.route, .onboarding)
        XCTAssertFalse(firstLaunch.isPermissionRecoveryPresented)
        let nextLaunch = AppReadinessCoordinator(dependencies: memory.dependencies)
        nextLaunch.prepare()
        XCTAssertEqual(nextLaunch.route, .onboarding)
        XCTAssertEqual(nextLaunch.onboarding.step, .welcome)
        XCTAssertFalse(nextLaunch.isPermissionRecoveryPresented)
        XCTAssertFalse(nextLaunch.canExecute)
        XCTAssertEqual(memory.accessibilityRequests, 0)
        XCTAssertEqual(memory.monitoringRequests, 0)
    }
    func testDismissedRecoveryDoesNotReopenUntilSettingsAreOpenedAgain() {
        let memory = Memory(); memory.completed = 1
        let coordinator = AppReadinessCoordinator(dependencies: memory.dependencies)
        coordinator.prepare(); coordinator.dismissPermissionRecovery()
        coordinator.refresh(); coordinator.refresh()
        XCTAssertFalse(coordinator.isPermissionRecoveryPresented)
        coordinator.checkPermissionsWhenOpeningSettings()
        XCTAssertTrue(coordinator.isPermissionRecoveryPresented)
        memory.makeReady(); coordinator.refresh()
        XCTAssertTrue(coordinator.isPermissionRecoveryPresented) // Keep the user's context until they close it.
        XCTAssertTrue(coordinator.canExecute)
        coordinator.dismissPermissionRecovery()
        memory.status.inputMonitoring = false; coordinator.refresh()
        XCTAssertFalse(coordinator.canExecute)
        XCTAssertFalse(coordinator.isPermissionRecoveryPresented)
    }
    func testGrantingAccessDoesNotMeanTheInputPipelineIsConnected() {
        let memory = Memory(); memory.completed = 1
        memory.status.accessibility = true; memory.status.inputMonitoring = true
        let coordinator = AppReadinessCoordinator(dependencies: memory.dependencies)
        coordinator.prepare()
        XCTAssertEqual(coordinator.route, .workspace)
        XCTAssertFalse(coordinator.isPermissionRecoveryPresented)
        memory.status.touchSequence = 1; coordinator.refresh()
        XCTAssertFalse(coordinator.onboarding.touchConfirmed)
        XCTAssertFalse(coordinator.canExecute)
        XCTAssertEqual(memory.restarts, 0)
        coordinator.onboarding.restart()
        XCTAssertEqual(memory.restarts, 1)
    }
    func testReconnectOrRevocationInvalidatesPreviouslyConfirmedTouch() {
        let memory = Memory(); memory.makeReady()
        let coordinator = AppReadinessCoordinator(dependencies: memory.dependencies)
        coordinator.prepare()
        coordinator.onboarding.advance(); coordinator.onboarding.advance()
        memory.status.touchSequence = 1; coordinator.receiveInputFacts()
        XCTAssertTrue(coordinator.onboarding.touchConfirmed)
        memory.status.inputSession = 2; coordinator.refresh()
        XCTAssertFalse(coordinator.onboarding.touchConfirmed)
        XCTAssertFalse(coordinator.finish())
        memory.status.touchSequence = 2; coordinator.receiveInputFacts()
        XCTAssertTrue(coordinator.onboarding.touchConfirmed)
        memory.status.inputMonitoring = false
        XCTAssertFalse(coordinator.finish()) // Finish rechecks readiness, even before a UI refresh.
        XCTAssertNil(memory.completed)
        XCTAssertEqual(coordinator.route, .onboarding)
    }
    func testTouchReceptionNeverImpliesAuthorization() {
        let value = AppReadinessSnapshot(accessibility: true, inputMonitoring: false,
            deviceConnected: true, eventTapRunning: true, inputSession: 1, touchSequence: 500)
        XCTAssertFalse(value.permissionsGranted)
        XCTAssertFalse(value.isReady)
    }
    func testPermissionGuideRequestsOnlyTheSelectedPermissionAndRemainsStable() {
        let memory = Memory()
        let owner = AppReadinessCoordinator(dependencies: memory.dependencies)
        let model = owner.onboarding
        model.prepare(kind: .firstRun, status: memory.status)
        model.advance()
        XCTAssertEqual(model.firstMissingPermission, .inputMonitoring)
        model.request(.inputMonitoring)
        XCTAssertEqual(memory.monitoringRequests, 1)
        XCTAssertEqual(memory.accessibilityRequests, 0)
        memory.status.inputMonitoring = true
        model.refresh()
        XCTAssertTrue(model.isGranted(.inputMonitoring))
        XCTAssertEqual(model.firstMissingPermission, .accessibility)
        XCTAssertEqual(model.step, .permissions)
        XCTAssertFalse(model.canAdvance)
        model.request(.accessibility)
        XCTAssertEqual(memory.accessibilityRequests, 1)
        memory.status.accessibility = true
        model.refresh()
        XCTAssertNil(model.firstMissingPermission)
        XCTAssertEqual(model.step, .permissions)
        XCTAssertTrue(model.canAdvance)
        model.advance()
        XCTAssertEqual(model.step, .verification)
        XCTAssertFalse(model.touchConfirmed)
    }
    func testHelperPermissionCommandsDoNotAdvanceLocalState() {
        var commands: [ReadinessCommand] = []
        let mirror = ReadinessMirror(dependencies: .init(), send: { commands.append($0) })
        mirror.receivePresentation(.init(route: "onboarding", recoveryPresented: false,
            status: .init(), kind: .firstRun, step: .permissions, touchConfirmed: false))
        mirror.onboarding.request(.inputMonitoring)
        mirror.onboarding.request(.accessibility)
        mirror.onboarding.refresh()
        XCTAssertEqual(commands, [.requestInputMonitoring, .requestAccessibility, .refresh])
        XCTAssertEqual(mirror.onboarding.step, .permissions)
        XCTAssertFalse(mirror.onboarding.canAdvance)
    }

    func testPassiveHelperCannotInventReadinessOrTouchConfirmation() {
        let mirror = ReadinessMirror(dependencies: .init(), send: { _ in })
        var status = AppReadinessSnapshot(accessibility: true, inputMonitoring: true, deviceConnected: true, eventTapRunning: true)
        mirror.receivePresentation(.init(route: "onboarding", recoveryPresented: false,
            status: status, kind: .review, step: .verification, touchConfirmed: false))
        status.touchSequence += 1
        mirror.onboarding.refresh()
        XCTAssertFalse(mirror.onboarding.touchConfirmed)
        XCTAssertTrue(mirror.status.permissionsGranted)
    }

    func testTouchDiagramPreservesNormalizedCoordinatesAndRejectsInactiveOrInvalidContacts() {
        let size = CGSize(width: 400, height: 250)
        XCTAssertEqual(OnboardingTouchProjection.position(.init(id: 1, x: 0, y: 0), size: size), CGPoint(x: 0, y: 250))
        XCTAssertEqual(OnboardingTouchProjection.position(.init(id: 1, x: 1, y: 1), size: size), CGPoint(x: 400, y: 0))
        XCTAssertEqual(OnboardingTouchProjection.position(.init(id: 1, x: 0.25, y: 0.4), size: size), CGPoint(x: 100, y: 150))
        XCTAssertNil(OnboardingTouchProjection.position(.init(id: 1, x: .nan, y: 0.5), size: size))
        XCTAssertNil(OnboardingTouchProjection.position(.init(id: 1, x: 0.5, y: 0.5, state: 0), size: size))
    }

    func testWorkspaceExecutionRecoversWhenRuntimeBecomesReady() {
        let memory = Memory(); memory.completed = 1; memory.started = true; memory.makeReady()
        let coordinator = AppReadinessCoordinator(dependencies: memory.dependencies)
        coordinator.prepare()
        XCTAssertTrue(coordinator.canExecute)
        XCTAssertFalse(coordinator.needsAttention)
        coordinator.checkPermissionsWhenOpeningSettings()
        memory.status.inputSession += 1; coordinator.refresh()
        XCTAssertTrue(coordinator.canExecute)
        memory.status.accessibility = false; coordinator.refresh()
        XCTAssertFalse(coordinator.canExecute)
        XCTAssertEqual(memory.gates.last, false)
        XCTAssertEqual(coordinator.menuStatus, .permissions)
        memory.makeReady(); coordinator.refresh()
        XCTAssertTrue(coordinator.canExecute)
        XCTAssertEqual(coordinator.menuStatus, .running)
        XCTAssertEqual(memory.gates.last, true)
    }

    func testSetupAndMissingInputRemainGatedAndDebugStatusIsMirroredToHelper() throws {
        let memory = Memory()
        let coordinator = AppReadinessCoordinator(dependencies: memory.dependencies)
        coordinator.prepare()
        XCTAssertFalse(coordinator.canExecute)
        XCTAssertEqual(coordinator.menuStatus, .permissions)
        memory.makeReady(); coordinator.refresh()
        XCTAssertEqual(coordinator.menuStatus, .onboarding)
        XCTAssertFalse(coordinator.canExecute)
        coordinator.onboarding.advance()
        XCTAssertEqual(coordinator.onboarding.step, .permissions)
        coordinator.onboarding.advance()
        memory.status.touchSequence += 1; coordinator.refresh()
        coordinator.onboarding.advance()
        XCTAssertTrue(coordinator.finish())
        memory.status.deviceConnected = false; coordinator.refresh()
        XCTAssertEqual(coordinator.menuStatus, .disconnected)
        XCTAssertFalse(coordinator.canExecute)
        memory.status.deviceConnected = true; memory.status.eventTapRunning = false; coordinator.refresh()
        XCTAssertEqual(coordinator.menuStatus, .inputUnavailable)
        XCTAssertFalse(coordinator.canExecute)
        memory.makeReady(); memory.status.actionsSuppressed = true; coordinator.refresh()
        XCTAssertEqual(coordinator.menuStatus, .debug)
        var forwarded: ReadinessCommand?
        let helper = ReadinessMirror(dependencies: .init(), send: { forwarded = $0 })
        let snapshot = try JSONDecoder().decode(SettingsEntrySnapshot.self,
            from: JSONEncoder().encode(coordinator.presentationSnapshot))
        helper.receivePresentation(snapshot)
        XCTAssertTrue(helper.status.actionsSuppressed)
        XCTAssertEqual(helper.menuStatus, .debug)
        helper.showPermissionRecovery()
        XCTAssertEqual(forwarded, .showRecovery)
        XCTAssertFalse(helper.isPermissionRecoveryPresented) // Wait for the main owner's reply.
    }

    func testRuntimeIssueRemainsIndependentOfDebugMode() {
        let memory = Memory(); memory.completed = 1; memory.makeReady()
        memory.status.actionsSuppressed = true
        let coordinator = AppReadinessCoordinator(dependencies: memory.dependencies)
        coordinator.prepare()
        XCTAssertNil(coordinator.runtimeIssue)
        XCTAssertEqual(coordinator.menuStatus, .debug)
        memory.status.inputMonitoring = false; coordinator.refresh()
        XCTAssertEqual(coordinator.runtimeIssue, .permissions)
        XCTAssertFalse(coordinator.canExecute)
        XCTAssertEqual(memory.gates.last, false)
        memory.makeReady(); memory.status.deviceConnected = false; coordinator.refresh()
        XCTAssertEqual(coordinator.runtimeIssue, .disconnected)
        memory.makeReady(); memory.status.eventTapRunning = false; coordinator.refresh()
        XCTAssertEqual(coordinator.runtimeIssue, .inputUnavailable)
        memory.makeReady(); coordinator.refresh()
        XCTAssertNil(coordinator.runtimeIssue)
        XCTAssertTrue(coordinator.status.actionsSuppressed)
        XCTAssertEqual(coordinator.menuStatus, .debug)
    }

}

// The scripted introduction must stay deterministic and independent of input readiness.
extension OnboardingTests {
    func testDialDemonstrationRestartsWhileHiddenAndReducedMotionHoldsASelection() {
        XCTAssertEqual(OnboardingDialFrame(time: 0), OnboardingDialFrame(time: OnboardingDialFrame.duration))
        XCTAssertEqual(OnboardingDialFrame(time: -1), OnboardingDialFrame(time: .nan))
        XCTAssertEqual(OnboardingDialFrame(time: .infinity).visibility, 0)
        let still = OnboardingDialFrame(time: 0, reducedMotion: true)
        XCTAssertEqual(still, OnboardingDialFrame(time: 200, reducedMotion: true))
        XCTAssertEqual(still.visibility, 1)
        let session = RingSession(dial: SpiraConfiguration.demo.resolvedDial(for: nil))
        session.select(progress: still.rotation)
        XCTAssertNotNil(session.selectedItem)
    }

    func testDialDemonstrationUsesPhysicalTravelAndReturnsToCancelBeforeFading() {
        let session = RingSession(dial: SpiraConfiguration.demo.resolvedDial(for: nil))
        var selected = Set<Int>()
        for frame in 0...86 {
            let value = OnboardingDialFrame(time: Double(frame) / 10)
            session.select(progress: value.rotation)
            XCTAssertTrue(value.rotation.isFinite)
            XCTAssertTrue((0...1).contains(value.visibility))
            if let index = session.selectedIndex { selected.insert(index) }
        }
        XCTAssertGreaterThanOrEqual(selected.count, 2)
        let returning = OnboardingDialFrame(time: 7.1)
        session.select(progress: returning.rotation)
        XCTAssertNil(session.selectedItem)
        XCTAssertEqual(returning.visibility, 1)
        XCTAssertEqual(OnboardingDialFrame(time: 8.2).visibility, 0)
    }
}
