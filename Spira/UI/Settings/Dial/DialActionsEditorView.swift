import SwiftUI

struct DialActionsEditorView: View {
    let configuration: DialConfiguration
    let actions: [SpiraAction]
    let isInherited: Bool
    let canInherit: Bool
    let onEdit: (SpiraAction) -> Void
    let onAdd: () -> Void
    let onAssign: (String) async -> Bool
    let onRemove: (String) -> Void
    let onMove: (IndexSet, Int) -> Void
    let onAddRaycast: () -> Void
    let applications: SettingsApplicationCatalog
    let onHapticChange: (Bool) -> Void
    var onDialSetup: (DialConfigurationMutation) async -> DialSetupResult? = { _ in nil }
    var onConfirmDialSetup: (DialSetupReview) async -> Bool = { _ in false }
    var dialSetupError: String? = nil

    @Environment(\.dialPreferences) private var preferences
    @Environment(\.settingsSurfaceHierarchy) private var surfaces
    var isEnabled: Binding<Bool> = .constant(true)
    var selectedActionID: String? = nil
    var selectionToken: UUID? = nil
    @State private var navigationPath: [Page] = []
    private var page: Page { navigationPath.last ?? .overview }
    @State private var batchIsSaving = false
    @State private var isRestoring = false
    @State private var dialSetupReview: DialSetupReview?
    @State private var actionRowHeights: [String: CGFloat] = [:]
    enum Page: Hashable { case overview, add, preferences, trigger, feedback, source, quickConfiguration, applications, raycast }

    private var settings: InteractionSettingsPresentation {
        let resolved = ResolvedDial(configuration: configuration, actions: configuration.actionIDs.compactMap { id in actions.first { $0.id == id } }, isEnabled: isEnabled.wrappedValue)
        var input = GestureConfiguration(rotationSensitivity: preferences.rotationSensitivity.wrappedValue)
        input.dialHandedness = DialHandedness(rawValue: preferences.handedness.wrappedValue) ?? .right
        return .init(resolved: resolved.resolved(configuration: input))
    }
    var body: some View {
        SpiraPageStack(pages: [Page.overview] + navigationPath, canGoBack: !batchIsSaving && !isRestoring, onBack: back) { displayedPage in
            pageContent(displayedPage)
        }
        .sheet(item: $dialSetupReview) { setup in
            DialSetupConfirmation(setup: setup, error: dialSetupError, confirm: { await onConfirmDialSetup(setup) },
                finished: {
                    dialSetupReview = nil
                    if !setup.isRestoring { navigationPath.removeAll() }
                }, close: { dialSetupReview = nil })
        }
        .onChange(of: selectionToken) { _, token in if token != nil { navigationPath.removeAll() } }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(surfaces.background)
    }

    private func back() {
        guard !batchIsSaving, !isRestoring, !navigationPath.isEmpty else { return }
        navigationPath.removeLast()
    }

    @discardableResult private func requestDialSetup(_ mutation: DialConfigurationMutation) async -> Bool {
        switch await onDialSetup(mutation) {
        case .saved: return true
        case .review(let setup): dialSetupReview = setup; return true
        case nil: return false
        }
    }

    private func finishQuickSetup() {
        if dialSetupReview == nil { navigationPath.removeAll() }
    }

    private var quickSetupTitle: LocalizedStringResource {
        canInherit && !isInherited ? L10n.Settings.reviewDialChanges : L10n.Settings.applyDialConfiguration
    }

    private func pageContent(_ displayedPage: Page) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if displayedPage == .overview {
                SpiraSettingsToggleRow(title: L10n.Settings.dial, systemImage: "rotate.right", isOn: isEnabled)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                Divider().padding(.horizontal, 16)
            } else {
                SpiraPageHeader(pageTitle(displayedPage), back: back).disabled(batchIsSaving || isRestoring)
                    .padding(.horizontal, 16).padding(.vertical, 12)
            }
            if displayedPage == .applications {
                ApplicationDialSetupView(catalog: applications, apply: { values in
                    await requestDialSetup(.applications(values.map { .init(name: $0.name, bundleIdentifier: $0.bundleIdentifier) }))
                }, finished: finishQuickSetup, onBusyChange: { batchIsSaving = $0 }, applyTitle: quickSetupTitle)
            } else if displayedPage == .raycast {
                RaycastDialSetupView(actions: actions, apply: { await requestDialSetup(.raycast($0)) }, add: onAddRaycast, edit: onEdit,
                    finished: finishQuickSetup, onBusyChange: { batchIsSaving = $0 }, applyTitle: quickSetupTitle)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: GestureDetailMetrics.groupSpacing) {
                            switch displayedPage {
                            case .overview: overview
                            case .add: addActions
                            case .preferences: DialPreferencesPresentation()
                            case .trigger:
                                InteractionSettingsOperationSummary(presentation: settings)
                                SpiraSettingsSection(L10n.Settings.inputSettings) {
                                    SpiraSettingsRow(L10n.Settings.inputSettings, systemImage: "hand.draw") {
                                        Text(settings.inputTitle).foregroundStyle(SpiraColors.contentSecondary)
                                    }
                                }
                            case .feedback:
                                SpiraSettingsSection(L10n.Settings.feedback) {
                                    SpiraSettingsToggleRow(title: L10n.Settings.haptics, systemImage: "waveform",
                                        isOn: Binding(get: { configuration.hapticEnabled }, set: onHapticChange))
                                }
                            case .source: sourceSettings
                            case .quickConfiguration: quickConfiguration
                            case .applications, .raycast: EmptyView()
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentMargins(.horizontal, 16, for: .scrollContent)
                    .contentMargins(.vertical, 16, for: .scrollContent)
                    .modifier(DetailSelectionFocus(selection: selectedActionID, token: selectionToken,
                        enabled: displayedPage == .overview && page == .overview, proxy: proxy))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func pageTitle(_ page: Page) -> LocalizedStringResource {
        switch page {
        case .overview: L10n.Settings.dial
        case .add: L10n.Settings.addAction
        case .preferences: L10n.Settings.responseSettings
        case .trigger: L10n.Settings.inputSettings
        case .feedback: L10n.Settings.gestureFeedback
        case .source: L10n.Settings.configurationScope
        case .quickConfiguration: L10n.Settings.dialQuickConfiguration
        case .applications: L10n.Settings.favoriteApplications
        case .raycast: L10n.Settings.raycastConfiguration
        }
    }
    private var quickConfiguration: some View {
        SpiraSettingsSection(style: .navigation) {
            VStack(spacing: 0) {
                SpiraSettingsNavigationRow(L10n.Settings.favoriteApplications, systemImage: "app.badge") { navigationPath.append(.applications) }
                SpiraSettingsNavigationRow(L10n.Settings.raycastConfiguration, systemImage: "bolt") { navigationPath.append(.raycast) }
            }
        }
    }
    private var overview: some View {
        VStack(alignment: .leading, spacing: GestureDetailMetrics.groupSpacing) {
            InteractionSettingsOperationSummary(presentation: settings)
            SpiraSettingsSection(L10n.Settings.dialActions, style: .navigation) {
                VStack(alignment: .leading, spacing: 0) {
                    if configuration.actionIDs.isEmpty {
                        Text(L10n.Settings.noDialActions).font(.body)
                            .foregroundStyle(SpiraColors.contentSecondary)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    } else { actionList }
                    SpiraSettingsNavigationRow(L10n.Settings.addAction, systemImage: "plus", action: onAdd)
                        .disabled(configuration.actionIDs.count >= 5)
                }
            }
            InteractionSettingsNavigation(presentation: settings) { page in
                switch page {
                case .trigger: navigationPath.append(.trigger)
                case .response: navigationPath.append(.preferences)
                case .feedback: navigationPath.append(.feedback)
                case .source: navigationPath.append(.source)
                }
            }
        }
    }

    private var sourceSettings: some View {
        VStack(alignment: .leading, spacing: GestureDetailMetrics.groupSpacing) {
            Text(!canInherit ? L10n.Settings.dialGlobalScopeHelp :
                (isInherited ? L10n.Settings.dialInheritedScopeHelp : L10n.Settings.dialAppScopeHelp))
                .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            SpiraSettingsSection(style: .navigation) {
                SpiraSettingsNavigationRow(L10n.Settings.dialQuickConfiguration, systemImage: "square.stack.3d.up") { navigationPath.append(.quickConfiguration) }
            }
            if canInherit && !isInherited {
                SpiraSettingsSection(L10n.Settings.configurationScope, footer: L10n.Settings.dialRestoreScopeHelp) {
                    Button(L10n.Settings.inheritGlobal) {
                        guard !isRestoring else { return }
                        isRestoring = true
                        Task {
                            await requestDialSetup(.restoreInheritance)
                            isRestoring = false
                        }
                    }.disabled(isRestoring)
                }
            }
        }
    }

    /// Keep native reordering while the enclosing Detail owns scrolling and card insets.
    /// macOS plain List adds an eight-point horizontal gutter even with zero row insets.
    private static let nativeListHorizontalGutter: CGFloat = 8
    private var actionList: some View {
        List {
            ForEach(configuration.actionIDs, id: \.self) { id in
                if let action = actions.first(where: { $0.id == id }) {
                    HStack(spacing: 8) {
                        Button { onEdit(action) } label: {
                            SpiraSettingsActionRow(action: action) {
                                if !action.isEnabled {
                                    Image(systemName: "pause.circle")
                                        .foregroundStyle(SpiraColors.contentSecondary)
                                        .help(L10n.Common.disabled)
                                        .accessibilityLabel(L10n.Common.disabled)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L10n.Settings.editActionSettings)
                        Menu {
                            Button(L10n.Settings.editActionSettings) { onEdit(action) }
                            Button(L10n.Settings.removeFromMenu) { onRemove(id) }
                        } label: {
                            Image(systemName: "ellipsis")
                                .foregroundStyle(SpiraColors.contentSecondary)
                                .frame(width: 28, height: 44)
                        }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden)
                            .frame(width: 28, height: 44)
                            .accessibilityLabel(L10n.Settings.editActionSettings)
                    }
                    .modifier(DetailSelectionHighlight(selected: selectedActionID == id, token: selectionToken))
                    .id(id)
                    .background {
                        GeometryReader { geometry in
                            Color.clear.preference(key: DialActionRowHeights.self, value: [id: geometry.size.height])
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }.onMove(perform: onMove)
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 44)
        .contentMargins(0, for: .scrollContent)
        .frame(height: configuration.actionIDs.reduce(CGFloat.zero) { $0 + (actionRowHeights[$1] ?? 44) })
        .scrollDisabled(true).scrollContentBackground(.hidden)
        .onPreferenceChange(DialActionRowHeights.self) { heights in
            actionRowHeights.merge(heights) { _, height in height }
        }
        // Cancel only the platform List gutter; the shared section still owns its 16pt inset.
        .padding(.horizontal, -Self.nativeListHorizontalGutter)
    }
    private var addActions: some View {
        SpiraSettingsSection(style: .navigation) {
            SpiraSettingsNavigationRow(L10n.Settings.chooseFunction, systemImage: "plus", action: onAdd)
        }
    }

}

private struct DialSetupConfirmation: View {
    let setup: DialSetupReview
    let error: String?
    let confirm: () async -> Bool
    let finished: () -> Void
    let close: () -> Void
    @State private var submission = SettingsSubmissionLifecycle()

    private var title: LocalizedStringResource {
        setup.isRestoring ? L10n.Settings.inheritGlobal : L10n.Settings.replaceDial
    }

    var body: some View {
        VStack(spacing: 0) {
            SpiraContextHeader { Text(title) }
            SpiraReviewSurface(isBusy: submission.isSaving, error: submission.rejected
                ? (error.map { Text(verbatim: $0) } ?? Text(L10n.Settings.rejectedChange)) : nil, cancel: close) {
                DialApplicationComparison(prepared: setup.review.prepared, target: .profile(setup.profileID))
            } confirmation: {
                Button(title) { submission.submit(apply: confirm, finished: finished) }
                    .keyboardShortcut(.defaultAction).disabled(submission.rejected)
            }
        }
        .frame(width: 640, height: 560).background(SpiraColors.canvas)
        .onAppear { submission.enter() }
        .onDisappear { submission.leave() }
    }
}

private struct DialActionRowHeights: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { _, height in height }
    }
}


struct ApplicationDialSetupView: View {
    let catalog: SettingsApplicationCatalog
    let apply: ([SettingsApplication]) async -> Bool
    let finished: () -> Void
    var onBusyChange: (Bool) -> Void = { _ in }
    var applyTitle = L10n.Settings.applyDialConfiguration
    @State private var model = ApplicationCatalogModel()
    @State private var selectedIDs: [String] = []
    @State private var submission = SettingsSubmissionLifecycle()
    private var selected: [SettingsApplication] { selectedIDs.compactMap { id in model.applications.first { $0.bundleIdentifier == id } } }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L10n.Settings.favoriteApplicationsHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                    ApplicationChoiceContent(applications: model.applications, loaded: model.loaded, selectedIDs: selectedIDs, width: nil,
                        canChoose: { selectedIDs.contains($0.bundleIdentifier) || selectedIDs.count < 5 }, choose: { application in
                            if selectedIDs.contains(application.bundleIdentifier) { selectedIDs.removeAll { $0 == application.bundleIdentifier } }
                            else if selectedIDs.count < 5 { selectedIDs.append(application.bundleIdentifier) }
                        })
                    ForEach(Array(selected.enumerated()), id: \.element.bundleIdentifier) { index, application in
                        HStack { Text(index + 1, format: .number); SpiraIcon("app", size: 24).automaticApplication(application.bundleIdentifier); Text(verbatim: application.name) }
                    }
                }.padding(.horizontal, 16).padding(.bottom, 16)
            }
            if submission.rejected { Text(L10n.Settings.rejectedChange).font(.caption).foregroundStyle(SpiraColors.warningContent).padding(.horizontal, 16).padding(.bottom, 8) }
            SpiraActionBar(isBusy: submission.isSaving, density: .compact) {
                Text(L10n.Settings.selectedCount(selectedIDs.count)).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            } actions: {
                Button(applyTitle) {
                    let chosen = selected
                    submission.submit(apply: { await apply(chosen) }, finished: finished)
                }.keyboardShortcut(.defaultAction).disabled(submission.isSaving || selectedIDs.isEmpty || selected.count != selectedIDs.count)
            }
        }
        .disabled(submission.isSaving)
        .task { await model.refresh(selectedIDs: [], catalog: catalog) }
        .onAppear { submission.enter() }
        .onChange(of: submission.isSaving, initial: true) { _, busy in onBusyChange(busy) }
        .onDisappear { submission.leave(); model.cancel(); onBusyChange(false) }
    }
}

#if DEBUG
extension DialActionsEditorView {
    func previewNavigationPath(_ path: [Page]) -> Self {
        var view = self; view._navigationPath = State(initialValue: path); return view
    }
}
#endif

#if DEBUG
#Preview("Dial · Favorite apps setup") {
    ApplicationDialSetupView(catalog: ApplicationActionCanvasFixture.catalog, apply: { _ in true }, finished: {})
        .padding(16).frame(width: 380, height: 640)
}
#Preview("Dial · Inherit Global confirmation") {
    var previous = SpiraConfiguration.demo
    let action = DialConfigurationCanvasFixture.commands[0]
    let profile = AppProfile(id: "dial-preview", bundleIdentifier: "com.apple.Safari",
        dialOverride: .disabled(.init(actionIDs: [action.id], localActions: [action], hapticEnabled: false)), isEnabled: true)
    previous.profiles.append(profile)
    let prepared = try! ConfigurationPlanner.prepare([.dial(profileID: profile.id, mutation: .restoreInheritance)], in: previous)
    return DialSetupConfirmation(setup: .init(profileID: profile.id, isRestoring: true,
        review: .init(handle: UUID(), prepared: prepared)), error: nil, confirm: { false }, finished: {}, close: {})
}
#endif

struct RaycastDialSetupView: View {
    let actions: [SpiraAction]
    let apply: ([String]) async -> Bool
    let add: () -> Void
    let edit: (SpiraAction) -> Void
    let finished: () -> Void
    var onBusyChange: (Bool) -> Void = { _ in }
    var applyTitle = L10n.Settings.applyDialConfiguration
    @State private var selectedIDs: [String] = []
    @State private var submission = SettingsSubmissionLifecycle()
    private var commands: [SpiraAction] { actions.filter { $0.type == .raycastCommand } }
    private var eligibleIDs: Set<String> { Set(commands.filter { $0.isEnabled && $0.isConfigured }.map(\.id)) }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L10n.Settings.raycastDialHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                    SpiraSettingsSection {
                        VStack(spacing: 0) {
                            ForEach(commands) { action in
                                if eligibleIDs.contains(action.id) {
                                    SpiraSettingsChoiceRow(systemImage: "bolt", isSelected: selectedIDs.contains(action.id), action: {
                                        if selectedIDs.contains(action.id) { selectedIDs.removeAll { $0 == action.id } }
                                        else if selectedIDs.count < 5 { selectedIDs.append(action.id) }
                                    }) { SpiraNameText(action) } subtitle: { EmptyView() }
                                    .disabled(!selectedIDs.contains(action.id) && selectedIDs.count >= 5)
                                } else {
                                    SpiraSettingsNavigationRow(action: { edit(action) }) {
                                        SpiraSettingsActionRow(action: action) {
                                            Text(action.isEnabled ? L10n.Settings.incompleteAction : L10n.Common.disabled)
                                                .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                                        }
                                    }
                                }
                            }
                            if commands.isEmpty { Text(L10n.Settings.noRaycastDialActions).font(.caption).foregroundStyle(SpiraColors.contentSecondary) }
                            SpiraSettingsNavigationRow(L10n.Settings.createAction, systemImage: "plus") { add() }
                        }
                    }
                    ForEach(Array(selectedIDs.enumerated()), id: \.element) { index, id in
                        if let action = actions.first(where: { $0.id == id }) {
                            HStack { Text(index + 1, format: .number); SpiraSettingsIcon(action: action, size: 24); SpiraNameText(action) }
                        }
                    }
                }.padding(.horizontal, 16).padding(.bottom, 16)
            }
            if submission.rejected { Text(L10n.Settings.rejectedChange).font(.caption).foregroundStyle(SpiraColors.warningContent).padding(.horizontal, 16).padding(.bottom, 8) }
            SpiraActionBar(isBusy: submission.isSaving, density: .compact) {
                Text(L10n.Settings.selectedCount(selectedIDs.count)).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            } actions: {
                Button(applyTitle) {
                    let ids = selectedIDs
                    submission.submit(apply: { await apply(ids) }, finished: finished)
                }.keyboardShortcut(.defaultAction).disabled(submission.isSaving || selectedIDs.isEmpty || !Set(selectedIDs).isSubset(of: eligibleIDs))
            }
        }
        .disabled(submission.isSaving)
        .onAppear { submission.enter() }
        .onChange(of: submission.isSaving, initial: true) { _, busy in onBusyChange(busy) }
        .onDisappear { submission.leave(); onBusyChange(false) }
        .onChange(of: actions) { _, _ in selectedIDs.removeAll { !eligibleIDs.contains($0) } }
    }
}

#if DEBUG
enum DialConfigurationCanvasFixture {
    static let commands = [
        SpiraAction(id: "fixture.search", name: "Search Menu Items", icon: "magnifyingglass", configuration: .raycastCommand("raycast://extensions/fixture/commands/search")),
        SpiraAction(id: "fixture.clipboard", name: "Clipboard History", icon: "clipboard", configuration: .raycastCommand("raycast://extensions/fixture/commands/clipboard"))
    ]
    static let actions = commands + (1...3).map { index in
        SpiraAction(id: "fixture.reference.\(index)", name: "Reference \(index)", icon: "link", configuration: .openURL("https://example.test/\(index)"))
    }
    @MainActor static func view(path: [DialActionsEditorView.Page] = [], isInherited: Bool = false, canInherit: Bool = false) -> some View {
        DialActionsEditorView(configuration: .init(actionIDs: actions.map(\.id)), actions: actions,
            isInherited: isInherited, canInherit: canInherit, onEdit: { _ in }, onAdd: {}, onAssign: { _ in true },
            onRemove: { _ in }, onMove: { _, _ in }, onAddRaycast: {},
            applications: ApplicationActionCanvasFixture.catalog, onHapticChange: { _ in }, onDialSetup: { _ in .saved })
            .previewNavigationPath(path)
            .foregroundStyle(SpiraColors.contentPrimary).tint(SpiraColors.accentContent)
    }
}
extension RaycastDialSetupView {
    func previewSelection(_ ids: [String]) -> Self {
        var view = self; view._selectedIDs = State(initialValue: ids); return view
    }
}
#Preview("Dial · Global") { DialConfigurationCanvasFixture.view() }
#Preview("Dial · App inherited") { DialConfigurationCanvasFixture.view(isInherited: true, canInherit: true) }
#Preview("Dial · App custom") { DialConfigurationCanvasFixture.view(canInherit: true) }
#Preview("Dial · Quick configuration") { DialConfigurationCanvasFixture.view(path: [.quickConfiguration]) }
#Preview("Dial · Raycast configuration") { DialConfigurationCanvasFixture.view(path: [.quickConfiguration, .raycast]) }
#endif
