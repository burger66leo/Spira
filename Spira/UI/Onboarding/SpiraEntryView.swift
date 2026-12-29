import SwiftUI

struct SpiraEntryView<Workspace: View>: View {
    @State private var showsMenuReturnHint = false
    let readiness: any ReadinessPresenting
    @ViewBuilder let workspace: () -> Workspace
    var body: some View {
        Group {
            switch readiness.route {
            case .preparing:
                ProgressView(L10n.Onboarding.preparing)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .onboarding:
                SpiraOnboardingView(model: readiness.onboarding,
                    onFinish: {
                        showsMenuReturnHint = true
                        _ = readiness.finish()
                    })
            case .workspace:
                VStack(spacing: 0) {
                    if readiness.status.actionsSuppressed
                        || (readiness.runtimeIssue != nil && readiness.runtimeIssue != .configuration) {
                        VStack(spacing: 10) {
                            if let issue = readiness.runtimeIssue, issue != .configuration {
                                HStack(spacing: 12) {
                                    Label(issue.title, systemImage: "exclamationmark.circle")
                                    Spacer()
                                    Button(L10n.Onboarding.checkSetup) { readiness.showPermissionRecovery() }
                                }
                            }
                            if readiness.status.actionsSuppressed {
                                HStack(spacing: 12) {
                                    Label(L10n.Onboarding.debugPaused, systemImage: "ladybug")
                                    Spacer()
                                }
                            }
                        }.font(.callout)
                            .foregroundStyle(SpiraColors.onWarningContainer).padding(14)
                            .background(SpiraColors.warningContainer)
                    }
                    workspace()
                        .overlay(alignment: .bottomTrailing) {
                            if showsMenuReturnHint {
                                WorkspaceReturnHint { showsMenuReturnHint = false }
                                    .padding(20).transition(.opacity)
                            }
                        }
                }
            }
        }.background(SpiraColors.canvas).foregroundStyle(SpiraColors.contentPrimary)
            .tint(SpiraColors.accentContent)
            .sheet(isPresented: Binding(get: { readiness.isPermissionRecoveryPresented },
                set: { readiness.isPermissionRecoveryPresented = $0 })) {
                SpiraPermissionRecoveryView(model: readiness.onboarding, onDone: readiness.dismissPermissionRecovery)
            }
    }
}

/// Shown only after this entry host hands completed setup to the workspace.
struct WorkspaceReturnHint: View {
    let onDismiss: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Label(L10n.Onboarding.menuReturn, systemImage: "menubar.rectangle")
                    .font(.callout.weight(.semibold))
                Spacer(minLength: 12)
                Button(action: onDismiss) {
                    Image(systemName: "xmark").font(.caption.weight(.medium))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(L10n.Common.close))
                .accessibilityIdentifier("onboarding.dismissReturnHint")
            }
            Text(L10n.Onboarding.menuReturnHelp).font(.caption)
                .foregroundStyle(SpiraColors.contentSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16).frame(maxWidth: 340, alignment: .leading)
        .background(SpiraColors.surfaceElevated, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: SpiraColors.shadow, radius: 12, y: 4)
        .accessibilityIdentifier("onboarding.workspaceReturnHint")
    }
}

#if DEBUG
#Preview("Spira · Workspace Return Hint") {
    WorkspaceReturnHint(onDismiss: {})
        .padding(24).frame(width: 420).background(SpiraColors.canvas)
}
#endif
