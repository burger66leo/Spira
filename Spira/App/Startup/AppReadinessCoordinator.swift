import Foundation
import Observation

struct ReadinessDependencies {
    var readStatus: () -> AppReadinessSnapshot = { .init() }
    var refreshRuntime: () -> Void = {}
    var requestAccessibility: () -> Void = {}
    var requestInputMonitoring: () -> Void = {}
    var reconnect: () -> Void = {}
    var relaunch: () throws -> Void = {}
    var quit: () -> Void = {}
    var completedVersion: () -> Int? = { nil }
    var hasStartedSetup: () -> Bool = { false }
    var markSetupStarted: () -> Void = {}
    var markCompleted: (Int) -> Void = { _ in }
    var setActionsEnabled: (Bool) -> Void = { _ in }
    var onboarding = OnboardingDependencies()
}

@MainActor protocol ReadinessPresenting: AnyObject {
    var route: AppReadinessCoordinator.Route { get }
    var status: AppReadinessSnapshot { get }
    var onboarding: OnboardingFeatureModel { get }
    var isPermissionRecoveryPresented: Bool { get set }
    func showPermissionRecovery()
    func dismissPermissionRecovery()
    func finish() -> Bool
}

/// One app-scoped authority for entry routing and whether formal interaction may execute.
@Observable @MainActor final class AppReadinessCoordinator: ReadinessPresenting {
    enum Route: String { case preparing, onboarding, workspace }
    private(set) var route = Route.preparing
    private(set) var status = AppReadinessSnapshot()
    @ObservationIgnored lazy var onboarding = OnboardingFeatureModel(dependencies: dependencies.onboarding, send: { [weak self] in self?.handle($0) })
    private let dependencies: ReadinessDependencies
    var isPermissionRecoveryPresented = false

    init(dependencies: ReadinessDependencies) { self.dependencies = dependencies }

    enum MenuStatus: CaseIterable {
        case preparing, permissions, onboarding, disconnected, inputUnavailable, configuration, debug, running
        var title: LocalizedStringResource {
            switch self {
            case .configuration: L10n.System.configurationRecoveryRequired
            case .preparing: L10n.System.menuPreparing
            case .permissions: L10n.System.menuPermissions
            case .onboarding: L10n.System.menuSetup
            case .disconnected: L10n.System.menuDisconnected
            case .inputUnavailable: L10n.System.menuInputUnavailable
            case .debug: L10n.System.menuDebug
            case .running: L10n.System.menuRunning
            }
        }
    }
    enum RuntimeIssue: CaseIterable {
        case permissions, disconnected, inputUnavailable, configuration
        var title: LocalizedStringResource {
            switch self {
            case .configuration: L10n.System.configurationRecoveryRequired
            case .permissions: L10n.System.gesturePermissionsRequired
            case .disconnected: L10n.System.gestureTrackpadUnavailable
            case .inputUnavailable: L10n.System.gestureInputUnavailable
            }
        }
    }
    var canExecute: Bool { route == .workspace && status.isReady }
    private func readRuntimeStatus() {
        status = dependencies.readStatus()
    }
    func prepare() {
        dependencies.refreshRuntime(); readRuntimeStatus()
        if OnboardingPlan.launchKind(completedVersion: dependencies.completedVersion()) != nil {
            onboarding.prepare(kind: .firstRun, status: status)
            if dependencies.hasStartedSetup() {
                if status.permissionsGranted { onboarding.beginVerification() }
                else { onboarding.applyShowPermissions() }
            }
            route = .onboarding
        } else {
            route = .workspace
            onboarding.receive(status)
            isPermissionRecoveryPresented = !status.permissionsGranted
        }
        reconcile()
    }
    func refresh() {
        dependencies.refreshRuntime(); readRuntimeStatus()
        onboarding.receive(status)
        reconcile()
    }
    func checkPermissionsWhenOpeningSettings() {
        refresh()
        if route == .workspace && !status.permissionsGranted { isPermissionRecoveryPresented = true }
    }
    func showPermissionRecovery() {
        refresh()
        isPermissionRecoveryPresented = true
    }
    func dismissPermissionRecovery() {
        isPermissionRecoveryPresented = false
    }
    func finish() -> Bool {
        refresh()
        guard onboarding.step == .verification, onboarding.canAdvance, onboarding.touchConfirmed else { return false }
        dependencies.markCompleted(OnboardingPlan.currentVersion)
        route = .workspace; reconcile()
        return true
    }
    /// Input events update fresh session/touch facts without repeating system permission checks.
    func receiveInputFacts() { receiveRuntimeFacts() }
    func receiveConfigurationState() { receiveRuntimeFacts() }
    private func receiveRuntimeFacts() {
        readRuntimeStatus(); onboarding.receive(status); reconcile()
    }
    func handle(_ command: ReadinessCommand) {
        switch command {
        case .refresh: refresh()
        case .openSettings: checkPermissionsWhenOpeningSettings()
        case .showRecovery: showPermissionRecovery()
        case .dismissRecovery: dismissPermissionRecovery()
        case .finish: _ = finish()
        case .advance:
            onboarding.applyAdvance()
            rememberSetupStarted()
        case .back: onboarding.applyBack()
        case .showPermissions:
            onboarding.applyShowPermissions()
            rememberSetupStarted()
        case .requestAccessibility: dependencies.requestAccessibility(); refresh()
        case .requestInputMonitoring: dependencies.requestInputMonitoring(); refresh()
        case .reconnect: dependencies.reconnect(); refresh(); onboarding.beginVerification()
        case .relaunch:
            do { try dependencies.relaunch(); onboarding.reportFailure(nil) }
            catch { onboarding.reportFailure(error.localizedDescription) }
        case .quit: dependencies.quit()
        }
    }
    private func rememberSetupStarted() {
        guard route == .onboarding, onboarding.kind == .firstRun,
              onboarding.step != .welcome else { return }
        dependencies.markSetupStarted()
    }
    private func reconcile() { dependencies.setActionsEnabled(canExecute) }
}

extension ReadinessPresenting {
    var presentationSnapshot: SettingsEntrySnapshot {
        .init(route: route.rawValue, recoveryPresented: isPermissionRecoveryPresented,
            status: status, kind: onboarding.kind, step: onboarding.step, touchConfirmed: onboarding.touchConfirmed, message: onboarding.message)
    }
    /// Runtime failures remain visible independently of Debug Mode.
    var runtimeIssue: AppReadinessCoordinator.RuntimeIssue? {
        if !status.configurationAvailable { return .configuration }
        if !status.permissionsGranted { return .permissions }
        if !status.hardwareAvailable || !status.deviceConnected { return .disconnected }
        if !status.eventTapRunning { return .inputUnavailable }
        return nil
    }
    var menuStatus: AppReadinessCoordinator.MenuStatus {
        if route == .preparing { return .preparing }
        if runtimeIssue == .configuration { return .configuration }
        if runtimeIssue == .permissions { return .permissions }
        if route == .onboarding { return .onboarding }
        switch runtimeIssue {
        case .configuration: return .configuration
        case .permissions: return .permissions
        case .disconnected: return .disconnected
        case .inputUnavailable: return .inputUnavailable
        case nil: break
        }
        if status.actionsSuppressed { return .debug }
        return .running
    }
    var needsAttention: Bool { !status.isReady || status.actionsSuppressed }
}

/// The helper can render snapshots and send intents, but has no runtime dependencies.
@Observable @MainActor final class ReadinessMirror: ReadinessPresenting {
    private(set) var route = AppReadinessCoordinator.Route.preparing
    private(set) var status = AppReadinessSnapshot()
    let onboarding: OnboardingFeatureModel
    private let send: (ReadinessCommand) -> Void
    private var recoveryPresented = false
    var isPermissionRecoveryPresented: Bool {
        get { recoveryPresented }
        set { send(newValue ? .showRecovery : .dismissRecovery) }
    }
    init(dependencies: OnboardingDependencies, send: @escaping (ReadinessCommand) -> Void) {
        self.send = send
        onboarding = OnboardingFeatureModel(dependencies: dependencies, send: send)
    }
    func receivePresentation(_ snapshot: SettingsEntrySnapshot) {
        route = AppReadinessCoordinator.Route(rawValue: snapshot.route) ?? .preparing
        status = snapshot.status
        recoveryPresented = snapshot.recoveryPresented
        onboarding.receivePresentation(snapshot)
    }
    func showPermissionRecovery() { send(.showRecovery) }
    func dismissPermissionRecovery() { send(.dismissRecovery) }
    func finish() -> Bool { send(.finish); return route == .workspace }
}
