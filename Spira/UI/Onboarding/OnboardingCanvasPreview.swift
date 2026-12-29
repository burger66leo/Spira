#if DEBUG
import SwiftUI

/// Read-only scenario facts; no permission service, preferences or hardware dependency.
struct OnboardingCanvasPreview: View {
    enum Scenario: String, CaseIterable {
        case repair, monitoringGranted, accessibilityGranted, permissionsGranted, noDevice, eventTapStopped, touchConfirmed, verificationRevoked
    }
    @State private var model: OnboardingFeatureModel
    let size: CGSize
    init(step: OnboardingPlan.Step = .welcome, repair: Bool = false,
         scenario: Scenario? = nil, size: CGSize = SpiraWorkspaceMetrics.minimumContentSize) {
        self.size = size
        let model = OnboardingFeatureModel(dependencies: .init(), send: { _ in })
        model.receivePresentation(Self.snapshot(step: step, repair: repair, scenario: scenario))
        _model = State(initialValue: model)
    }

    static func snapshot(step: OnboardingPlan.Step, repair: Bool = false,
                         scenario: Scenario? = nil) -> SettingsEntrySnapshot {
        var status = AppReadinessSnapshot(accessibility: step != .permissions, inputMonitoring: step != .permissions,
            hardwareAvailable: true, deviceConnected: true, eventTapRunning: true, inputSession: 1, touchSequence: 1, hasReceivedFrame: true)
        var presentedStep = step
        var confirmed = false
        switch scenario {
        case .repair: status.accessibility = false; status.inputMonitoring = false; presentedStep = .permissions
        case .monitoringGranted: status.inputMonitoring = true; status.accessibility = false; presentedStep = .permissions
        case .accessibilityGranted: status.accessibility = true; status.inputMonitoring = false; presentedStep = .permissions
        case .permissionsGranted: status.accessibility = true; status.inputMonitoring = true; presentedStep = .permissions
        case .noDevice: status.deviceConnected = false; presentedStep = .verification
        case .eventTapStopped: status.eventTapRunning = false; presentedStep = .verification
        case .touchConfirmed: presentedStep = .verification; confirmed = true
        case .verificationRevoked: status.inputMonitoring = false; presentedStep = .verification; confirmed = false
        case nil: break
        }
        return .init(route: "onboarding", recoveryPresented: false,
            status: status, kind: repair || scenario == .repair ? .repair : .firstRun,
            step: presentedStep, touchConfirmed: confirmed, message: nil)
    }
    var body: some View {
        SpiraOnboardingView(model: model, onFinish: {})
            .environment(\.trackpadPreviewRendering, true)
            .frame(width: size.width, height: size.height)
    }
}

/// Optional live review host, with navigation outside the production composition.
/// The controls select inert snapshots; they never simulate a permission grant.
struct OnboardingVisualReview: View {
    static let size = CGSize(width: 1024, height: 744)
    @State private var step = OnboardingPlan.Step.welcome
    @State private var model: OnboardingFeatureModel = {
        let model = OnboardingFeatureModel(dependencies: .init(), send: { _ in })
        model.receivePresentation(OnboardingCanvasPreview.snapshot(step: .welcome))
        return model
    }()
    var body: some View {
        VStack(spacing: 0) {
            Picker(selection: $step) {
                Text(L10n.Onboarding.learn).tag(OnboardingPlan.Step.welcome)
                Text(L10n.Onboarding.access).tag(OnboardingPlan.Step.permissions)
                Text(L10n.Onboarding.connect).tag(OnboardingPlan.Step.verification)
            } label: { Text(L10n.Onboarding.progress) }
                .pickerStyle(.segmented).frame(width: 420).frame(height: 44)
            SpiraOnboardingView(model: model, onFinish: {})
                .environment(\.trackpadPreviewRendering, true)
                .frame(width: SpiraWorkspaceMetrics.minimumContentSize.width,
                       height: SpiraWorkspaceMetrics.minimumContentSize.height)
        }
        .onChange(of: step) { _, value in
            model.receivePresentation(OnboardingCanvasPreview.snapshot(step: value))
        }.background(SpiraColors.canvas)
    }
}

// One fixed composition per onboarding page. Canvas controls own appearance and size;
// capture fixtures above retain exceptional readiness states without multiplying tabs.
#Preview("01 · Welcome") { OnboardingCanvasPreview(step: .welcome) }
#Preview("02 · Permissions") { OnboardingCanvasPreview(step: .permissions) }
#Preview("03 · Verify Input") { OnboardingCanvasPreview(step: .verification) }
#Preview("Flow · Transitions") { OnboardingVisualReview() }
#endif
