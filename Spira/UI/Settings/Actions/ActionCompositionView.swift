import SwiftUI

/// All edits remain in the sheet until confirmation; navigation never persists a draft.
struct ActionCompositionView: View {
    let context: ActionComposition
    let dependencies: ActionEditorDependencies
    let error: String?
    let save: (SpiraAction?) async -> Bool
    let close: () -> Void
    let presets: [SavedActionPreset]
    let savePreset: ((SpiraAction, String, String?) async -> Bool)?
    let renamePreset: (String, String) async -> Bool
    let removePreset: (String) async -> Bool
    let packageOperations: [PackageOperationSelection]
    let choosePackageOperation: ((PackageOperationSelection) -> Void)?
    @State private var presetToSave: SpiraAction?
    @Environment(\.settingsAppIcons) private var applications
    @State private var drafts: [String: SpiraAction]
    @State private var path: [Destination]
    @State private var query = ""
    @State private var submission = SettingsSubmissionLifecycle()
    private enum Destination: Hashable { case functions(ActionFunctionDestination), copies, presets, settings(String) }

    init(context: ActionComposition, dependencies: ActionEditorDependencies, error: String? = nil,
         save: @escaping (SpiraAction?) async -> Bool, close: @escaping () -> Void,
         presets: [SavedActionPreset]? = nil,
         savePreset: ((SpiraAction, String, String?) async -> Bool)? = nil,
         renamePreset: @escaping (String, String) async -> Bool = { _, _ in false },
         removePreset: @escaping (String) async -> Bool = { _ in false },
         packageOperations: [PackageOperationSelection] = [],
         choosePackageOperation: ((PackageOperationSelection) -> Void)? = nil) {
        self.context = context; self.dependencies = dependencies; self.error = error; self.save = save; self.close = close
        self.presets = presets ?? context.previous.savedActionPresets
        self.savePreset = savePreset; self.renamePreset = renamePreset; self.removePreset = removePreset
        self.packageOperations = packageOperations; self.choosePackageOperation = choosePackageOperation
        let initial = context.seed ?? context.action
        let initialKey = initial.map { action in
            if case .windowCommand(let command) = action.configuration {
                return "function." + ActionFunction(kind: .windowCommand, command: command).id
            }
            return "function." + ActionFunction(kind: action.type).id
        } ?? "initial"
        _drafts = State(initialValue: initial.map { [initialKey: $0] } ?? [:])
        var path: [Destination] = []
        if initial != nil { path.append(Destination.settings(initialKey)) }
        _path = State(initialValue: path)
    }
    private var functions: [ActionFunction] {
        ActionFunction.available(capability: context.placement.capability, raycastOnly: context.locksProvider)
            .filter { !context.placement.requiresShortcut || $0.kind == .keyboardShortcut }
            .filter { function in
                if case .continuous = context.placement.slot { return function.kind == .volume }
                return true
            }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            placementHeader
            SpiraFlowHost(path: $path, cancel: close) {
                ActionFunctionCategoriesView(functions: functions, query: $query, navigate: { path.append(.functions($0)) },
                    creationTitle: L10n.Settings.createNewAction) {
                    if let choosePackageOperation {
                        PackageOperationCatalogView(choices: packageOperations, choose: choosePackageOperation)
                    }
                    SpiraSettingsSection(L10n.Settings.reuseActionSettings, style: .navigation) {
                        VStack(spacing: 0) {
                            SpiraSettingsNavigationRow(L10n.Settings.myActionPresets, systemImage: "bookmark") { path.append(.presets) }
                            SpiraSettingsNavigationRow(L10n.Settings.copyActionSettings, systemImage: "doc.on.doc") { path.append(.copies) }
                        }
                    }
                    Text(L10n.Settings.localActionHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                }
                .spiraFlowPage(L10n.Settings.chooseActionEffect, showsBack: false)
            } destination: { destination in
                switch destination {
                case .functions(let functionDestination):
                    ActionFunctionDestinationView(destination: functionDestination, functions: functions, query: $query, choose: choose,
                        packageOperations: packageOperations, choosePackageOperation: choosePackageOperation)
                case .copies: copies
                case .presets:
                    ActionPresetListView(presets: context.placement.requiresShortcut ? presets.filter { context.placement.accepts($0.instantiate()) } : presets, capability: context.placement.capability, raycastOnly: context.locksProvider,
                        choose: { preset in
                            let key = "preset." + preset.id
                            drafts[key] = preset.instantiate(); path.append(.settings(key))
                        }, rename: renamePreset, remove: removePreset)
                        .spiraFlowPage(L10n.Settings.myActionPresets)
                case .settings(let key):
                    if let action = drafts[key] {
                        editor(action, key: key)
                            .spiraFlowPage(action.type.label, showsBack: !context.locksProvider, showsCancellation: false)
                    }
                }
            }
            .disabled(submission.isSaving)
            if submission.rejected, let error {
                Text(verbatim: error).font(.caption).foregroundStyle(SpiraColors.warningContent)
                    .padding(.horizontal, 24).padding(.bottom, 12)
            }
        }
        .frame(minWidth: 560, idealWidth: 600, minHeight: 620, idealHeight: 720)
        .background(SpiraColors.canvas)
        .interactiveDismissDisabled(submission.isSaving)
        .sheet(item: $presetToSave) { action in
            ActionPresetForm(title: L10n.Settings.saveActionPreset, initialName: action.displayName, presets: presets,
                save: { name, replacement in await savePreset?(action, name, replacement) ?? false }, close: { presetToSave = nil })
        }
        .onAppear { submission.enter() }.onDisappear { submission.leave() }
    }
    @ViewBuilder private var placementHeader: some View {
        if let profile = context.previous.profiles.first(where: { $0.id == context.placement.profileID }) {
            SpiraContextHeader {
                if let bundle = profile.bundleIdentifier { Text(verbatim: applications.name(bundle) ?? bundle) }
                else { Text(L10n.Settings.globalProfile) }
                Image(systemName: "chevron.right")
                Text(context.placement.region?.title ?? L10n.Settings.dial)
            }
        }
    }
    private func choose(_ function: ActionFunction) {
        let key = "function." + function.id
        if drafts[key] == nil { drafts[key] = function.draft() }
        path.append(Destination.settings(key))
    }
    private var copies: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                let sources = context.previous.actions.filter {
                    context.placement.accepts($0) && $0.isConfigured &&
                        (!context.locksProvider || $0.type == .raycastCommand)
                }
                if sources.isEmpty { Text(L10n.Settings.noMatchingFunctions).foregroundStyle(SpiraColors.contentSecondary) }
                ForEach(sources) { source in
                    Button {
                        let key = "copy." + source.id
                        if drafts[key] == nil {
                            var copy = source; copy.id = UUID().uuidString; copy.templateSlot = nil
                            drafts[key] = copy
                        }
                        path.append(Destination.settings(key))
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            SpiraNameText(source)
                            if let reference = context.previous.actionReferences(to: source.id).first(where: { $0.origin == .direct }) {
                                Text(verbatim: reference.displayTitle(applicationName: applications.name))
                                    .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    }.buttonStyle(.plain)
                }
            }.padding(24)
        }.spiraFlowPage(L10n.Settings.copyActionSettings)
    }
    private func editor(_ action: SpiraAction, key: String) -> some View {
        VStack(spacing: 0) {
            ActionEditorView(macOSShortcuts: dependencies.macOSShortcuts, action: action,
                applications: dependencies.applications,
                onChange: { changed in drafts[key] = changed; return true },
                onClose: { submit(drafts[key]) }, raycast: dependencies.raycast,
                nativeWindows: dependencies.nativeWindows, shortcutTesting: dependencies.shortcutTesting,
                locksRaycastProvider: context.locksProvider, confirmsDraft: true, showsTitle: false,
                onCancel: close, onRemove: context.action != nil && !context.locksProvider && !context.placement.requiresShortcut ? { submit(nil) } : nil,
                onReplace: { path.removeAll() },
                onSavePreset: savePreset == nil ? nil : { presetToSave = $0 },
                isSubmitting: submission.isSaving, submissionRejected: submission.rejected)
                .id(action.id)

        }
    }
    private func submit(_ action: SpiraAction?) {
        submission.submit(apply: { await save(action) }, finished: close)
    }
}

#if DEBUG
#Preview("Stage · One-shot action picker") {
    let configuration = SpiraConfiguration.demo
    let placement = ActionPlacement(profileID: AppProfile.defaultID, region: .top, slot: .stage(0, negative: false))
    let context = ActionComposition(placement: placement, previous: configuration, action: nil, locksProvider: false)
    return ActionCompositionView(context: context, dependencies: SpiraPreviewMemory(configuration).dependencies.editor,
        save: { _ in false }, close: {}).frame(width: 600, height: 740)
}
extension ActionCompositionView {
    func previewPresets() -> Self {
        var view = self; view._path = State(initialValue: [.presets]); return view
    }
}
#endif
