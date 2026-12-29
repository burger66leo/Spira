import SwiftUI
import SpiraExtensionKit

struct SettingsGestureWorkspace: View {
    let model: SettingsFeatureModel
    @Environment(\.settingsAppIcons) private var apps
    private var configuration: SpiraConfiguration { model.configuration }
    private var profile: AppProfile { model.profile }
    private var gestures: [GestureBinding] { model.gestures }
    private var selectedGesture: GestureBinding? { model.selectedGesture }
    private var editorActions: [SpiraAction] { model.editorActions }
    var body: some View {
        SpiraWorkspace()
            .content { gestureContent }
            .detail {
                inspector.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(SpiraSettingsSurfaceHierarchy.raisedDetail.background)
                    .environment(\.settingsSurfaceHierarchy, .raisedDetail)
            }
            .header {
                AppProfileHeader(profiles: configuration.profiles,
                    selection: Binding(get: { model.selectedProfileID }, set: { id in Task { await model.requestNavigation(.profile(id)) } }),
                    onAdd: { Task { await model.addApplication() } },
                    onRemove: { id in Task { await model.removeApplication(id) } },
                    onEnable: { id, enabled in Task { await model.setProfileEnabled(enabled, profileID: id) } })
            }
            .footer { if model.message != nil { SettingsStatusFooter(model: model) } }
            .environment(\.spiraWorkspaceShowsSeparators, false)
            .environment(\.spiraWorkspaceDetailPlacement, .trailingFullHeight)
            .environment(\.spiraWorkspaceShowsDetail, model.showsGestureInspector)
    }
    private var gestureContent: some View {
        GestureWorkspaceContent(mode: model.gestureSelection == .dial ? .dial : .trackpad,
            gestures: gestures, selection: selectedGesture, stage: model.previewStage,
            dialActions: model.dialActions,
            onSelect: { id in Task { await model.requestNavigation(.gesture(id)) } },
            onSelectDial: { Task { await model.requestNavigation(.mode(.dial)) } }, isDialEnabled: profile.isDialEnabled, onSelectStage: model.selectStage, actions: editorActions, onSelectDialAction: model.selectDialAction)
            .environment(\.dialPreviewLifetime, model.dialPreviewLifetime)
    }

    @ViewBuilder private var inspector: some View {
        if model.section == .dial {
            dialSection
        } else if let binding = selectedGesture {
            VStack(spacing: 0) {
                GestureEditorView(read: { [profileID = profile.id] in model.configuration.profiles.first { $0.id == profileID }.flatMap { target in
                    model.configuration.effectiveGestures(for: target).first { $0.id == binding.id }
                } ?? binding }, onUpdate: { [profileID = profile.id] in await model.updateGesture($0, profileID: profileID) }, actions: editorActions,
                    selectedStage: Binding(get: { model.previewStage }, set: model.selectStage), embedded: true,
                    definitions: model.templateDefinitions,
                    hiddenTemplateIDs: model.hiddenGestureTemplates,
                    commands: model.gestureEditorCommands(for: binding, profileID: profile.id),
                    stageSelectionToken: model.previewStageToken,
                    profileMode: profile.isDefault ? nil : profile.gestureMode(for: binding.startRegion),
                    sourceExplanation: try? GestureConfigurationDescription.make(profileID: profile.id, edge: binding.startRegion, configuration: configuration))
                    .environment(\.gestureDestinationName, apps.displayName(for: profile))
                    .id("\(profile.id)-\(binding.startRegion.rawValue)-\(profile.gestureMode(for: binding.startRegion).rawValue)")
            }
        } else {
            ContentUnavailableView(L10n.Settings.noGesture, systemImage: "hand.point.up.left", description: Text(L10n.Settings.selectGestureHelp))
        }
    }

    private var dialSection: some View {
        let profileID = profile.id
        let previous = configuration
        return DialActionsEditorView(configuration: model.dialConfiguration, actions: editorActions,
            isInherited: !profile.isDefault && profile.dial == nil, canInherit: !profile.isDefault,
            onEdit: { model.editAction($0.id, profileID: profileID) },
            onAdd: { model.addAction(profileID: profileID) }, onAssign: { value in await model.assignDialAction(value, profileID: profileID) },
            onRemove: { value in Task { await model.removeDialAction(value, profileID: profileID) } },
            onMove: { source, destination in Task { await model.moveDialAction(from: source, to: destination, profileID: profileID) } },
            onAddRaycast: { model.addRaycastAction(profileID: profileID) },
            applications: model.editorDependencies.applications,
            onHapticChange: { value in Task { await model.setDialHapticEnabled(value, profileID: profileID) } },
            onDialSetup: { await model.requestDialSetup($0, profileID: profileID, previous: previous) },
            onConfirmDialSetup: model.confirmDialSetup, dialSetupError: model.message,
            isEnabled: Binding(get: { profile.isDialEnabled }, set: { value in Task { await model.setDialEnabled(value, profileID: profileID) } }),
            selectedActionID: model.previewDialActionID, selectionToken: model.previewDialActionToken)
            .id(profile.id)
    }

}
