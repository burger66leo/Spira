import SwiftUI
import AppKit

struct SpiraOnboardingView: View {
    var model: OnboardingFeatureModel
    let onFinish: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.trackpadPreviewRendering) private var previewRendering
    @State private var contacts = TrackpadTouchDisplayModel()

    private var title: LocalizedStringResource {
        switch model.step {
        case .welcome: L10n.Onboarding.welcome
        case .permissions: model.kind == .firstRun ? L10n.Onboarding.permissions : L10n.Onboarding.repair
        case .verification: model.touchConfirmed ? L10n.Onboarding.contactSuccess : L10n.Onboarding.verify
        }
    }
    private var subtitle: LocalizedStringResource? {
        switch model.step {
        case .welcome: L10n.Onboarding.welcomeHelp
        case .permissions: nil
        case .verification: nil
        }
    }
    var body: some View {
        OnboardingShell(step: model.step,
            settled: model.touchConfirmed,
            blocked: (model.step == .permissions && !model.status.permissionsGranted)
                || (model.step == .verification && !model.status.isReady),
            message: model.message) { time in
                page(time: time)
            } actions: {
                actions
            }
        .environment(\.trackpadTouchDisplayModel, contacts)
        .onDisappear { contacts.stop() }
        .onChange(of: model.step) { _, step in
            if step != .verification { contacts.stop() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refresh() }
        }
    }

    private func page(time: Double) -> some View {
        VStack(spacing: 22) {
            switch model.step {
            case .welcome:
                OnboardingGestureIllustration(time: time).frame(height: 350)
            case .permissions:
                EmptyView()
            case .verification:
                EmptyView()
            }
            VStack(spacing: 16) {
                if model.step == .permissions {
                    Image(systemName: model.status.permissionsGranted ? "checkmark.shield" : "lock.shield")
                        .font(.system(size: 76, weight: .ultraLight))
                        .foregroundStyle(model.status.permissionsGranted ? SpiraColors.successContent : SpiraColors.warningContent)
                        .frame(height: 88)
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityHidden(true)
                }
                Text(title).font(.system(size: 36, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).font(.system(size: 16))
                        .foregroundStyle(SpiraColors.contentSecondary).frame(maxWidth: 560)
                }
            }
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            switch model.step {
            case .welcome:
                EmptyView()
            case .permissions:
                permissionContent.padding(.top, 18)
            case .verification:
                verificationContent(time: time)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var permissionContent: some View {
        VStack(spacing: 12) {
            permissionCard(.inputMonitoring)
            permissionCard(.accessibility)
        }
        .frame(maxWidth: 560)
    }

    private func verificationContent(time: Double) -> some View {
        VStack(spacing: 16) {
            if !model.status.isReady { verificationRecovery.frame(maxWidth: 520, alignment: .leading) }
            TrackpadContactSurface(fingers: verificationFingers(time: time), confirmed: model.touchConfirmed)
                .frame(maxWidth: 620).frame(height: model.status.isReady ? 420 : 300)
                .onAppear {
                    contacts.configure(configuration: model.dependencies.verificationConfiguration(),
                        transport: model.dependencies.touchTransport)
                    contacts.setVisible(true)
                }
                .onDisappear { contacts.setVisible(false) }
            Label(model.status.isReady ? (model.touchConfirmed ? L10n.Onboarding.contactSuccess : L10n.Onboarding.waitingTouch) : L10n.Onboarding.notReady,
                  systemImage: model.touchConfirmed ? "checkmark.circle.fill" : "hand.point.up.left")
                .font(.callout.weight(.medium))
                .foregroundStyle(model.touchConfirmed ? SpiraColors.successContent : SpiraColors.contentSecondary)
        }
    }

    private func verificationFingers(time: Double) -> [Finger] {
        guard previewRendering, model.status.isReady else { return contacts.snapshot.fingers }
        // Canvas-only motion illustrates contact rendering; readiness stays in the feature model.
        let drift = sin(time * 0.8) * 0.07
        return [.init(id: 1, x: 0.36 + drift, y: 0.54),
                .init(id: 2, x: 0.64 + drift, y: 0.54)]
    }

    private func permissionCard(_ permission: OnboardingFeatureModel.Permission) -> some View {
        let granted = model.isGranted(permission)
        let tint = granted ? SpiraColors.successContent : SpiraColors.warningContent
        let container = SpiraColors.neutralContainer.opacity(0.7)
        return HStack(alignment: .center, spacing: 16) {
            Image(systemName: permission == .inputMonitoring ? "hand.point.up.left" : "accessibility")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(tint)
                .frame(width: 42, height: 42)
                .background(container, in: RoundedRectangle(cornerRadius: 13))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(permissionTitle(permission)).font(.headline).foregroundStyle(tint)
                Text(permission == .inputMonitoring ? L10n.Onboarding.monitoringSummary : L10n.Onboarding.accessibilitySummary)
                    .font(.system(size: 13)).foregroundStyle(SpiraColors.contentSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if granted {
                    Label(L10n.Settings.granted, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(SpiraColors.successContent)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(container, in: Capsule())
                } else {
                    Button { model.request(permission) } label: {
                        Label(L10n.Settings.openSettings, systemImage: "arrow.up.right")
                            .foregroundStyle(tint)
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(container, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(Text(L10n.Settings.needed))
                    .accessibilityHint(Text(permissionTitle(permission)))
                    .accessibilityIdentifier(permission == .inputMonitoring
                        ? "onboarding.requestPermission.inputMonitoring" : "onboarding.requestPermission.accessibility")
                }
            }
            .font(.system(size: 13, weight: .medium))
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(20)
        .background(SpiraColors.surface.opacity(0.72), in: RoundedRectangle(cornerRadius: 22))
    }

    private var verificationRecovery: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !model.status.permissionsGranted {
                Text(L10n.Onboarding.waitingAccess)
                Button(L10n.Onboarding.checkPermissions) { model.showPermissions() }
            } else if !model.status.hardwareAvailable || !model.status.deviceConnected {
                Text(L10n.Onboarding.connectTrackpad)
                Button(L10n.Onboarding.reconnect) { model.reconnect() }
            } else {
                Text(L10n.Onboarding.connectionHelp)
                Button(L10n.Onboarding.reconnect) { model.reconnect() }
                if !model.status.eventTapRunning {
                    Text(L10n.Onboarding.restartHelp).font(.caption)
                    Button(L10n.Onboarding.restart) { model.restart() }
                }
            }
        }
        .font(.callout).foregroundStyle(SpiraColors.warningContent)
    }

    private var actions: some View {
        VStack(spacing: 10) {
            HStack(spacing: 18) {
                if model.step != .welcome && !(model.step == .permissions && model.kind != .firstRun) { Button(L10n.Onboarding.back) { model.back() }.buttonStyle(.plain) }
                if model.step == .permissions && !model.status.permissionsGranted {
                    Button(L10n.Onboarding.restart) { model.restart() }.buttonStyle(.plain)
                }
                Spacer(minLength: 12)
                if model.step == .verification {
                    Button(L10n.Onboarding.startUsing, action: onFinish)
                        .buttonStyle(OnboardingPrimaryButtonStyle()).disabled(!model.canAdvance)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button(model.step == .welcome ? L10n.Onboarding.beginSetup : L10n.Onboarding.next) { model.advance() }
                        .buttonStyle(OnboardingPrimaryButtonStyle()).disabled(!model.canAdvance)
                        .keyboardShortcut(.defaultAction)
                }
            }.controlSize(.large)
        }
    }
    private func permissionTitle(_ permission: OnboardingFeatureModel.Permission) -> LocalizedStringResource {
        permission == .inputMonitoring ? L10n.Settings.inputMonitoring : L10n.Settings.accessibility
    }

}

#if DEBUG
#Preview("Spira · Touch Feedback") {
    @Previewable @State var confirmed = false
    VStack {
        TrackpadContactSurface(fingers: [.init(id: 1, x: 0.35, y: 0.55), .init(id: 2, x: 0.65, y: 0.55)],
                               confirmed: confirmed)
        Button(L10n.Onboarding.contactSuccess) { confirmed.toggle() }
    }
    .frame(width: 620, height: 400).padding(24).background(SpiraColors.canvas)
}
#Preview("Spira · Confirmed Touch") {
    OnboardingCanvasPreview(scenario: .touchConfirmed)
}
#endif
