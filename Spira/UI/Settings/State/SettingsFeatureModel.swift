import Observation
import SwiftUI
import SpiraExtensionKit

/// Configuration changes persist before publication. Selection is independent UI state.
@MainActor @Observable
final class SettingsFeatureModel {
    private let dependencies: SettingsDependencies
    var editorDependencies: ActionEditorDependencies { dependencies.editor }
    var observationDependencies: SettingsObservationDependencies { dependencies.observation }
    /// Review and confirmation can revalidate against the current catalog inputs.
    func contentCatalog() throws -> NativeContentCatalog {
        try dependencies.contentCatalog(configuration, LocalizationContext.locale.identifier, dependencies.authorHostVersion)
    }
    var configuration: SpiraConfiguration { document.configuration }
    var loadError: String? { document.loadError }
    private struct CatalogInputs: Equatable {
        let sources: [PackageSourceEntry]
        let locale: String
        let hostVersion: String
    }
    @ObservationIgnored private var lastCatalogInputs: CatalogInputs?
    private(set) var libraryCatalog = NativeContentCatalog.empty
    var packageUnits: [NativeContentPackage] { libraryCatalog.packages }
    var configurations: [PackageConfigurationDefinition] { libraryCatalog.configurations }
    var templateDefinitions: [GestureSourceDefinition] { libraryCatalog.gestures }
    var localPackageOffers: [NativePackageOffer] { libraryCatalog.offers }
    var builtInPackageUpdates: [NativePackageOffer] { builtInUpdates(in: libraryCatalog) }
    var canReviewPackageUpdates: Bool { canSubmitSettingsChange }
    private(set) var hiddenGestureTemplates: Set<String> = []
    private(set) var isSavingTemplateVisibility = false
    var visibleTemplateDefinitions: [GestureSourceDefinition] {
        templateDefinitions.filter { isTemplateVisible($0.reference) }
    }
    func isTemplateVisible(_ reference: GestureSourceReference) -> Bool {
        !hiddenGestureTemplates.contains(reference.visibilityID)
    }
    func setTemplatesVisible(_ visible: Bool, references: [GestureSourceReference]) async {
        guard !isSavingTemplateVisibility else { return }
        isSavingTemplateVisibility = true
        defer { isSavingTemplateVisibility = false }
        var next = hiddenGestureTemplates
        for reference in references {
            if visible { next.remove(reference.visibilityID) } else { next.insert(reference.visibilityID) }
        }
        do {
            try await dependencies.saveHiddenGestureTemplates(next)
            hiddenGestureTemplates = next
        } catch { message = error.localizedDescription }
    }
    private let navigation = SettingsNavigationState()
    private let document: SettingsDocumentModel
    private var pendingLibraryPackage: ExtensionPackage?
    typealias GestureSelection = SettingsNavigationState.GestureSelection
    typealias Section = SettingsNavigationState.Section
    typealias NavigationIntent = SettingsNavigationState.Intent
    var selectedProfileID: String { navigation.selectedProfileID }
    var section: Section { navigation.section }
    var primaryPage: SettingsNavigationState.Primary { navigation.primary }
    var detailPage: SettingsNavigationState.Detail { navigation.detail }
    var librarySelection: TemplateLibraryItem? { navigation.librarySelection }
    var templateCenterSection: TemplateCenterSection {
        get { navigation.templateCenterSection }
        set { navigation.templateCenterSection = newValue }
    }
    var templateCenterQuery: String {
        get { navigation.templateCenterQuery }
        set { navigation.templateCenterQuery = newValue }
    }
    var templateCenterPath: [TemplateCenterRoute] {
        get { navigation.templateCenterPath }
        set { navigation.templateCenterPath = newValue }
    }
    var gestureSelection: GestureSelection? { navigation.gestureSelection }
    var dialPreviewLifetime: FeedbackPreviewLifetime { navigation.dialPreviewLifetime }
    var previewStage: GestureStageSelection? { navigation.previewStage }
    var previewStageToken: UUID? { navigation.previewStageToken }
    var previewDialActionID: String? { navigation.previewDialActionID }
    var previewDialActionToken: UUID? { navigation.previewDialActionToken }
    private(set) var presentedSheet: PresentedSheet?
    private(set) var message: String? { get { document.message } set { document.message = newValue } }
    var isSaving: Bool { document.isSaving }
    var unknownWriteRequestID: UUID? { document.unknownRequestID }
    func reviewLatestSettings() async {
        guard await document.reviewLatest() else { return }
        presentedSheet = nil
        reloadContentCatalog(); navigation.reconcile(configuration)
        let package = pendingLibraryPackage
        pendingLibraryPackage = nil
        if let package, message == nil, Self.containsBundledPackage(package, in: configuration) {
            await viewAuthorPackage(package.manifest.id)
        }
    }

    enum PresentedSheet: Identifiable {
        case operationUse(PackageOperationUseContext), authorSource(AuthorSourceReview), composition(ActionComposition), templateUse(GestureApplicationContext), appPresetUse(GestureKitApplicationContext)
        case standaloneDialUse(StandaloneDialApplication)
        case builtInPackageUpdates(BuiltInPackageUpdateReview)
        var id: String {
            switch self {
            case .operationUse(let context): "operation-use-" + context.id.uuidString
            case .authorSource(let context): "author-source-" + context.id.uuidString
            case .builtInPackageUpdates(let context): "package-updates-" + context.id.uuidString
            case .composition(let context): "composition-" + context.id.uuidString
            case .templateUse(let context): "template-use-" + context.id.uuidString
            case .standaloneDialUse(let context): "dial-template-use-" + context.definition.id
            case .appPresetUse(let context): "app-preset-use-" + context.id.uuidString
            }
        }
    }
    var profile: AppProfile { configuration.profiles.first { $0.id == selectedProfileID } ?? configuration.defaultProfile }
    var gestures: [GestureBinding] {
        configuration.effectiveGestures(for: profile)
    }
    var selectedGesture: GestureBinding? {
        guard case .edge(let region) = gestureSelection else { return nil }
        return gestures.first { $0.startRegion == region }
    }
    var selectedGestureID: String? { selectedGesture?.id }
    var showsGestureInspector: Bool {
        guard section == .gestures || section == .dial else { return false }
        return gestureSelection == .dial || selectedGesture != nil
    }
    var editorActions: [SpiraAction] { configuration.actions }
    var dialConfiguration: DialConfiguration { configuration.dialConfiguration(for: profile) }
    var dialActions: [SpiraAction] { configuration.dialPreview(for: profile).actions }

    init(dependencies: SettingsDependencies) {
        self.dependencies = dependencies
        hiddenGestureTemplates = dependencies.loadHiddenGestureTemplates()
        document = SettingsDocumentModel(persistence: dependencies.persistence)
        reloadContentCatalog()
    }
    private func reloadContentCatalog() {
        let inputs = CatalogInputs(sources: configuration.sourceEntries, locale: LocalizationContext.locale.identifier,
                                   hostVersion: dependencies.authorHostVersion)
        guard inputs != lastCatalogInputs else { return }
        lastCatalogInputs = inputs
        do {
            let previousUnit = packageUnit(containing: librarySelection)
            let next = try dependencies.contentCatalog(configuration, inputs.locale, inputs.hostVersion)
            if next != libraryCatalog {
                libraryCatalog = next
                if let previousUnit {
                    navigation.selectTemplateLibraryItem(next.packages.contains { $0.id == previousUnit.id } ? .package(previousUnit.id) : nil)
                }
            }
            if case .package(let id) = librarySelection, !packageUnits.contains(where: { $0.id == id }) {
                navigation.selectTemplateLibraryItem(nil)
            }
        } catch { message = error.localizedDescription }
    }
    func recoverConfiguration(_ action: ConfigurationRecoveryAction) async {
        _ = await document.recoverConfiguration(action)
        reloadContentCatalog()
        navigation.reconcile(configuration)
    }

    func refresh() {
        if !isSavingTemplateVisibility { hiddenGestureTemplates = dependencies.loadHiddenGestureTemplates() }
        receiveExternalConfiguration(dependencies.load(), loadError: dependencies.loadError())
    }
    func receiveExternalConfiguration(_ next: SpiraConfiguration, loadError: String? = nil) {
        if next != configuration || loadError != self.loadError {
            document.receive(next, loadError: loadError)
            navigation.reconcile(configuration)
        }
        reloadContentCatalog()
    }
    @discardableResult private func perform(_ operations: [GestureConfigurationCommand]) async -> Bool {
        let accepted = await document.perform(operations)
        if accepted { reloadContentCatalog(); navigation.reconcile(configuration) }
        return accepted
    }
    func gestureEditorCommands(for binding: GestureBinding, profileID: String) -> GestureEditorCommands {
        .init(onSourceChange: { await self.confirmGestureSourceChange($0, profileID: profileID) },
            onEditAction: { self.editAction($0, profileID: profileID) },
            onBindSlot: { await self.bindTemplateSlot($0, to: $1, in: binding, profileID: profileID) },
            onComposeAction: { self.composeAction($0, profileID: profileID, region: $1) }, onComposeTap: { self.composeTap($0, profileID: profileID) },
            onProfileMode: { value in Task { await self.setGestureMode(value, for: binding.startRegion, profileID: profileID) } })
    }
    func inherited(_ binding: GestureBinding) -> Bool {
        !profile.isDefault && profile.gestureMode(for: binding.startRegion) == .inherit
    }
    func requestNavigation(_ intent: NavigationIntent) async {
        let previousProfile = selectedProfileID
        navigation.navigate(intent, configuration: configuration)
        if previousProfile != selectedProfileID { presentedSheet = nil }
    }
    func addAction(profileID: String) { composeAction(.dial(nil), profileID: profileID) }
    @discardableResult func addBuiltInPackage(_ offer: NativePackageOffer, previous: SpiraConfiguration) async -> Bool {
        guard canSubmitSettingsChange else { return false }
        do {
            guard configuration == previous, offer.state == .available,
                  try contentCatalog().offers.contains(offer) else { throw ConfigurationOperationError.stalePreview }
            try checkAuthorHost(offer.package)
            let accepted = await document.perform([.storeOffer(offer.id)], previous: previous, matches: {
                Self.containsBundledPackage(offer.package, in: $0)
            })
            if accepted {
                reloadContentCatalog(); navigation.reconcile(configuration)
                await viewAuthorPackage(offer.id)
            } else if unknownWriteRequestID != nil {
                pendingLibraryPackage = offer.package
            } else {
                await refreshConfigurationState()
            }
            return accepted
        } catch {
            message = error.localizedDescription
            await refreshConfigurationState()
            return false
        }
    }

    private static func containsBundledPackage(_ package: ExtensionPackage, in configuration: SpiraConfiguration) -> Bool {
        configuration.sourceEntries.contains { $0.acquisition == .appResource && $0.package == package }
    }

    private var canSubmitSettingsChange: Bool {
        settingsWritesAvailable && presentedSheet == nil
    }

    private var settingsWritesAvailable: Bool {
        !isSaving && unknownWriteRequestID == nil && loadError == nil
    }

    private func refreshConfigurationState() async {
        let previous = configuration
        if let read = dependencies.configurationAccess.read,
           let latest = try? await read(), configuration == previous {
            receiveExternalConfiguration(latest, loadError: dependencies.loadError())
        }
        reloadContentCatalog()
    }

    private func builtInUpdates(in catalog: NativeContentCatalog) -> [NativePackageOffer] {
        let installed = Set(configuration.sourceEntries.filter { $0.acquisition == .appResource }.map { $0.package.manifest.id })
        return catalog.offers.filter { $0.state == .updateAvailable && installed.contains($0.id) }
    }

    func reviewBuiltInPackageUpdates(_ offers: [NativePackageOffer]) async {
        guard canSubmitSettingsChange, !offers.isEmpty else { return }
        let previous = configuration
        do {
            guard try builtInUpdates(in: contentCatalog()) == offers else { throw ConfigurationOperationError.stalePreview }
            let prepared = try await document.prepare(offers.map { .storeOffer($0.id) }, previous: previous)
            guard canSubmitSettingsChange, configuration == previous,
                  offers.allSatisfy({ Self.containsBundledPackage($0.package, in: prepared.prepared.candidate) }) else {
                throw ConfigurationOperationError.stalePreview
            }
            message = nil
            presentedSheet = .builtInPackageUpdates(.init(offers: offers, review: prepared))
        } catch {
            message = error.localizedDescription
            await refreshConfigurationState()
        }
    }

    @discardableResult func confirmBuiltInPackageUpdates(_ context: BuiltInPackageUpdateReview) async -> Bool {
        guard settingsWritesAvailable, case .builtInPackageUpdates(let active) = presentedSheet, active.id == context.id else { return false }
        do {
            guard configuration == context.previous,
                  try builtInUpdates(in: contentCatalog()) == context.offers else { throw ConfigurationOperationError.stalePreview }
        } catch {
            message = error.localizedDescription
            presentedSheet = nil
            await refreshConfigurationState()
            return false
        }
        let accepted = await document.confirm(context.review, matches: { configuration in
            context.offers.allSatisfy { Self.containsBundledPackage($0.package, in: configuration) }
        })
        if accepted {
            reloadContentCatalog()
            navigation.reconcile(configuration)
            presentedSheet = nil
        } else if unknownWriteRequestID == nil {
            await refreshConfigurationState()
            if configuration != context.previous, case .builtInPackageUpdates(let current) = presentedSheet, current.id == context.id {
                presentedSheet = nil
            }
        }
        return accepted
    }

    /// Recheck the current offer before entering the shared source review transaction.
    func reviewLocalPackage(_ package: ExtensionPackage) async {
        do {
            guard let offer = try contentCatalog().offers.first(where: { $0.id == package.manifest.id }),
                  offer.package == package, offer.state.canReview else { throw ConfigurationOperationError.stalePreview }
            try await presentAuthorPackage(package, offerID: offer.id)
        } catch { message = error.localizedDescription }
    }

    func importAuthorPackage() async { await openAuthorPackage(replacing: nil) }
    func updateAuthorPackage(_ id: String) async { await openAuthorPackage(replacing: id) }
    private func openAuthorPackage(replacing id: String?) async {
        guard !isSaving, loadError == nil else { message = loadError; return }
        do {
            guard let package = try dependencies.openAuthorPackage() else { return }
            guard id == nil || package.manifest.id == id else { throw ConfigurationOperationError.invalidFormat }
            try await presentAuthorPackage(package)
        } catch { message = error.localizedDescription }
    }

    /// External handoff enters the same source review without replacing an active draft.
    func reviewAuthorPackage(_ package: ExtensionPackage) async throws {
        guard !isSaving, loadError == nil, presentedSheet == nil else {
            throw ConfigurationError.invalid(loadError ?? String(localized: L10n.System.authorImportBusy))
        }
        try await presentAuthorPackage(package)
    }
    private func presentAuthorPackage(_ package: ExtensionPackage, offerID: String? = nil) async throws {
        try checkAuthorHost(package)
        let previous = configuration
        let review = try await document.prepare([offerID.map(GestureConfigurationCommand.storeOffer) ?? .storePackage(package)], previous: previous)
        guard configuration == previous, presentedSheet == nil else { throw ConfigurationOperationError.stalePreview }
        message = nil
        presentedSheet = .authorSource(try .init(package: package, review: review))
    }

    @discardableResult func confirmAuthorSource(_ review: AuthorSourceReview) async -> Bool {
        guard case .authorSource(let active) = presentedSheet, active.id == review.id,
              active.package == review.package, configuration == review.previous,
              dependencies.load() == review.previous else {
            message = String(localized: L10n.Settings.settingsChanged); return false
        }
        do {
            try checkAuthorHost(review.package)
            guard await document.confirm(review.review) else { return false }
            reloadContentCatalog(); navigation.reconcile(configuration)
            presentedSheet = nil
            await viewAuthorPackage(review.package.manifest.id)
            return true
        } catch { message = error.localizedDescription; return false }
    }

    func beginTemplateUse(_ item: TemplateLibraryItem) {
        guard !isSaving else { return }
        let source = packageUnit(containing: item)
        if let source, !admitPackage(source) { return }
        if case .kit(let id) = item {
            guard let definition = configurations.first(where: { $0.id == id }) else { return }
            message = nil
            presentedSheet = .appPresetUse(.init(definition: definition, previous: configuration, definitions: templateDefinitions,
                externalPackage: source?.source == .imported ? source?.package : nil))
            return
        }
        let context = GestureApplicationContext(item: item, previous: configuration, definitions: templateDefinitions, nativeSource: source)
        guard let definition = context.definition else { return }
        message = nil
        if let source, let dial = StandaloneDialApplication(package: source, definition: definition, previous: configuration) {
            presentedSheet = .standaloneDialUse(dial)
        } else {
            presentedSheet = .templateUse(context)
        }
    }

    private func isPresentingStandaloneDial(_ context: StandaloneDialApplication) -> Bool {
        if case .standaloneDialUse(let active) = presentedSheet { return active == context }
        return false
    }

    private func canSubmitStandaloneDial(_ context: StandaloneDialApplication) -> Bool {
        settingsWritesAvailable && (presentedSheet == nil || isPresentingStandaloneDial(context))
    }

    func submitStandaloneDial(_ context: StandaloneDialApplication) async {
        guard isPresentingStandaloneDial(context) else { return }
        message = nil
        let accepted: Bool
        if context.replacesStoredDial {
            guard let review = await prepareStandaloneDialReplacement(context),
                  isPresentingStandaloneDial(context) else { return }
            accepted = await confirmStandaloneDialReplacement(review, context: context)
        } else {
            accepted = await applyStandaloneDial(context)
        }
        if accepted, isPresentingStandaloneDial(context) { dismissSheet() }
    }

    private func validateStandaloneDial(_ context: StandaloneDialApplication) throws {
        guard configuration == context.previous,
              let package = try contentCatalog().packages.first(where: { $0.pin == context.definition.reference.source }),
              StandaloneDialApplication(package: package, definition: context.definition, previous: configuration) == context
        else { throw ConfigurationOperationError.stalePreview }
        try checkAuthorHost(package.package)
    }

    @discardableResult func applyStandaloneDial(_ context: StandaloneDialApplication) async -> Bool {
        guard canSubmitStandaloneDial(context), !context.replacesStoredDial else { return false }
        do { try validateStandaloneDial(context) }
        catch {
            message = error.localizedDescription
            await refreshConfigurationState()
            return false
        }
        guard checkLocalCommands(context.actions.filter { $0.type == .localCommand }.map(\.configuration)) else { return false }
        let accepted = await document.perform(context.applicationCommands(), previous: context.previous, matches: context.matchesSavedDial)
        if accepted { navigation.reconcile(configuration) }
        else if unknownWriteRequestID == nil { await refreshConfigurationState() }
        return accepted
    }

    func prepareStandaloneDialReplacement(_ context: StandaloneDialApplication) async -> ConfigurationReview? {
        guard canSubmitStandaloneDial(context), context.replacesStoredDial else { return nil }
        message = nil
        do {
            try validateStandaloneDial(context)
            let review = try await document.prepare(context.applicationCommands(), previous: context.previous)
            try validateStandaloneDial(context)
            guard checkLocalCommands(newLocalCommands(in: review.prepared.candidate, comparedTo: context.previous)) else { return nil }
            return review
        } catch {
            message = error.localizedDescription
            await refreshConfigurationState()
            return nil
        }
    }

    @discardableResult func confirmStandaloneDialReplacement(_ review: ConfigurationReview, context: StandaloneDialApplication) async -> Bool {
        guard canSubmitStandaloneDial(context), context.replacesStoredDial else { return false }
        do {
            try validateStandaloneDial(context)
            guard review.prepared.previous == context.previous, context.matchesSavedDial(in: review.prepared.candidate) else {
                throw ConfigurationOperationError.stalePreview
            }
        } catch {
            message = error.localizedDescription
            await refreshConfigurationState()
            return false
        }
        guard checkLocalCommands(newLocalCommands(in: review.prepared.candidate, comparedTo: context.previous)) else { return false }
        let accepted = await document.confirm(review, matches: context.matchesSavedDial)
        if accepted { navigation.reconcile(configuration) }
        else if unknownWriteRequestID == nil { await refreshConfigurationState() }
        return accepted
    }

    func reviewTemplateUse(_ context: GestureApplicationContext, destination: ConfigurationDestination, region: GestureStartRegion) async -> TemplateApplicationReview? {
        guard case .templateUse(let active) = presentedSheet, active.id == context.id,
              let definition = context.definition, definition.allows(destination),
              definition.isDial ? region == .center : context.targets(in: destination).contains(where: { $0.startRegion == region }),
              case .template(let reference) = context.item else { return nil }
        let binding = context.targets(in: destination).first { $0.startRegion == region }
        message = nil
        do {
            let operations: [GestureConfigurationCommand] = [.applyGesture(reference: reference, destination: destination, placement: definition.isDial ? .dial : .edge(region))]
            let review = try await document.prepare(operations, previous: context.previous)
            guard case .templateUse(let active) = presentedSheet, active.id == context.id else { return nil }
            let candidate = review.prepared.candidate
            guard checkLocalCommands(newLocalCommands(in: candidate, comparedTo: context.previous)),
                  let profile = candidate.profiles.first(where: { destination.matches($0) }) else { return nil }
            let after = candidate.effectiveGestures(for: profile).first { $0.startRegion == region }
            return .init(contextID: context.id, destination: destination, profileID: profile.id,
                before: binding, after: after, candidate: candidate, review: review)
        } catch {
            if case .templateUse(let active) = presentedSheet, active.id == context.id { message = error.localizedDescription }
            return nil
        }
    }
    func refreshTemplateUse(_ context: GestureApplicationContext) async {
        guard !isSaving, unknownWriteRequestID == nil, let reference = context.definition?.reference else { return }
        do {
            if let read = dependencies.configurationAccess.read {
                let latest = try await read()
                receiveExternalConfiguration(latest, loadError: dependencies.loadError())
            } else {
                refresh()
            }
            guard case .templateUse(let active) = presentedSheet, active.id == context.id else { return }
            guard loadError == nil else { message = loadError; return }
            guard let latest = templateDefinitions.first(where: {
                $0.reference.source.packageID == reference.source.packageID && $0.reference.gestureID == reference.gestureID
            }) else {
                presentedSheet = nil
                message = String(localized: L10n.Settings.templateUnavailableHelp)
                return
            }
            beginTemplateUse(.template(latest.reference))
        } catch {
            if case .templateUse(let active) = presentedSheet, active.id == context.id { message = error.localizedDescription }
        }
    }
    @discardableResult func confirmTemplateUse(_ review: TemplateApplicationReview, context: GestureApplicationContext) async -> Bool {
        guard case .templateUse(let active) = presentedSheet, active.id == context.id,
              review.contextID == context.id, configuration == context.previous, templateDefinitions == context.definitions,
              let catalog = try? contentCatalog(), catalog.gestures == context.definitions else {
            message = String(localized: L10n.Settings.settingsChanged); return false
        }
        if let source = context.nativeSource {
            guard active.nativeSource == source,
                  catalog.packages.first(where: { $0.id == source.id }) == source else {
                message = String(localized: L10n.Settings.settingsChanged); return false
            }
            guard admitPackage(source) else { return false }
        }
        guard checkLocalCommands(newLocalCommands(in: review.candidate, comparedTo: context.previous)) else { return false }
        let accepted = await document.confirm(review.review)
        if accepted { reloadContentCatalog(); navigation.reconcile(configuration) }
        return accepted
    }
    func finishTemplateUse(_ review: TemplateApplicationReview) async {
        guard case .templateUse(let active) = presentedSheet, active.id == review.contextID else { return }
        presentedSheet = nil
        await requestNavigation(.page(.gestures))
        await requestNavigation(.profile(review.profileID))
        if let after = review.after { await requestNavigation(.gesture(after.id)) } else { await requestNavigation(.page(.dial)) }
    }
    func reviewAppPreset(_ context: GestureKitApplicationContext, choices: PackageConfigurationChoices, paths: [String: String] = [:]) async -> GestureKitApplicationReview? {
        do {
            let review = try await document.prepare([.configuration(id: context.definition.id, choices: choices, paths: paths)], previous: context.previous)
            let candidate = review.prepared.candidate
            guard checkLocalCommands(context.newLocalCommands(in: candidate)) else { return nil }
            message = nil
            return .init(paths: paths, contextID: context.id, choices: choices, candidate: candidate, review: review)
        } catch { message = error.localizedDescription; return nil }
    }
    @discardableResult func confirmAppPreset(_ review: GestureKitApplicationReview, context: GestureKitApplicationContext) async -> Bool {
        guard case .appPresetUse(let active) = presentedSheet, active.id == context.id,
              review.contextID == context.id, configuration == context.previous, dependencies.load() == context.previous,
              let catalog = try? contentCatalog() else {
            message = String(localized: L10n.Settings.settingsChanged); return false
        }
        if let package = context.externalPackage {
            // Review owns an immutable, fully loaded source. Removing/changing the file cannot mutate it.
            guard active.externalPackage == package, ExtensionPackageValidator.validate(package).isEmpty else { return false }
        } else if let source = context.nativeSource {
            guard active.nativeSource == source,
                  catalog.packages.first(where: { $0.id == source.id }) == source else {
                message = String(localized: L10n.Settings.settingsChanged); return false
            }
        } else {
            guard templateDefinitions == context.definitions,
                  configurations.first(where: { $0.id == context.definition.id }) == context.definition,
                  catalog.configurations.first(where: { $0.id == context.definition.id }) == context.definition,
                  catalog.gestures == context.definitions else {
                message = String(localized: L10n.Settings.settingsChanged); return false
            }
        }
        guard checkLocalCommands(context.newLocalCommands(in: review.candidate)) else { return false }
        let accepted = await document.confirm(review.review)
        if accepted { reloadContentCatalog(); navigation.reconcile(configuration) }
        return accepted
    }
    private func newLocalCommands(in next: SpiraConfiguration, comparedTo previous: SpiraConfiguration) -> [ActionConfiguration] {
        let ids = Set(previous.actions.map(\.id))
        return next.actions.filter { !ids.contains($0.id) && $0.type == .localCommand }.map(\.configuration)
    }
    func localPathsInitiallyExpanded(for context: GestureKitApplicationContext) -> Bool {
        let systemDirectories: Set<String> = ["/bin", "/sbin", "/usr/bin", "/usr/sbin"]
        let hasCustomPaths = context.localPaths.contains {
            !systemDirectories.contains(URL(fileURLWithPath: $0).standardizedFileURL.deletingLastPathComponent().path)
        }
        return hasCustomPaths || !dependencies.missingLocalCommandPaths(context.localCommands).isEmpty
    }
    private func checkLocalCommands(_ commands: [ActionConfiguration]) -> Bool {
        let missing = dependencies.missingLocalCommandPaths(commands)
        guard missing.isEmpty else {
            message = String(localized: L10n.Settings.localDependenciesMissing) + "\n" + Array(Set(missing)).sorted().joined(separator: "\n")
            return false
        }
        return true
    }
    func finishAppPreset(_ review: GestureKitApplicationReview) async {
        guard case .appPresetUse(let active) = presentedSheet, active.id == review.contextID else { return }
        let target = active.definition
        presentedSheet = nil
        if review.choices.edges.isEmpty && !review.choices.dial, let package = active.externalPackage {
            await viewAuthorPackage(package.manifest.id)
            return
        }
        await requestNavigation(.page(.gestures))
        if let profile = configuration.profiles.first(where: { review.choices.destination.matches($0) }) {
            await requestNavigation(.profile(profile.id))
        }
    }
    private func checkAuthorHost(_ package: ExtensionPackage) throws {
        if let issue = AuthoringCompatibility.diagnostics(package, hostVersion: dependencies.authorHostVersion).first { throw issue }
    }
    private func admitPackage(_ unit: NativeContentPackage) -> Bool {
        do { try checkAuthorHost(unit.package); return true }
        catch { message = error.localizedDescription; return false }
    }
    func packageUnit(containing item: TemplateLibraryItem?) -> NativeContentPackage? {
        guard let item else { return nil }
        switch item {
        case .package(let id): return packageUnits.first { $0.id == id }
        case .template(let reference): return packageUnits.first { $0.gestures.contains { $0.reference == reference } }
        case .kit(let id): return packageUnits.first { unit in unit.configurations.contains { unit.applicationID(for: $0) == id } }
        }
    }
    func beginPackageKitUse(_ packageID: String, kitID: String) {
        guard !isSaving, loadError == nil, let unit = packageUnits.first(where: { $0.id == packageID }),
              let kit = unit.configurations.first(where: { $0.id == kitID }) else { return }
        do {
            try checkAuthorHost(unit.package)
            message = nil
            presentedSheet = .appPresetUse(.init(definition: unit.application(for: kit), previous: configuration,
                definitions: unit.gestures, externalPackage: unit.source == .imported ? unit.package : nil, nativeSource: unit))
        } catch { message = error.localizedDescription }
    }
    func viewAuthorPackage(_ id: String) async {
        await requestNavigation(.content(.package(id)))
        templateCenterSection = .packages
        templateCenterQuery = ""; templateCenterPath = []
        selectTemplateLibraryItem(.package(id))
    }
    @discardableResult func removeAuthorPackage(_ id: String, previous: SpiraConfiguration) async -> Bool {
        guard !isSaving, loadError == nil, configuration == previous, dependencies.load() == previous else {
            message = String(localized: L10n.Settings.settingsChanged); return false
        }
        return await perform([.removePackage(id: id)])
    }
    func selectTemplateLibraryItem(_ item: TemplateLibraryItem?) { navigation.selectTemplateLibraryItem(item) }
    func selectLibraryTemplate(_ reference: GestureSourceReference) { navigation.selectLibraryTemplate(reference) }
    func selectDialAction(_ id: String?) { navigation.selectDialAction(id, configuration: configuration) }
    func selectStage(_ stage: GestureStageSelection?) { navigation.selectStage(stage, configuration: configuration) }
    func dismissMessage() { guard unknownWriteRequestID == nil else { return }; message = nil }
    func dismissSheet() { guard !isSaving else { return }; presentedSheet = nil }
    func setProfileEnabled(_ enabled: Bool, profileID: String) async {
        let id = profileID
        _ = await perform([.profileEnabled(id: id, enabled: enabled)])
    }
    func setDialEnabled(_ enabled: Bool, profileID: String) async {
        _ = await perform([.dialEnabled(profileID: profileID, enabled: enabled)])
    }

    @discardableResult func updateGesture(_ binding: GestureBinding, profileID: String) async -> Bool {
        do {
            let operations = try GestureConfigurationCommand.editing(binding, profileID: profileID, in: configuration)
            return operations.isEmpty ? true : await perform(operations)
        } catch {
            message = String(localized: L10n.Settings.invalidGestureParameters)
            return false
        }
    }

    @discardableResult func setGestureMode(_ mode: ProfileGestureMode, for region: GestureStartRegion, profileID: String) async -> Bool {
        let id = profileID
        let operation: GestureConfigurationCommand
        switch mode {
        case .inherit: operation = .inherit(profileID: id, edge: region)
        case .disabled: operation = .disable(profileID: id, edge: region)
        case .custom: operation = .enable(profileID: id, edge: region)
        }
        return await perform([operation])
    }

    func composeAction(_ slot: ActionPlacement.Slot, profileID: String, region: GestureStartRegion? = nil, seed: SpiraAction? = nil) {
        guard let target = configuration.profiles.first(where: { $0.id == profileID }) else { return }
        let placement = ActionPlacement(profileID: profileID, region: region, slot: slot)
        if case .dial = slot {
            guard case .dial(let item) = slot else { return }
            guard item != nil || configuration.dialConfiguration(for: target).actionIDs.count < 5 else {
                message = String(localized: L10n.System.dialFiveLimit); return
            }
        } else {
            guard let binding = configuration.effectiveGestures(for: target).first(where: { $0.startRegion == region }) else { return }
            guard InteractionEditingCapabilities.allowsActionComposition(slot, in: binding) else { return }
        }
        let locked: Bool
        if case .template = slot { locked = true } else { locked = false }
        presentedSheet = .composition(.init(placement: placement, previous: configuration,
            action: configuration.placedAction(placement), locksProvider: locked, seed: seed))
    }
    func packageOperationChoices(for context: ActionComposition) -> [PackageOperationSelection] {
        packageUnits.flatMap { unit in
            (AuthoringCompatibility.diagnostics(unit.package, hostVersion: dependencies.authorHostVersion).isEmpty ? unit.configuredOperations : []).filter { context.placement.accepts($0.action) && (!context.locksProvider || $0.action.type == .raycastCommand) }
                .map { .init(package: unit, operationID: $0.id) }
        }
    }
    func chooseEditorPackageOperation(_ selection: PackageOperationSelection, context: ActionComposition) {
        guard !isSaving, case .composition(let active) = presentedSheet, active.id == context.id,
              configuration == context.previous,
              packageOperationChoices(for: context).contains(where: { $0.package == selection.package && $0.operationID == selection.operationID }) else { return }
        presentedSheet = .composition(.init(placement: context.placement, previous: context.previous,
            action: context.action, locksProvider: context.locksProvider, preparedBinding: context.preparedBinding,
            seed: selection.action, packageOperation: selection))
    }
    func beginPackageOperationUse(_ packageID: String, operationID: String) {
        guard !isSaving, loadError == nil,
              let unit = packageUnits.first(where: { $0.id == packageID }),
              unit.configuredOperations.contains(where: { $0.id == operationID }) else { return }
        guard admitPackage(unit) else { return }
        let selection = PackageOperationSelection(package: unit, operationID: operationID)
        if selection.action.capability == .continuous,
           configuration.profiles.allSatisfy({ selection.placements(in: configuration, profileID: $0.id).isEmpty }) {
            let recipeIDs = unit.gestures.filter { recipe in
                if case .continuous(let control) = recipe.interaction.operation { return control.actionID == operationID }
                return false
            }.map { $0.reference.gestureID }
            if recipeIDs.count == 1, let recipe = unit.gestures.first(where: { $0.reference.gestureID == recipeIDs[0] }) {
                beginTemplateUse(.template(recipe.reference)); return
            }
        }
        message = nil
        presentedSheet = .operationUse(.init(selection: selection, previous: configuration))
    }
    func choosePackageOperationPlacement(_ placement: ActionPlacement, context: PackageOperationUseContext) {
        guard case .operationUse(let active) = presentedSheet, active.id == context.id,
              context.previous == configuration,
              context.selection.placements(in: configuration, profileID: placement.profileID).contains(placement),
              packageUnits.first(where: { $0.id == context.selection.package.id }) == context.selection.package else {
            message = String(localized: L10n.Settings.settingsChanged); return
        }
        guard admitPackage(context.selection.package) else { return }
        let locked: Bool
        if case .template = placement.slot { locked = true } else { locked = false }
        presentedSheet = .composition(.init(placement: placement, previous: configuration,
            action: configuration.placedAction(placement), locksProvider: locked, seed: context.selection.action,
            packageOperation: context.selection))
    }
    /// A package operation enters the ordinary placement editor as an independent draft.
    func composePackageOperation(_ packageID: String, operationID: String,
                                 slot: ActionPlacement.Slot, region: GestureStartRegion? = nil, profileID: String) {
        do {
            guard let unit = try contentCatalog().packages.first(where: { $0.id == packageID }),
                  let operation = unit.configuredOperations.first(where: { $0.id == operationID }) else { return }
            try checkAuthorHost(unit.package)
            let placement = ActionPlacement(profileID: profileID, region: region, slot: slot)
            guard placement.accepts(operation.action) else { return }
            composeAction(slot, profileID: profileID, region: region, seed: operation.action)
            if case .composition(var context) = presentedSheet {
                context.packageOperation = .init(package: unit, operationID: operationID)
                presentedSheet = .composition(context)
            }
        } catch { message = error.localizedDescription }
    }
    func composeTap(_ prepared: GestureBinding, profileID: String) {
        guard InteractionEditingCapabilities.allowsTapComposition(prepared) else { return }
        let zone = prepared.triggerConfiguration.tapZones?.first?.id
        let placement = ActionPlacement(profileID: profileID, region: prepared.startRegion, slot: .tap(zone))
        presentedSheet = .composition(.init(placement: placement, previous: configuration, action: nil,
            locksProvider: false, preparedBinding: prepared))
    }
    @discardableResult func saveComposition(_ action: SpiraAction?, context: ActionComposition) async -> Bool {
        var expected = context.previous
        // The collection has no links to placements. Its edits cannot invalidate a placement draft.
        expected.savedActionPresets = configuration.savedActionPresets
        guard case .composition(let active) = presentedSheet, active.id == context.id,
              configuration == expected else {
            message = String(localized: L10n.Settings.localActionStale); return false
        }
        var configured = action
        if var draft = configured, let name = draft.builtInName, draft.name == name.canonicalName {
            switch (name, draft.configuration) {
            case (.actionOpenURL, .openURL(let url)):
                if let host = URL(string: url)?.host { draft.name = host }
            case (.actionKeyboardShortcut, .keyboardShortcut(let shortcut)): draft.name = shortcut.display
            case (.actionMacOSShortcut, .macOSShortcut(let name)): draft.name = name
            default: break
            }
            configured = draft
        }
        if case .needsLocalSetup? = context.action?.configuration, configured?.isConfigured == true { configured?.isEnabled = true }
        if let configured, !checkLocalCommands([configured.configuration]) { return false }
        let selection = context.packageOperation.flatMap { selection in configured?.id == context.seed?.id ? selection : nil }
        return await perform([.placeAction(action: configured, placement: context.placement, prepared: context.preparedBinding,
            package: selection?.package.package, operationID: selection?.operationID)])
    }

    @discardableResult func updateAction(_ action: SpiraAction) async -> Bool {
        await perform([.editAction(action)])
    }

    func actionReferences(_ id: String) -> [ActionReference] { configuration.actionReferences(to: id) }
    func editAction(_ id: String, profileID: String) {
        guard let target = configuration.profiles.first(where: { $0.id == profileID }) else { return }
        if configuration.dialConfiguration(for: target).actionIDs.contains(id) {
            composeAction(.dial(id), profileID: profileID); return
        }
        for binding in configuration.effectiveGestures(for: target) {
            if let connection = binding.slotBindings?.first(where: { $0.actionID == id }) {
                composeAction(.template(connection.id), profileID: profileID, region: binding.startRegion); return
            }
        }
    }
    func actionHasRaycastRequirements(_ id: String) -> Bool {
        configuration.actions.first(where: { $0.id == id })?.templateSlot != nil ||
        configuration.profiles.contains { profile in
            profile.gestureBindings.contains { binding in
                binding.slotBindings?.contains { $0.actionID == id && $0.slot.provider == "raycast" } == true
            }
        }
    }
    @discardableResult func deleteAction(_ id: String) async -> Bool {
        guard configuration.actions.contains(where: { $0.id == id }) else { return false }
        let references = actionReferences(id)
        guard references.isEmpty else {
            message = String(localized: L10n.System.sharedActionInUse(references.map { $0.displayTitle() }.joined(separator: ", ")))
            return false
        }
        return false // Canonical ownership has no detached assignment to delete.
    }
    @discardableResult private func updateDial(_ mutation: DialConfigurationMutation, profileID: String) async -> Bool {
        await perform([.dial(profileID: profileID, mutation: mutation)])
    }
    func moveDialAction(from source: IndexSet, to destination: Int, profileID: String) async {
        await updateDial(.move(source, to: destination), profileID: profileID)
    }
    @discardableResult func assignDialAction(_ id: String, profileID: String) async -> Bool {
        guard let action = configuration.actions.first(where: { $0.id == id }), action.capability == .oneShot else { return false }
        return await perform([.placeAction(action: action, placement: .init(profileID: profileID, region: nil, slot: .dial(nil)), prepared: nil, package: nil, operationID: nil)])
    }
    func removeDialAction(_ id: String, profileID: String) async {
        await updateDial(.remove(id), profileID: profileID)
    }
    func requestDialSetup(_ mutation: DialConfigurationMutation, profileID: String,
                          previous: SpiraConfiguration) async -> DialSetupResult? {
        guard canSubmitSettingsChange else { return nil }
        guard configuration == previous, let target = previous.profiles.first(where: { $0.id == profileID }) else {
            message = String(localized: L10n.Settings.settingsChanged)
            await refreshConfigurationState()
            return nil
        }
        let isRestoring: Bool
        switch mutation {
        case .restoreInheritance:
            guard !target.isDefault else { return nil }
            isRestoring = true
        case .applications, .raycast:
            isRestoring = false
        default:
            return nil
        }
        let operations: [GestureConfigurationCommand] = [.dial(profileID: profileID, mutation: mutation)]
        if !target.isDefault, target.dial != nil {
            message = nil
            do {
                let review = try await document.prepare(operations, previous: previous)
                guard configuration == previous else { throw ConfigurationOperationError.stalePreview }
                if review.prepared.candidate == previous { return .saved }
                return .review(.init(profileID: profileID, isRestoring: isRestoring, review: review))
            } catch {
                message = error.localizedDescription
                await refreshConfigurationState()
                return nil
            }
        }
        if await document.perform(operations, previous: previous) {
            navigation.reconcile(configuration)
            return .saved
        }
        if unknownWriteRequestID == nil { await refreshConfigurationState() }
        return nil
    }

    @discardableResult func confirmDialSetup(_ setup: DialSetupReview) async -> Bool {
        guard canSubmitSettingsChange,
              let profile = setup.review.prepared.candidate.profiles.first(where: { $0.id == setup.profileID }) else { return false }
        let accepted = await document.confirm(setup.review, matches: { saved in
            saved.profiles.first(where: { $0.id == profile.id })?.dialOverride == profile.dialOverride
        })
        if accepted { navigation.reconcile(configuration) }
        else if unknownWriteRequestID == nil { await refreshConfigurationState() }
        return accepted
    }

    func addRaycastAction(profileID: String) {
        composeAction(.dial(nil), profileID: profileID, seed: .init(name: BuiltInName.actionRaycastCommand.canonicalName,
            icon: "bolt.fill", configuration: .raycastCommand(""), builtInName: .actionRaycastCommand))
    }
    func setDialHapticEnabled(_ enabled: Bool, profileID: String) async {
        await updateDial(.haptic(enabled), profileID: profileID)
    }
    @discardableResult func confirmGestureSourceChange(_ draft: GestureSourceChangeDraft, profileID: String) async -> Bool {
        guard let profile = configuration.profiles.first(where: { $0.id == profileID }),
              let current = configuration.effectiveGestures(for: profile).first(where: { $0.startRegion == draft.original.startRegion }),
              draft.matches(current) else { message = String(localized: L10n.Settings.settingsChanged); return false }
        switch draft.content {
        case .template(let definition):
            guard templateDefinitions.contains(definition) else { message = String(localized: L10n.Settings.settingsChanged); return false }
            return await applyGesture(definition.reference, to: current, profileID: profileID)
        case .customCopy: return await convertToCustom(current, profileID: profileID)
        }
    }
    @discardableResult func applyGesture(_ reference: GestureSourceReference, to binding: GestureBinding, profileID: String) async -> Bool {
        if let source = packageUnit(containing: .template(reference)), !admitPackage(source) { return false }
        guard let profile = configuration.profiles.first(where: { $0.id == profileID }) else { return false }
        return await perform([.applyGesture(reference: reference, destination: .init(profile: profile), placement: .edge(binding.startRegion))])
    }

    @discardableResult func convertToCustom(_ binding: GestureBinding, profileID: String) async -> Bool {
        return await perform([.customize(profileID: profileID, edge: binding.startRegion)])
    }


    @discardableResult func saveActionPreset(_ action: SpiraAction, name: String, replacing id: String? = nil) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, action.isConfigured else { return false }
        if let id, !configuration.savedActionPresets.contains(where: { $0.id == id }) { return false }
        var copy = action; copy.templateSlot = nil
        let preset = SavedActionPreset(id: id ?? UUID().uuidString, name: trimmed, action: copy)
        return await perform([.presetSave(preset, replacing: id != nil)])
    }
    @discardableResult func renameActionPreset(_ id: String, name: String) async -> Bool {
        await perform([.presetRename(id: id, name: name)])
    }
    @discardableResult func removeActionPreset(_ id: String) async -> Bool {
        await perform([.presetRemove(id: id)])
    }


    /// Bind a template placeholder to an existing shared action without copying provider data.
    @discardableResult func bindTemplateSlot(_ slotID: String, to actionID: String, in binding: GestureBinding, profileID: String) async -> Bool {
        return await perform([.bindSlot(profileID: profileID, edge: binding.startRegion, slotID: slotID, actionID: actionID)])
    }

    func chooseKitApplication() -> SettingsApplication? { dependencies.chooseApplication() }

    func addApplication() async {
        guard let application = dependencies.chooseApplication() else { return }
        if let existing = configuration.profiles.first(where: { $0.bundleIdentifier == application.bundleIdentifier }) {
            await requestNavigation(.profile(existing.id)); return
        }
        let id = UUID().uuidString
        if await perform([.profileCreate(id: id, bundleIdentifier: application.bundleIdentifier)]) { await requestNavigation(.profile(id)) }
    }
    func removeApplication(_ id: String) async {
        guard let target = configuration.profiles.first(where: { $0.id == id }), !target.isDefault else { return }
        _ = await perform([.profileRemove(id: id)])
    }
}

enum DialSetupResult {
    case saved
    case review(DialSetupReview)
}

struct DialSetupReview: Identifiable {
    let profileID: String
    let isRestoring: Bool
    let review: ConfigurationReview
    var id: UUID { review.handle }
}
