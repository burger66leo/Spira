import SwiftUI
import AppKit

/// Focused recovery sheet; permission and runtime recovery remain separate facts.
struct SpiraPermissionRecoveryView: View {
    var model: OnboardingFeatureModel
    let onDone: () -> Void
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(L10n.Onboarding.checkSetup).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            SpiraPermissionsSection(permissions: model)
            if model.status.permissionsGranted && !model.status.isReady {
                SpiraSettingsRow(!model.status.hardwareAvailable || !model.status.deviceConnected
                    ? L10n.Onboarding.connectTrackpad : L10n.Onboarding.notReady,
                    systemImage: "exclamationmark", tone: .warning) {
                    Button(L10n.Onboarding.reconnect) { model.reconnect() }
                }
                .padding(16)
                .background(SpiraColors.surface, in: RoundedRectangle(cornerRadius: 14))
            }
            if let message = model.message {
                Text(verbatim: message).font(.callout).foregroundStyle(SpiraColors.dangerContent)
                    .accessibilityIdentifier("onboarding.error")
            }
            HStack {
                if !model.status.permissionsGranted || !model.status.eventTapRunning {
                    Button(L10n.Onboarding.restart) { model.restart() }
                }
                Spacer()
                Button(L10n.Common.close, action: onDone).keyboardShortcut(.cancelAction)
            }
            .controlSize(.large)
        }
        .padding(24).frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
        .presentationPreventsAppTermination(false)
        .foregroundStyle(SpiraColors.contentPrimary)
        .tint(SpiraColors.accentContent)
        .background(SpiraColors.canvas)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refresh() }
        }
    }
}

#if DEBUG
#Preview("Spira · Permission Recovery") {
    SpiraPermissionRecoveryView(model: OnboardingFeatureModel(dependencies: .init(), send: { _ in }), onDone: {})
}
#endif
