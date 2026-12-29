import Foundation
import Observation

@Observable @MainActor final class OnboardingFeatureModel {
    enum Permission: CaseIterable { case inputMonitoring, accessibility }
    var firstMissingPermission: Permission? {
        Permission.allCases.first { !isGranted($0) }
    }
    func isGranted(_ permission: Permission) -> Bool {
        permission == .inputMonitoring ? status.inputMonitoring : status.accessibility
    }
    func request(_ permission: Permission) {
        switch permission {
        case .inputMonitoring: requestInputMonitoring()
        case .accessibility: requestAccessibility()
        }
    }
    let dependencies: OnboardingDependencies
    private(set) var kind = OnboardingPlan.Kind.firstRun
    private(set) var step = OnboardingPlan.Step.welcome
    private(set) var status = AppReadinessSnapshot()
    private(set) var message: String?
    private(set) var touchConfirmed = false
    private let send: (ReadinessCommand) -> Void
    func receivePresentation(_ snapshot: SettingsEntrySnapshot) {
        kind = snapshot.kind; step = snapshot.step; status = snapshot.status
        touchConfirmed = snapshot.touchConfirmed; message = snapshot.message
    }
    private var baseline: UInt64 = 0
    private var session: UInt64 = 0

    init(dependencies: OnboardingDependencies, send: @escaping (ReadinessCommand) -> Void) {
        self.dependencies = dependencies; self.send = send
    }
    func prepare(kind: OnboardingPlan.Kind, status: AppReadinessSnapshot) {
        self.kind = kind; self.status = status
        touchConfirmed = false; message = nil
        if kind == .firstRun { step = .welcome }
        else if !status.permissionsGranted { step = .permissions }
        else { enterVerification() }
    }
    func receive(_ status: AppReadinessSnapshot) {
        self.status = status
        if status.inputSession != session {
            session = status.inputSession; baseline = status.touchSequence; touchConfirmed = false
        }
        if !status.isReady { touchConfirmed = false }
        if step == .verification && status.isReady && status.touchSequence > baseline { touchConfirmed = true }
    }
    func refresh() { send(.refresh) }
    func requestAccessibility() { send(.requestAccessibility) }
    func requestInputMonitoring() { send(.requestInputMonitoring) }
    func reconnect() { send(.reconnect) }
    func restart() { send(.relaunch) }
    func showPermissions() { send(.showPermissions) }
    func advance() { send(.advance) }
    func back() { send(.back) }
    func reportFailure(_ message: String?) { self.message = message }
    func applyShowPermissions() { step = .permissions }
    func beginVerification() { enterVerification() }
    var canAdvance: Bool {
        switch step {
        case .welcome: true
        case .permissions: status.permissionsGranted
        case .verification: status.isReady && touchConfirmed
        }
    }
    func applyAdvance() {

        guard canAdvance else { return }
        switch step {
        case .welcome:
            step = .permissions
        case .permissions: enterVerification()
        case .verification: break
        }
    }
    func applyBack() {

        switch step {
        case .welcome: break
        case .permissions: if kind == .firstRun { step = .welcome }
        case .verification: step = .permissions
        }
    }
    private func enterVerification() {
        step = .verification
        session = status.inputSession; baseline = status.touchSequence; touchConfirmed = false
    }
}

/// Same normalized, bottom-left-origin contacts as the calibrated trackpad surface.
/// This diagram has no model-loading, gesture-recognition or readiness authority.
enum OnboardingTouchProjection {
    static func position(_ finger: Finger, size: CGSize) -> CGPoint? {
        guard Finger.isActiveTouchState(finger.state), finger.x.isFinite, finger.y.isFinite,
              size.width > 0, size.height > 0 else { return nil }
        return CGPoint(x: min(1, max(0, finger.x)) * size.width,
                       y: (1 - min(1, max(0, finger.y))) * size.height)
    }
}
