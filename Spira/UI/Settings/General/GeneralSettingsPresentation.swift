import SwiftUI

enum GeneralSettingsPage { case all, general, permissions }
private struct GeneralSettingsPageKey: EnvironmentKey { static let defaultValue = GeneralSettingsPage.all }
extension EnvironmentValues {
    var generalSettingsPage: GeneralSettingsPage {
        get { self[GeneralSettingsPageKey.self] }
        set { self[GeneralSettingsPageKey.self] = newValue }
    }
}

/// UI-only settings presentation; storage and system access are supplied by its owner.
struct GeneralSettingsPresentation<Access: SettingsAccessProviding>: View {
    @Environment(\.generalSettingsPage) private var page
    var permissions: Access
    var allowsAccessRequests = true
    var updateVersion: String = "—"
    var updatesAvailable = false
    var canCheckForUpdates = false
    var checkForUpdates: () -> Void = {}
    var automaticallyChecksForUpdates: Binding<Bool> = .constant(false)
    var commandLineTools = CommandLineToolsModel()
    var loginItemStatus: SettingsLoginItemStatus = .unavailable
    var changeLoginItem: (SettingsLoginItemCommand) async throws -> Void = { _ in }
    @Binding var threeFingerDragRelease: Bool
    @Binding var showsMenuBar: Bool
    @Binding var showsDock: Bool
    @Binding var appearanceMode: AppAppearanceMode
    @Binding var languageMode: AppLanguageMode
    @Binding var showFingerTouches: Bool
    @State private var changingLoginItem = false
    @State private var loginItemChangeFailed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if page == .all || page == .general {
                    updatesSection
                    CommandLineToolsSection(model: commandLineTools)
                    appearanceSection
                    applicationBehaviorSection
                    dragAssistanceSection
                }
                if page == .all || page == .permissions {
                    permissionsSection
                }
            }
            // Limit the cards, then fill the viewport to center them.
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        // Content gutters must not inset the scroll indicator from the page edge.
        .contentMargins(24, for: .scrollContent)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var dragAssistanceSection: some View {
        SpiraSettingsSection(L10n.Settings.dragAssistance) {
            SpiraSettingsToggleRow(title: L10n.Settings.threeFingerDragRelease,
                systemImage: "hand.draw", isOn: $threeFingerDragRelease,
                information: SpiraSettingsInformation {
                    Text(L10n.Settings.threeFingerDragReleaseHelp)
                    Text(L10n.Settings.threeFingerDragReleaseRequirements)
                    Link(destination: URL(string: "https://github.com/ddugel3/3FDragUnstuck")!) {
                        Text(L10n.Settings.threeFingerDragReleaseCredit)
                    }
                })
        }
    }

    private var updatesSection: some View {
        SpiraSettingsSection(L10n.Settings.softwareUpdates) {
            SpiraSettingsRow(L10n.Settings.installedVersion(updateVersion),
                systemImage: "arrow.triangle.2.circlepath") {
                Button(L10n.System.checkForUpdates, action: checkForUpdates)
                    .disabled(!canCheckForUpdates)
            }
            if !updatesAvailable {
                Text(L10n.Settings.updatesUnavailable)
                    .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            }
            SpiraSettingsToggleRow(title: L10n.Settings.automaticUpdateChecks,
                subtitle: L10n.Settings.automaticUpdateChecksHelp,
                systemImage: "clock.arrow.circlepath", isOn: automaticallyChecksForUpdates)
                .disabled(!updatesAvailable)
        }
    }

    private var appearanceSection: some View {
        SpiraSettingsSection(L10n.Settings.appearance) {
            SpiraSettingsSelectRow(title: L10n.Settings.colorMode, systemImage: "circle.lefthalf.filled",
                options: AppAppearanceMode.allCases, selected: appearanceMode, optionTitle: { $0.title }, choose: { appearanceMode = $0 })
            SpiraSettingsSelectRow(title: L10n.Settings.language, systemImage: "globe",
                options: AppLanguageMode.allCases, selected: languageMode, optionTitle: { $0.title }, choose: { languageMode = $0 })
            SpiraSettingsToggleRow(title: L10n.Settings.showFingerTouches,
                subtitle: L10n.Settings.showFingerTouchesHelp, systemImage: "hand.point.up.left",
                isOn: $showFingerTouches)
        }
    }

    private var applicationBehaviorSection: some View {
        SpiraSettingsSection(L10n.Settings.applicationBehavior,
            footer: loginItemChangeFailed ? L10n.Settings.loginItemChangeFailed : nil) {
            loginItemRow
            SpiraSettingsToggleRow(title: L10n.Settings.showInMenuBar,
                systemImage: "menubar.rectangle", isOn: $showsMenuBar)
            SpiraSettingsToggleRow(title: L10n.Settings.showInDock,
                systemImage: "dock.rectangle", isOn: $showsDock)
        }
    }

    private var loginItemRow: some View {
        let needsApproval = loginItemStatus == .requiresApproval
        let subtitle: LocalizedStringResource? = switch loginItemStatus {
        case .requiresApproval: L10n.Settings.loginItemNeedsApproval
        case .unavailable: L10n.Settings.loginItemUnavailable
        case .disabled, .enabled: nil
        }
        return SpiraSettingsRow(L10n.Settings.launchAtLogin, subtitle: subtitle, systemImage: "power") {
            if needsApproval {
                Button(L10n.Settings.openLoginItems) { performLoginItemCommand(.openSystemSettings) }
            }
            Toggle(L10n.Settings.launchAtLogin, isOn: Binding(
                get: { loginItemStatus == .enabled || needsApproval },
                set: { performLoginItemCommand(.setEnabled($0)) }))
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .disabled(changingLoginItem || loginItemStatus == .unavailable)
    }

    private func performLoginItemCommand(_ command: SettingsLoginItemCommand) {
        guard !changingLoginItem else { return }
        changingLoginItem = true
        loginItemChangeFailed = false
        Task {
            defer { changingLoginItem = false }
            do { try await changeLoginItem(command) }
            catch { loginItemChangeFailed = true }
        }
    }

    private var permissionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.Settings.permissions).font(.headline).foregroundStyle(SpiraColors.contentPrimary)
            SpiraPermissionsSection(permissions: permissions, allowsAccessRequests: allowsAccessRequests)
        }
    }



}

#if DEBUG
#Preview("General Settings · Light") {
    @Previewable @State var state = GeneralSettingsCanvasState()
    GeneralSettingsCanvasPreview(state: $state).frame(width: 640, height: 760).preferredColorScheme(.light)
}

#Preview("General Settings · Dark") {
    @Previewable @State var state = GeneralSettingsCanvasState(showsMenuBar: true, showsDock: true)
    GeneralSettingsCanvasPreview(state: $state).frame(width: 640, height: 760).preferredColorScheme(.dark)
}

#Preview("General Settings · Dock") {
    @Previewable @State var state = GeneralSettingsCanvasState(showsMenuBar: false, showsDock: true)
    GeneralSettingsCanvasPreview(state: $state).frame(width: 640, height: 760).preferredColorScheme(.light)
}

#Preview("General Settings · Hidden Icons") {
    @Previewable @State var state = GeneralSettingsCanvasState(showsMenuBar: false, showsDock: false)
    GeneralSettingsCanvasPreview(state: $state).frame(width: 640, height: 760)
}

#Preview("General Settings · Access Needed") {
    @Previewable @State var state = GeneralSettingsCanvasState(permissionsGranted: false)
    GeneralSettingsCanvasPreview(state: $state).frame(width: 640, height: 760).preferredColorScheme(.light)
}

#Preview("General Settings · Input Running") {
    @Previewable @State var state = GeneralSettingsCanvasState(servicesRunning: true)
    GeneralSettingsCanvasPreview(state: $state).frame(width: 640, height: 760).preferredColorScheme(.dark)
}

#Preview("General Settings · Login Item Approval") {
    @Previewable @State var state = GeneralSettingsCanvasState(loginItemStatus: .requiresApproval)
    GeneralSettingsCanvasPreview(state: $state).frame(width: 640, height: 1000)
}
#endif

#if DEBUG
#Preview("General Settings · Updates Enabled") {
    @Previewable @State var state = GeneralSettingsCanvasState()
    @Previewable @State var automatic = true
    GeneralSettingsPresentation(permissions: state.access, allowsAccessRequests: false,
        updateVersion: "0.1.0 (2)", updatesAvailable: true, canCheckForUpdates: true,
        automaticallyChecksForUpdates: $automatic,
        threeFingerDragRelease: $state.threeFingerDragRelease,
        showsMenuBar: $state.showsMenuBar, showsDock: $state.showsDock,
        appearanceMode: $state.appearanceMode,
        languageMode: $state.languageMode, showFingerTouches: $state.showFingerTouches)
        .frame(width: 680, height: 1000)
}
#endif

#if DEBUG
#Preview("General Settings · General route") {
    @Previewable @State var state = GeneralSettingsCanvasState()
    GeneralSettingsCanvasPreview(state: $state)
        .environment(\.generalSettingsPage, .general)
        .frame(width: 640, height: 760)
}

#Preview("General Settings · Permissions route") {
    @Previewable @State var state = GeneralSettingsCanvasState(permissionsGranted: false)
    GeneralSettingsCanvasPreview(state: $state)
        .environment(\.generalSettingsPage, .permissions)
        .frame(width: 640, height: 760)
}
#endif
