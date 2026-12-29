import SwiftUI

/// Shared window composition. Feature pages own their layout; observation owns resources.
struct SettingsPresentationView<SettingsContent: View>: View {
    let model: SettingsFeatureModel
    @State private var observation: SettingsObservationModel
    private let settingsContent: SettingsContent
    init(model: SettingsFeatureModel, @ViewBuilder settingsContent: () -> SettingsContent) {
        self.model = model
        _observation = State(initialValue: SettingsObservationModel(dependencies: model.observationDependencies))
        self.settingsContent = settingsContent()
    }
    var body: some View {
        HStack(spacing: 0) {
            navigationRail
            Rectangle().fill(SpiraColors.separator).frame(width: 1).accessibilityHidden(true)
            VStack(spacing: 0) {
                if let error = model.loadError {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.System.configurationRecoveryRequired).font(.headline)
                        Text(verbatim: error).font(.caption).textSelection(.enabled)
                        HStack {
                            Button(L10n.System.configurationRetry) { Task { await model.recoverConfiguration(.retry) } }
                            Button(L10n.System.configurationRestore) { Task { await model.recoverConfiguration(.restore) } }
                            Button(L10n.System.configurationRebuild) { Task { await model.recoverConfiguration(.rebuild) } }
                        }
                    }.padding(.horizontal, 24).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(SpiraColors.warningContent)
                }
                workspace
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea(.container, edges: .vertical)
        .disabled(model.isSaving)
        .environment(\.trackpadTouchDisplayModel, observation.touches)
        .onAppear { observation.start(configuration: model.configuration, profile: model.profile) }
        .onChange(of: model.selectedProfileID) { observation.profileChanged(configuration: model.configuration, profile: model.profile) }
        .onChange(of: model.configuration) { observation.configure(configuration: model.configuration, profile: model.profile) }
        .onDisappear { observation.stop() }
        .background(SpiraColors.canvas.ignoresSafeArea(.container, edges: .vertical))
        .foregroundStyle(SpiraColors.contentPrimary).tint(SpiraColors.accentContent)
        .sheet(item: Binding(get: { model.presentedSheet }, set: { if $0 == nil { model.dismissSheet() } })) {
            SettingsSheetContent(model: model, sheet: $0)
        }
        .environment(\.templateSourcePackages, model.packageUnits)
    }
    @ViewBuilder private var workspace: some View {
        if model.primaryPage == .gestures {
            SettingsGestureWorkspace(model: model)
        } else {
            SettingsDetailedWorkspace(model: model, settingsContent: settingsContent)
        }
    }
    private var navigationRail: some View {
        SpiraNavigationRail(selection: model.primaryPage == .gestures ? .gestures : .settings) { page in
            Task { await model.requestNavigation(.primary(page == .gestures ? .gestures : .details)) }
        }
    }
}

/// Owns detail composition only. All routes and mutations use the shared feature model.
private struct SettingsDetailedWorkspace<SettingsContent: View>: View {
    let model: SettingsFeatureModel
    let settingsContent: SettingsContent
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                switch model.section {
                case .library:
                    SettingsTemplateWorkspace(model: model)
                default:
                    SpiraWorkspace().content {
                        VStack(spacing: 0) {
                            settingsContent.environment(\.generalSettingsPage,
                                model.detailPage == .permissions ? .permissions : .general)
                        }
                    }.footer { if model.message != nil { SettingsStatusFooter(model: model) } }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                heading(L10n.Settings.settings)
                route(.general, title: L10n.Settings.canvasGeneral, icon: "gearshape")
                route(.permissions, title: L10n.Settings.permissions, icon: "hand.raised")
                item(selected: model.section == .library, icon: "shippingbox", action: {
                    navigate(.content(nil))
                }) { Text(L10n.Settings.extensionPackages) }
            }.padding(12)
        }
        .contentMargins(.vertical, 0, for: .scrollContent)
        .frame(width: 212).frame(maxHeight: .infinity)
        .background(SpiraColors.surface)
    }

    private func heading(_ title: LocalizedStringResource) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(SpiraColors.contentSecondary).padding(.horizontal, 10).padding(.vertical, 6)
    }
    private func route(_ route: SettingsNavigationState.Detail, title: LocalizedStringResource, icon: String) -> some View {
        item(selected: model.section == .settings && model.detailPage == route, icon: icon,
            action: { navigate(.detail(route)) }) { Text(title) }
    }
    private func item<Title: View>(selected: Bool, icon: String, action: @escaping () -> Void, @ViewBuilder title: () -> Title) -> some View {
        Button(action: action) {
            HStack(spacing: 10) { Image(systemName: icon).frame(width: 20); title(); Spacer(minLength: 0) }
                .font(.callout).padding(.horizontal, 10).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .background(selected ? SpiraColors.accentContainer : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func navigate(_ intent: SettingsFeatureModel.NavigationIntent) { Task { await model.requestNavigation(intent) } }
}
