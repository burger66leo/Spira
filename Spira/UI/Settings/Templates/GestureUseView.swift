import SwiftUI
import SpiraExtensionKit

struct TemplateApplicationTitle: View {
    let context: GestureApplicationContext
    var body: some View {
        if let definition = context.definition {
            VStack(alignment: .leading, spacing: 4) {
                SpiraTemplateText(definition: definition)
                SpiraTemplateSource(definition: definition)
            }
        }
    }
}

/// App/position selection is local to this use flow; browsing never changes the active Profile.
struct GestureUseView: View {
    let context: GestureApplicationContext
    let error: String?
    let prepare: (ConfigurationDestination, GestureStartRegion) async -> TemplateApplicationReview?
    let save: (TemplateApplicationReview) async -> Bool
    let finished: (TemplateApplicationReview) async -> Void
    let close: () -> Void
    var unknownWriteRequest: () -> UUID? = { nil }
    var chooseApplication: () -> SettingsApplication? = { nil }
    var isStale = false
    var refresh: () async -> Void = {}
    @Environment(\.settingsAppIcons) private var apps
    @State private var path: [Page] = []
    @State private var review: TemplateApplicationReview?
    @State private var submission = SettingsSubmissionLifecycle()
    @State private var chosenApplication: SettingsApplication?
    @State private var preparationVisit: UUID?
    @State private var isPreparing = false
    @State private var preparationFailed = false
    @State private var isRefreshing = false
    private enum Page: Hashable { case positions(ConfigurationDestination), review }
    var body: some View {
        VStack(spacing: 0) {
            SpiraContextHeader { TemplateApplicationTitle(context: context) }
            SpiraFlowHost(path: Binding(get: { path }, set: {
                preparationVisit = nil
                preparationFailed = false
                path = $0
            }), cancel: close) {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(context.previous.profiles) { profile in
                            let destination = ConfigurationDestination(profile: profile)
                            if context.definition?.allows(destination) == true {
                                ContentPlacementAppRow(profile: profile, isAvailable: context.definition?.isDial == true || !context.targets(in: destination).isEmpty) {
                                    path.append(.positions(destination))
                                }
                            }
                        }
                        if context.definition?.scope == .universal {
                            SpiraSettingsNavigationRow(L10n.Settings.addApplication, systemImage: "plus") {
                                guard let application = chooseApplication() else { return }
                                chosenApplication = application
                                path.append(.positions(.application(application.bundleIdentifier)))
                            }
                        } else if case .applications(let ids) = context.definition?.scope {
                            ForEach(ids.sorted().filter { id in !context.previous.profiles.contains { $0.bundleIdentifier == id } }, id: \.self) { id in
                                let destination = ConfigurationDestination.application(id)
                                if context.definition?.allows(destination) == true {
                                    SpiraSettingsNavigationRow(action: { path.append(.positions(destination)) }) {
                                        Label { Text(verbatim: destinationName(destination)) } icon: { Image(systemName: "app") }
                                    }
                                }
                            }
                        }
                    }.padding(20)
                }.spiraFlowPage(L10n.Settings.chooseTemplateApp, showsBack: false)
            } destination: { page in
                switch page {
                case .positions(let id): positions(id)
                case .review:
                    if let review { confirmation(review) }
                }
            }.disabled(submission.isSaving)
        }.frame(width: 600, height: 720).background(SpiraColors.canvas)
        .interactiveDismissDisabled(submission.isSaving)
        .onAppear { submission.enter() }
        .onDisappear { preparationVisit = nil; submission.leave() }
        .onChange(of: path) { _, _ in submission.enter() }
    }
    private func destinationName(_ destination: ConfigurationDestination) -> String {
        guard let id = destination.bundleIdentifier else { return String(localized: L10n.Settings.globalScope) }
        if let chosenApplication, chosenApplication.bundleIdentifier == id { return chosenApplication.name }
        return apps.name(id) ?? id
    }
    private func positions(_ destination: ConfigurationDestination) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: destinationName(destination)).font(.headline)
                if isStale || preparationFailed {
                    (error.map { Text(verbatim: $0) } ?? Text(L10n.Settings.settingsChanged))
                        .font(.caption).foregroundStyle(SpiraColors.warningContent)
                    refreshButton
                }
                if context.definition?.isDial == true {
                    ContentPlacementPositionRow(region: .center, action: { preparePosition(destination, .center) }) { EmptyView() }
                        .disabled(isPreparing || isStale || isRefreshing)
                }
                ForEach(context.targets(in: destination)) { target in
                    ContentPlacementPositionRow(region: target.startRegion,
                        action: { preparePosition(destination, target.startRegion) }) { EmptyView() }
                        .disabled(isPreparing || isStale || isRefreshing)
                }
                if isPreparing { ProgressView().controlSize(.small) }
                if context.definition?.isDial != true && context.targets(in: destination).isEmpty { Text(L10n.Settings.noCompatibleTemplatePositions) }
            }.padding(20)
        }.spiraFlowPage(L10n.Settings.chooseTemplatePosition)
    }
    private func preparePosition(_ destination: ConfigurationDestination, _ region: GestureStartRegion) {
        guard !isPreparing else { return }
        let visit = UUID()
        preparationVisit = visit
        preparationFailed = false
        isPreparing = true
        Task { @MainActor in
            let prepared = await prepare(destination, region)
            isPreparing = false
            guard preparationVisit == visit else { return }
            preparationVisit = nil
            guard let prepared else { preparationFailed = true; return }
            review = prepared
            path.append(.review)
        }
    }
    private var refreshButton: some View {
        Button(L10n.Settings.reviewLatestSettings) {
            isRefreshing = true
            Task { @MainActor in
                await refresh()
                isRefreshing = false
            }
        }.disabled(isRefreshing || isPreparing)
    }
    private func confirmation(_ value: TemplateApplicationReview) -> some View {
        SpiraReviewSurface(isBusy: submission.isSaving,
            error: isStale || submission.rejected
                ? (error.map { Text(verbatim: $0) } ?? Text(isStale ? L10n.Settings.settingsChanged : L10n.Settings.rejectedChange)) : nil,
            cancel: close) {
            if let profile = value.candidate.profiles.first(where: { $0.id == value.profileID }) {
                Label { Text(verbatim: destinationName(value.destination)) } icon: { AppProfileIcon(profile: profile) }
            }
            if !value.review.prepared.previous.profiles.contains(where: { value.destination.matches($0) }) {
                Text(L10n.Settings.presetNewProfile).font(.callout).foregroundStyle(SpiraColors.contentSecondary)
            }
            GestureApplicationChangeSection(prepared: value.review.prepared, target: value.destination.inspectionTarget,
                region: value.region, definitions: context.definitions)
            Text(L10n.Settings.templateUseNotice).font(.callout).foregroundStyle(SpiraColors.contentSecondary)
        } confirmation: {
            if (isStale || submission.rejected) && unknownWriteRequest() == nil {
                refreshButton
            }
            if !isStale {
                Button(L10n.Settings.confirmTemplateUse) {
                    submission.submit(apply: { await save(value) }, finished: { await finished(value) }, unknown: unknownWriteRequest)
                }.keyboardShortcut(.defaultAction).disabled(isRefreshing || unknownWriteRequest() != nil)
            }
        }.spiraFlowPage(L10n.Settings.reviewTemplateUse, showsCancellation: false)
    }

}

#if DEBUG
extension GestureUseView {
    func previewPositions(_ destination: ConfigurationDestination) -> Self {
        var view = self; view._path = State(initialValue: [.positions(destination)]); return view
    }
    func previewSubmission(_ lifecycle: SettingsSubmissionLifecycle) -> Self {
        var view = self; view._submission = State(initialValue: lifecycle); return view
    }
    func previewReview(_ value: TemplateApplicationReview) -> Self {
        var view = self; view._review = State(initialValue: value)
        view._path = State(initialValue: [.positions(value.destination), .review]); return view
    }
}
#Preview("Template use · App selection") {
    let context = GestureApplicationContext(item: .template(AppPackageResources.initialGestures[0].reference),
        previous: .demo, definitions: AppPackageResources.initialGestures)
    GestureUseView(context: context, error: nil, prepare: { _, _ in nil }, save: { _ in false }, finished: { _ in }, close: {})
}
#endif


private struct GestureKitActionList: View {
    let actions: [SpiraAction]
    var showsBinding = false
    var body: some View {
        if actions.isEmpty { Text(L10n.Settings.presetEmptyDial) }
        ForEach(Array(actions.enumerated()), id: \.offset) { _, action in
            VStack(alignment: .leading, spacing: 4) {
                SpiraSettingsActionRow(action: action) {
                    if !action.isEnabled {
                        Image(systemName: "pause.circle")
                            .foregroundStyle(SpiraColors.contentSecondary)
                            .accessibilityLabel(L10n.Common.disabled)
                    }
                    if case .keyboardShortcut(let shortcut) = action.configuration {
                        Text(verbatim: shortcut.display).font(.caption)
                            .foregroundStyle(SpiraColors.contentSecondary)
                    }
                }
                localCommandDetails(action)
                if showsBinding {
                    switch action.configuration {
                    case .launchApplication(let bundleID), .openURL(let bundleID),
                         .macOSShortcut(let bundleID), .raycastCommand(let bundleID):
                        Text(verbatim: bundleID).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                            .textSelection(.enabled)
                    default: EmptyView()
                    }
                }
            }
        }
    }
}

struct StandaloneDialUseView: View {
    static let size = CGSize(width: 460, height: 404)

    let model: SettingsFeatureModel
    let context: StandaloneDialApplication
    @Environment(\.settingsAppIcons) private var apps
    @State private var isSubmitting = false

    private var isStale: Bool { model.configuration != context.previous }
    private var application: String { apps.name(context.bundleID) ?? context.bundleID }
    private var error: Text? {
        if let message = model.message { return Text(verbatim: message) }
        if isStale { return Text(L10n.Settings.settingsChanged) }
        return nil
    }

    var body: some View {
        SpiraReviewSurface(isBusy: isSubmitting || model.isSaving, error: error, cancel: model.dismissSheet) {
            HStack(spacing: 12) {
                SpiraSettingsIcon(icon: context.definition.icon, size: 36, palette: context.definition.appearance.palette)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.Settings.dialTemplateUse(context.definition.displayTitle))
                        .font(.headline).accessibilityAddTraits(.isHeader)
                    Text(L10n.Settings.dialTemplateDestination(application))
                        .font(.subheadline).foregroundStyle(SpiraColors.contentSecondary)
                }
            }
            SpiraSettingsSection {
                GestureKitActionList(actions: context.actions, showsBinding: true)
            }
        } confirmation: {
            Button(context.replacesStoredDial ? L10n.Settings.dialTemplateReplace : L10n.Settings.dialTemplateApply) {
                isSubmitting = true
                Task {
                    await model.submitStandaloneDial(context)
                    isSubmitting = false
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isStale || model.loadError != nil || model.unknownWriteRequestID != nil)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(SpiraColors.canvas)
    }
}

@ViewBuilder private func localCommandDetails(_ action: SpiraAction) -> some View {
    if case .localCommand(let executable, let arguments, _) = action.configuration {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: executable)
            ForEach(Array(arguments.enumerated()), id: \.offset) { _, argument in
                Text(verbatim: String(reflecting: argument))
            }
        }.font(.caption.monospaced()).textSelection(.enabled)
    }
}

private struct GestureReviewActionMapping: View {
    let binding: GestureBinding
    let actions: [SpiraAction]

    var body: some View {
        if binding.usesStageLayout, case .staged(let stages) = binding.interaction.operation {
            GestureStageMappingRows(binding: binding, actions: actions) { index, _, action in
                VStack(alignment: .leading, spacing: 4) {
                    GestureStageCommandLabel(index: index, action: action)
                    if let action {
                        if case .keyboardShortcut(let shortcut) = action.configuration {
                            Text(verbatim: shortcut.display).font(.caption)
                                .foregroundStyle(SpiraColors.contentSecondary)
                        }
                        localCommandDetails(action)
                    }
                }
            }
            let stageIDs = Set(stages.flatMap { [$0.negativeActionID, $0.positiveActionID] })
            let additional = actions.filter { !stageIDs.contains($0.id) }
            if !additional.isEmpty { GestureKitActionList(actions: additional) }
        } else {
            GestureKitActionList(actions: actions)
        }
    }
}
private func applicationComparison<Before: View, After: View>(@ViewBuilder before: () -> Before, @ViewBuilder after: () -> After) -> some View {
    HStack(alignment: .top, spacing: 16) {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.Settings.beforeTemplateUse).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            before()
        }.frame(maxWidth: .infinity, alignment: .topLeading)
        Image(systemName: "arrow.right").font(.caption).foregroundStyle(SpiraColors.contentSecondary).padding(.top, 2).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.Settings.afterTemplateUse).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            after()
        }.frame(maxWidth: .infinity, alignment: .topLeading)
    }.font(.callout).fixedSize(horizontal: false, vertical: true)
}

struct DialApplicationComparison: View {
    let prepared: PreparedConfiguration
    let target: ConfigurationInspectionTarget

    var body: some View {
        applicationComparison {
            DialApplicationSnapshot(configuration: prepared.previous, target: target, showsBinding: true)
        } after: {
            DialApplicationSnapshot(configuration: prepared.candidate, target: target, showsBinding: true)
        }
    }
}

private struct DialApplicationSnapshot: View {
    let configuration: SpiraConfiguration
    let target: ConfigurationInspectionTarget
    var showsBinding = false
    var body: some View {
        if let resolution = try? ConfigurationResolver.resolve(configuration, mode: .inspect(target: target)) {
            VStack(alignment: .leading, spacing: 8) {
                Text(resolution.dial.isEnabled ? L10n.Common.enabled : L10n.Common.disabled)
                    .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                if resolution.storedProfile?.isDefault != true {
                    Text(resolution.storedProfile?.dial == nil ? ProfileGestureMode.inherit.title : ProfileGestureMode.custom.title)
                        .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                }
                GestureKitActionList(actions: resolution.dial.configuration.actionIDs.compactMap { id in
                    resolution.dial.configuration.localActions.first { $0.id == id }
                }, showsBinding: showsBinding)
                LabeledContent { Text(resolution.dial.configuration.hapticEnabled ? L10n.Common.enabled : L10n.Common.disabled) } label: { Text(L10n.Settings.haptics) }
                    .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The same prepared values that will be committed drive both application reviews.
private struct GestureApplicationChangeSection: View {
    let prepared: PreparedConfiguration
    let target: ConfigurationInspectionTarget
    let region: GestureStartRegion
    let definitions: [GestureSourceDefinition]

    var body: some View {
        SpiraSettingsSection(region == .center ? L10n.Settings.dial : region.title) {
            applicationComparison {
                snapshot(prepared.previous)
            } after: {
                snapshot(prepared.candidate)
            }

            if region == .center {
                Text(L10n.Settings.localInputRetained).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            } else if let before = try? ConfigurationResolver.resolve(prepared.previous, mode: .inspect(target: target)).edges.first(where: { $0.binding.startRegion == region })?.binding,
                      let after = try? ConfigurationResolver.resolve(prepared.candidate, mode: .inspect(target: target)).edges.first(where: { $0.binding.startRegion == region })?.binding {
                Text(before.interaction.behaviorContract().route == after.interaction.behaviorContract().route || after.tuning == nil
                     ? L10n.Settings.localInputRetained : L10n.Settings.localInputRouteDefaults)
                    .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            }
            if let resolution = try? ConfigurationResolver.resolve(prepared.candidate, mode: .inspect(target: target)), resolution.storedProfile?.isDefault == false {
                Text(L10n.Settings.localInputIndependent).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            }
        }
    }

    @ViewBuilder private func snapshot(_ configuration: SpiraConfiguration) -> some View {
        if region == .center {
            DialApplicationSnapshot(configuration: configuration, target: target)
        } else if let resolution = try? ConfigurationResolver.resolve(configuration, mode: .inspect(target: target)),
           let edge = resolution.edges.first(where: { $0.binding.startRegion == region }) {
            let binding = edge.binding
            let enabled = edge.configuredEnabled && resolution.profileActive
            let actions = configuration.actions
            VStack(alignment: .leading, spacing: 8) {
                Label(enabled ? L10n.Common.enabled : L10n.Common.disabled,
                    systemImage: enabled ? "checkmark.circle" : "pause.circle")
                    .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                if resolution.storedProfile?.isDefault != true {
                    Text(edge.mode.title).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                }
                Text(InteractionSettingsPresentation(binding: binding, actions: actions).title).fontWeight(.medium)
                if binding.triggerConfiguration.activation == .tap {
                    Text(L10n.Settings.tapRegionCount(binding.triggerConfiguration.tapZones?.count ?? 1))
                        .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                }
                if let definition = definitions.first(where: { $0.matches(origin: binding.origin) }) {
                    SpiraTemplateText(definition: definition).font(.caption)
                        .foregroundStyle(SpiraColors.contentSecondary)
                }
                LabeledContent { Text(binding.armingSeconds, format: .number.precision(.fractionLength(0...2))) } label: { Text(L10n.Settings.armingSeconds) }
                    .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                LabeledContent { Text(binding.freezePointer ? L10n.Common.enabled : L10n.Common.disabled) } label: { Text(L10n.Settings.freezePointer) }
                    .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                LabeledContent { Text(binding.hapticEnabled ? L10n.Common.enabled : L10n.Common.disabled) } label: { Text(L10n.Settings.haptics) }
                    .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                GestureReviewActionMapping(binding: binding, actions: binding.referencedActionIDs.compactMap { id in
                    actions.first { $0.id == id }
                })
                if let tuning = binding.continuousTuning {
                    LabeledContent { Text(tuning.relativeSpeed, format: .number.precision(.fractionLength(1))) } label: { Text(L10n.Settings.responseSettings) }
                    LabeledContent { Text(binding.neutralDistance, format: .percent) } label: { Text(L10n.Settings.neutralDistance) }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct GestureKitUseView: View {
    @Environment(\.settingsAppIcons) private var apps
    let context: GestureKitApplicationContext
    let error: String?
    let prepare: (PackageConfigurationChoices, [String: String]) async -> GestureKitApplicationReview?
    let save: (GestureKitApplicationReview) async -> Bool
    let finished: (GestureKitApplicationReview) async -> Void
    let close: () -> Void
    var chooseApplication: () -> SettingsApplication? = { nil }
    var unknownWriteRequest: () -> UUID? = { nil }
    @State private var localPaths: [String: String] = [:]
    @State private var showsLocalPaths: Bool
    @State private var choices: PackageConfigurationChoices
    @State private var chosenApplication: SettingsApplication?
    @State private var path: [Bool] = []
    @State private var review: GestureKitApplicationReview?
    @State private var submission = SettingsSubmissionLifecycle()
    init(context: GestureKitApplicationContext, error: String?, localPathsInitiallyExpanded: Bool = true,
         prepare: @escaping (PackageConfigurationChoices, [String: String]) async -> GestureKitApplicationReview?,
         save: @escaping (GestureKitApplicationReview) async -> Bool,
         finished: @escaping (GestureKitApplicationReview) async -> Void, close: @escaping () -> Void,
         unknownWriteRequest: @escaping () -> UUID? = { nil }, chooseApplication: @escaping () -> SettingsApplication? = { nil }) {
        self.context = context; self.error = error; self.prepare = prepare
        self.save = save; self.finished = finished; self.close = close
        self.unknownWriteRequest = unknownWriteRequest
        self.chooseApplication = chooseApplication
        _choices = State(initialValue: context.choices)
        _showsLocalPaths = State(initialValue: localPathsInitiallyExpanded)
    }
    var body: some View {
        VStack(spacing: 0) {
            SpiraContextHeader {
                if let source = context.nativeSource {
                    Text(verbatim: source.displayTitle)
                    Image(systemName: "chevron.right").accessibilityHidden(true)
                }
                Text(verbatim: context.definition.displayTitle)
            }
            SpiraFlowHost(path: $path, cancel: close) {
                selection.spiraFlowPage(L10n.Settings.appConfigurationSelection, showsBack: false, showsCancellation: false)
            } destination: { _ in
                if let review { confirmation(review).spiraFlowPage(L10n.Settings.presetReview, showsCancellation: false) }
            }.disabled(submission.isSaving)
        }.frame(width: 600, height: 720).background(SpiraColors.canvas)
        .interactiveDismissDisabled(submission.isSaving)
        .onAppear { submission.enter() }.onDisappear { submission.leave() }
        .onChange(of: path) { _, next in
            submission.enter()
            if next.isEmpty { review = nil }
        }
    }
    private var destinations: [ConfigurationDestination] {
        var values: [ConfigurationDestination] = context.definition.scope == .universal ? [.global] : []
        values += context.previous.profiles.compactMap { profile in
            guard let id = profile.bundleIdentifier, context.definition.scope.allows(destination: id) else { return nil }
            return .application(id)
        }
        if let ids = context.definition.scope.bundleIdentifiers {
            for id in ids.sorted() where !values.contains(.application(id)) { values.append(.application(id)) }
        }
        if !values.contains(choices.destination) { values.append(choices.destination) }
        return values.filter { PackageConfigurationPlanner.allows(context.definition, destination: $0, definitions: context.definitions) }
    }
    private func destinationTitle(_ destination: ConfigurationDestination) -> String {
        guard let id = destination.bundleIdentifier else { return String(localized: L10n.Settings.globalScope) }
        if let chosenApplication, chosenApplication.bundleIdentifier == id { return chosenApplication.name }
        return apps.name(id) ?? id
    }
    private var selectedProfile: AppProfile? { context.previous.profiles.first { choices.destination.matches($0) } }
    private var selection: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            if destinations.count > 1 || context.definition.scope == .universal {
                                Picker(selection: $choices.destination) {
                                    ForEach(destinations, id: \.self) { destination in
                                        Text(verbatim: destinationTitle(destination)).tag(destination)
                                    }
                                } label: { Text(L10n.Settings.applyDestination) }
                                .onChange(of: choices.destination) { _, destination in
                                    choices = PackageConfigurationPlanner.defaults(for: context.definition, in: context.previous, destination: destination)
                                }
                                if context.definition.scope == .universal {
                                    Button(L10n.Settings.addApplication) {
                                        if let application = chooseApplication(), PackageConfigurationPlanner.allows(context.definition, destination: .application(application.bundleIdentifier), definitions: context.definitions) {
                                            chosenApplication = application
                                            choices.destination = .application(application.bundleIdentifier)
                                        }
                                    }.controlSize(.small)
                                }
                            } else {
                                Text(L10n.Settings.applyDestination).foregroundStyle(SpiraColors.contentSecondary)
                                Text(verbatim: destinationTitle(choices.destination)).fontWeight(.medium)
                            }
                        }
                        if selectedProfile == nil && choices.destination != .global {
                            Text(L10n.Settings.presetNewProfile).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                        }
                    }
                    SpiraSettingsSection(footer: L10n.Settings.presetPreserveHelp) {
                        ForEach(context.definition.edges, id: \.region) { edge in
                            Toggle(isOn: Binding(get: { choices.edges.contains(edge.region) }, set: { selected in
                                if selected { choices.edges.insert(edge.region) } else { choices.edges.remove(edge.region) }
                            })) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(edge.region.title).font(.callout.weight(.medium))
                                    if let definition = context.definitions.first(where: { $0.reference == edge.gesture }) {
                                        SpiraTemplateText(definition: definition).font(.callout).foregroundStyle(SpiraColors.contentSecondary)
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }.toggleStyle(.checkbox).padding(.vertical, 8)
                        }
                        if !context.definition.dialActions.isEmpty {
                            Toggle(isOn: $choices.dial) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(L10n.Settings.dial).font(.callout.weight(.medium))
                                    ForEach(context.definition.dialActions) { action in
                                        SpiraNameText(action).font(.callout).foregroundStyle(SpiraColors.contentSecondary)
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }.toggleStyle(.checkbox).padding(.vertical, 8)
                        }
                    }
                    if selectedPartsAreDisabled {
                        Text(L10n.Settings.presetDisabledHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                    }
                    if let package = context.externalPackage, !context.previous.sourcePackages.contains(package) {
                        Text(L10n.System.externalAuthorPackage).font(.headline)
                        Text(verbatim: package.manifest.localizedTitle(locale: LocalizationContext.locale.identifier) + " · " + package.manifest.author + " · " + package.manifest.version)
                        if let old = context.previous.sourcePackages.first(where: { $0.manifest.id == package.manifest.id }),
                           old.manifest.version != package.manifest.version {
                            Text(verbatim: old.manifest.version + " → " + package.manifest.version).font(.caption)
                        }
                        Text(L10n.Settings.packageSourceReviewHelp).font(.callout)
                        Text(verbatim: package.manifest.license).font(.caption)
                        Text(L10n.System.authorPackageRequirements(package.manifest.minimumHostVersion)).font(.caption)
                    }
                    if !context.localPaths.isEmpty {
                        DisclosureGroup(isExpanded: $showsLocalPaths) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(L10n.Settings.localCommandPathsHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                                ForEach(context.localPaths, id: \.self) { original in
                                    Text(verbatim: original).font(.caption.monospaced()).textSelection(.enabled)
                                    TextField(L10n.Settings.localCommandPaths, text: Binding(get: { localPaths[original] ?? original }, set: { localPaths[original] = $0 }))
                                        .textFieldStyle(.roundedBorder)
                                }
                            }.padding(.top, 8)
                        } label: { Text(L10n.Settings.localCommandPaths).font(.headline) }
                    }
                }.padding(24)
            }
            if review == nil, let error { Text(verbatim: error).font(.caption).foregroundStyle(SpiraColors.warningContent) }
            SpiraActionBar(isBusy: false) {
                Button(L10n.Common.cancel, action: close).keyboardShortcut(.cancelAction)
                Button(choices.edges.isEmpty && !choices.dial && !hasSourceChange ? L10n.Settings.presetNoChanges : L10n.Settings.presetReview) {
                    Task { @MainActor in
                        guard let value = await prepare(choices, localPaths) else { return }
                        review = value; path.append(true)
                    }
                }.keyboardShortcut(.defaultAction).disabled(choices.edges.isEmpty && !choices.dial && !hasSourceChange)
            }
        }
    }
    private func confirmation(_ value: GestureKitApplicationReview) -> some View {
        SpiraReviewSurface(isBusy: submission.isSaving,
            error: submission.rejected ? (error.map { Text(verbatim: $0) } ?? Text(L10n.Settings.rejectedChange)) : nil,
            cancel: close) {
            Text(verbatim: destinationTitle(value.choices.destination)).font(.headline)
            if value.candidate == context.previous { Text(L10n.Settings.presetNoChanges) }
            else if value.choices.edges.isEmpty && !value.choices.dial { Text(L10n.Settings.packageSaveSource) }
            else {
                ForEach(context.definition.edges.filter { value.choices.edges.contains($0.region) }, id: \.region) { edge in
                    let target = value.choices.destination.bundleIdentifier.map(ConfigurationInspectionTarget.application) ?? .global
                    GestureApplicationChangeSection(prepared: value.review.prepared, target: target,
                        region: edge.region, definitions: context.definitions)
                }
                if value.choices.dial {
                    let target = value.choices.destination.inspectionTarget
                    GestureApplicationChangeSection(prepared: value.review.prepared, target: target,
                        region: .center, definitions: context.definitions)
                }
            }
            Text(L10n.Settings.presetPreserveHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            if let package = context.externalPackage, !context.previous.sourcePackages.contains(package) {
                Text(verbatim: package.manifest.localizedTitle(locale: LocalizationContext.locale.identifier) + " · " + package.manifest.version)
                if let old = context.previous.sourcePackages.first(where: { $0.manifest.id == package.manifest.id }),
                   old.manifest.version != package.manifest.version {
                    Text(verbatim: old.manifest.version + " → " + package.manifest.version).font(.caption)
                }
                Text(L10n.Settings.packageSourceReviewHelp).font(.caption)
            }
        } confirmation: {
            Button(value.choices.edges.isEmpty && !value.choices.dial ? L10n.Settings.packageSaveSource : L10n.Settings.confirmConfigurationApply) {
                submission.submit(apply: { await save(value) }, finished: { await finished(value) }, unknown: unknownWriteRequest)
            }.keyboardShortcut(.defaultAction).disabled(value.candidate == context.previous)
        }
    }
    private var hasSourceChange: Bool {
        context.externalPackage.map { !context.previous.sourcePackages.contains($0) } ?? false
    }
    private var selectedPartsAreDisabled: Bool {
        guard let profile = selectedProfile else { return false }
        return !profile.isEnabled || context.previous.effectiveGestures(for: profile).contains {
            choices.edges.contains($0.startRegion) && !$0.isEnabled
        } || (choices.dial && !context.previous.dialPreview(for: profile).isEnabled)
    }

}
#if DEBUG
extension GestureKitUseView {
    func previewChoices(_ value: PackageConfigurationChoices) -> Self {
        var view = self; view._choices = State(initialValue: value); return view
    }
    func previewSubmission(_ lifecycle: SettingsSubmissionLifecycle) -> Self {
        var view = self; view._submission = State(initialValue: lifecycle); return view
    }
    func previewReview(_ value: GestureKitApplicationReview) -> Self {
        var view = self; view._review = State(initialValue: value)
        view._path = State(initialValue: [true]); return view
    }
}
#Preview("Window package · review") {
    let package = SettingsAuthorCanvasFixtures.windowPackage()
    let unit = try! NativeContentPackage.imported(package, locale: LocalizationContext.locale.identifier)
    let context = GestureKitApplicationContext(definition: unit.application(for: unit.configurations[0]), previous: .demo,
        definitions: unit.gestures, externalPackage: package)
    GestureKitUseView(context: context, error: nil, localPathsInitiallyExpanded: false,
        prepare: { _, _ in nil }, save: { _ in false }, finished: { _ in }, close: {})
}
#Preview("App preset · composition") {
    let package = SettingsAuthorCanvasFixtures.windowPackage()
    let unit = try! NativeContentPackage.imported(package, locale: LocalizationContext.locale.identifier)
    let context = GestureKitApplicationContext(definition: unit.application(for: unit.configurations[0]), previous: .demo, definitions: unit.gestures, externalPackage: package)
    GestureKitUseView(context: context, error: nil, prepare: { _, _ in nil }, save: { _ in false }, finished: { _ in }, close: {})
}
#endif
