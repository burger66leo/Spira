import SwiftUI
import AppKit

/// Permission cards share the same presentation in Settings and the recovery sheet.
struct SpiraPermissionsSection<Access: SettingsAccessProviding>: View {
    var permissions: Access
    var allowsAccessRequests = true
    @Environment(\.settingsSurfaceHierarchy) private var surfaces

    var body: some View {
        VStack(spacing: 12) {
            permissionCard(L10n.Settings.inputMonitoring, systemImage: "hand.point.up.left",
                granted: permissions.inputMonitoring, action: permissions.requestInputMonitoring)
            permissionCard(L10n.Settings.accessibility, systemImage: "accessibility",
                granted: permissions.accessibility, action: permissions.requestAccessibility)
        }
        .foregroundStyle(SpiraColors.contentPrimary)
        .tint(SpiraColors.accentContent)
    }

    private func permissionCard(_ title: LocalizedStringResource, systemImage: String,
                                granted: Bool, action: @escaping () -> Void) -> some View {
        SpiraSettingsRow(title, systemImage: granted ? systemImage : "exclamationmark",
            tone: granted ? .success : .warning) {
            if granted {
                Label(L10n.Settings.granted, systemImage: "checkmark.circle.fill")
                    .font(.callout).foregroundStyle(SpiraColors.successContent)
            } else {
                Button(L10n.Settings.openSettings, action: action)
                    .buttonStyle(.bordered).disabled(!allowsAccessRequests)
                    .accessibilityHint(Text(title))
                    .accessibilityValue(Text(L10n.Settings.needed))
            }
        }
        .padding(16)
        .background(surfaces.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

#if DEBUG
#Preview("Permissions · Missing Access") {
    SpiraPermissionsSection(permissions: SettingsCanvasAccess(), allowsAccessRequests: false)
        .padding(24).frame(width: 560).background(SpiraColors.canvas)
}
#Preview("Permissions · Granted") {
    SpiraPermissionsSection(permissions: SettingsCanvasAccess(inputMonitoring: true, accessibility: true,
        eventTapRunning: true, touchInputRunning: true), allowsAccessRequests: false)
        .padding(24).frame(width: 560).background(SpiraColors.canvas)
}
#Preview("Permissions · Mixed Access · Dark") {
    SpiraPermissionsSection(permissions: SettingsCanvasAccess(inputMonitoring: true), allowsAccessRequests: false)
        .padding(24).frame(width: 560).background(SpiraColors.canvas)
        .preferredColorScheme(.dark)
}
#endif
