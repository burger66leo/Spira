import SwiftUI
import SpiraExtensionKit

/// Parameters write through validated mutations; structural changes remain in a review draft.
struct GestureEditorView: View {
    let commands: GestureEditorCommands
    let profileMode: ProfileGestureMode?
    let sourceExplanation: GestureConfigurationDescription?
    let read: () -> GestureBinding
    @State private var editState = SettingsSubmissionLifecycle()
    @Binding private var selectedStage: GestureStageSelection?
    @State private var navigationPath: [DetailRoute] = []
    @State private var operationDraft: GestureStructureDraft?
    @State private var showingOperationReview = false
    @State private var sourceChange: GestureSourceChangeDraft?
    @State private var customizationDraft: GestureSourceChangeDraft?
    #if DEBUG
    private var previewShowsCustomization = false
    #endif
    @State private var templateQuery = ""
    @State private var templateSubmission = SettingsSubmissionLifecycle()
    @Environment(\.settingsSurfaceHierarchy) private var surfaces
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    enum DetailRoute: Hashable {
        case overview, operationSettings, triggerSettings, feedbackSettings, regionSettings, valueSettings
    }
    let onUpdate: (GestureBinding) async -> Bool
    let stageSelectionToken: UUID?
    let actions: [SpiraAction]
    let embedded: Bool
    let definitions: [GestureSourceDefinition]
    var hiddenTemplateIDs: Set<String> = []
    let onClose: (() -> Void)?

    init(read: @escaping () -> GestureBinding, onUpdate: @escaping (GestureBinding) async -> Bool, actions: [SpiraAction], selectedStage: Binding<GestureStageSelection?>, embedded: Bool = false,
         onClose: (() -> Void)? = nil,
         definitions: [GestureSourceDefinition] = AppPackageResources.initialGestures,
         hiddenTemplateIDs: Set<String> = [],
         commands: GestureEditorCommands, stageSelectionToken: UUID? = nil,
         profileMode: ProfileGestureMode? = nil, sourceExplanation: GestureConfigurationDescription? = nil) {
        self.profileMode = profileMode; self.commands = commands; self.sourceExplanation = sourceExplanation
        self.read = read
        self.onUpdate = onUpdate
        _selectedStage = selectedStage
        self.actions = actions
        self.stageSelectionToken = stageSelectionToken
        self.embedded = embedded
        self.onClose = onClose
        self.definitions = definitions
        self.hiddenTemplateIDs = hiddenTemplateIDs




    }

    private var inheritanceResumption: LocalizedStringResource? {
        guard profileMode != nil, profileMode != .inherit, let sourceExplanation else { return nil }
        let title: String
        if let reference = sourceExplanation.inheritanceOrigin,
           let definition = definitions.first(where: { $0.matches(origin: reference) }) { title = definition.displayTitle }
        else {
            let resource: LocalizedStringResource
            switch sourceExplanation.inheritanceFunction {
            case .continuousValue: resource = L10n.Settings.operationContinuous
            case .shuttleControl: resource = L10n.Settings.shuttleOperation
            case .tapCommand: resource = L10n.Settings.operationTap
            default: resource = L10n.Settings.operationStages
            }
            title = String(localized: resource)
        }
        return L10n.Settings.inheritanceResumes(title)
    }
    private var value: GestureBinding { read() }
    private var presentation: GestureDetailPresentation { .init(binding: value) }
    private var settings: InteractionSettingsPresentation { .init(binding: value, actions: actions) }
    private var route: DetailRoute { navigationPath.last ?? .overview }
    private var fields: Binding<GestureBinding> {
        Binding(get: { value }, set: { next in submitCandidate(next) })
    }
    @discardableResult private func commitCandidate(_ input: GestureBinding) async -> Bool {
        guard let task = submitCandidate(input) else { return false }
        return await task.value
    }
    @discardableResult private func submitCandidate(_ input: GestureBinding, onAccepted: @escaping () -> Void = {}) -> Task<Bool, Never>? {
        var next = input
        next.axis = next.startRegion.requiredAxis ?? next.axis
        let operationChanged = GestureOperation(binding: next) != GestureOperation(binding: value)
        return editState.submit(apply: { await onUpdate(next) }, finished: {
            if operationChanged { selectedStage = nil }
            else if let selection = selectedStage, next.stageCount > 0 {
                selectedStage = .init(index: min(selection.index, max(0, next.stageCount - 1)), negative: selection.negative)
            }
            onAccepted()
        })
    }
    private func update(onAccepted: @escaping () -> Void = {}, _ change: (inout GestureBinding) -> Void) {
        var next = value; change(&next)
        submitCandidate(next, onAccepted: onAccepted)
    }
    private func reviewStructure(_ candidate: GestureBinding) {
        guard candidate != value else { return }
        operationDraft = .init(original: value, proposed: candidate)
        showingOperationReview = true
    }
    private func applyParameters(_ patch: GestureParameterPatch) {
        do {
            let next = try GestureParameterMutation.applying(patch, to: value)
            submitCandidate(next)
        } catch { editState.rejectValidation() }
    }

    private var supportsValueMapping: Bool {
        guard value.mode == .continuous, let action = actions.first(where: { $0.id == value.continuousActionID }) else { return false }
        return action.type == .volume || action.type == .brightness
    }
    private func applyValueMapping(_ mapping: ExtensionValueMapping) async -> Bool {
        do { return await commitCandidate(try GestureParameterMutation.applyingValueMapping(mapping, to: value)) }
        catch { editState.rejectValidation(); return false }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SpiraPageStack(pages: [DetailRoute.overview] + navigationPath, canGoBack: canGoBack, onBack: back) { page in
                detailPage(page)
            }
            if templateSubmission.isSaving || templateSubmission.rejected || (editState.failure != nil && route != .valueSettings) || onClose != nil {
                VStack(alignment: .leading, spacing: 16) {
                    if templateSubmission.isSaving { ProgressView().controlSize(.small) }
                    if templateSubmission.rejected || (editState.failure != nil && route != .valueSettings) {
                        Text(editState.failure == .validation ? L10n.Settings.invalidGestureParameters : L10n.Settings.rejectedChange).font(.caption).foregroundStyle(SpiraColors.warningContent)
                    }
                    if let onClose { HStack { Spacer(); Button(L10n.Common.close, action: onClose) } }
                }
                .padding(.horizontal)
                .padding(.bottom)
            }
        }
        .foregroundStyle(SpiraColors.contentPrimary).tint(SpiraColors.accentContent)
        .background(embedded ? .clear : SpiraColors.canvas)
        .frame(width: embedded ? nil : 480, height: embedded ? nil : 650)
        .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.20), value: value.isEnabled)
        .onChange(of: value) { _, next in
            editState.clearFeedback()
            if !next.isEnabled || (route == .regionSettings && settings.kind != .regions && settings.kind != .tap) { navigate(to: .overview) }

        }
        .disabled(templateSubmission.isSaving)
        .onAppear { editState.enter(); templateSubmission.enter() }
        .onDisappear { editState.leave(); templateSubmission.leave() }
        .onChange(of: navigationPath) { _, _ in editState.enter(); templateSubmission.enter() }
        .sheet(isPresented: $showingOperationReview) {
            if let draft = operationDraft {
                OperationChangeReview(binding: draft.proposed, actions: actions, apply: {
                    guard let candidate = draft.candidate(matching: value) else { editState.rejectValidation(); return false }
                    return await commitCandidate(candidate)
                }, close: { showingOperationReview = false; operationDraft = nil })
            }
        }
        .alert(Text(L10n.Settings.customGestureConfirmation), isPresented: Binding(
            get: { customizationDraft != nil },
            set: { if !$0 { customizationDraft = nil } }
        ), presenting: customizationDraft) { draft in
            Button(L10n.Common.cancel, role: .cancel) {}
            Button(L10n.Settings.convertToCustomGesture) {
                templateSubmission.submit(apply: {
                    guard draft.matches(value) else { return false }
                    return await commands.onSourceChange(draft)
                }, finished: {
                    selectedStage = nil
                    navigate(to: .overview)
                })
            }.keyboardShortcut(.defaultAction)
        } message: { _ in
            Text(L10n.Settings.editableCopyReviewHelp)
        }
        #if DEBUG
        .onAppear {
            if previewShowsCustomization {
                DispatchQueue.main.async { requestCustomization() }
            }
        }
        #endif
        .sheet(item: $sourceChange) { draft in
            GestureSourceChangeReview(draft: draft, submission: templateSubmission, apply: {
                guard draft.matches(value) else { editState.rejectValidation(); return false }
                return await commands.onSourceChange(draft)
            }, finished: { sourceChange = nil; selectedStage = nil; navigate(to: .overview) }, close: { sourceChange = nil })
        }
    }

    private func detailPage(_ page: DetailRoute) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if page == .overview {
                    if let profileMode {
                        SpiraSettingsSelectRow(title: L10n.Settings.gesture, subtitle: value.startRegion.title,
                            systemImage: "hand.draw", options: ProfileGestureMode.allCases,
                            selected: profileMode, optionTitle: { $0.title }, choose: commands.onProfileMode)
                    } else {
                        SpiraSettingsToggleRow(title: L10n.Settings.gesture, subtitle: value.startRegion.title,
                            systemImage: "hand.draw", isOn: fields.isEnabled)
                            .help(L10n.Settings.enableGesture)
                    }
                } else {
                    SpiraPageHeader(routeTitle(for: page), back: back).disabled(!canGoBack)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            if page == .overview {
                Divider().padding(.horizontal, 16)
                if let sourceExplanation {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(L10n.Settings.configurationSource)
                            Spacer(minLength: 8)
                            Text(sourceExplanation.source == .global ? (profileMode == nil ? L10n.Settings.configurationGlobal : L10n.Settings.configurationInherited) : L10n.Settings.configurationApp)
                        }
                        Text(sourceExplanation.editingKind == .templateLocked ? L10n.Settings.authorPolicyLocked : sourceExplanation.editingKind == .editableCopy ? L10n.Settings.authorPolicyEditableCopy : L10n.Settings.authorPolicyManual)
                        if let inheritanceResumption { Text(inheritanceResumption) }
                    }
                    .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                }
                if let profileMode, profileMode != .custom {
                    Text(profileMode == .inherit ? L10n.Settings.inheritGestureHelp : L10n.Settings.disabledGestureHelp)
                        .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                }
            }
            ZStack(alignment: .topLeading) {
                if value.isEnabled {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: page == .overview ? GestureDetailMetrics.groupSpacing : GestureDetailMetrics.rowSpacing) { routeContent(for: page) }
                                .disabled(profileMode == .inherit)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentMargins(.horizontal, 16, for: .scrollContent)
                        .contentMargins(.vertical, 16, for: .scrollContent)
                        .modifier(DetailSelectionFocus(selection: selectedStage, token: stageSelectionToken,
                            enabled: page == route && value.stageCount > 0, proxy: proxy))
                    }
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        // Scroll margins belong to the viewport; page spacing must not shorten its clipping bounds.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(surfaces.background)
    }

    private func routeTitle(for route: DetailRoute) -> LocalizedStringResource {
        switch route {
        case .overview: value.startRegion.title
        case .triggerSettings: L10n.Settings.inputSettings
        case .feedbackSettings: L10n.Settings.displayAndFeedback
        case .regionSettings: L10n.Settings.zoneSettings
        case .valueSettings: L10n.Settings.valueRange
        case .operationSettings: L10n.Settings.changeGestureFunction
        }
    }
    private func navigate(to destination: DetailRoute) {
        if destination == .overview {
            guard !navigationPath.isEmpty else { return }
            navigationPath.removeAll()
        } else if destination != route {
            navigationPath.append(destination)
        }
    }
    private func requestCustomization() {
        templateSubmission.enter()
        customizationDraft = .init(original: value, content: .customCopy)
    }
    private var canGoBack: Bool {
        !navigationPath.isEmpty && !editState.isSaving && !templateSubmission.isSaving && !showingOperationReview && sourceChange == nil && customizationDraft == nil
    }
    private func back() {
        guard canGoBack else { return }
        navigationPath.removeLast()
    }
    private func navigationRow(_ title: LocalizedStringResource, summary: LocalizedStringResource? = nil,
                               icon: String, destination: DetailRoute) -> some View {
        SpiraSettingsNavigationRow(title, subtitle: summary, systemImage: icon) { navigate(to: destination) }
    }

    @ViewBuilder private func routeContent(for route: DetailRoute) -> some View {
        switch route {
        case .overview:
            HStack(alignment: .center, spacing: 12) {
                functionName.font(.title2)
                Spacer()
                Button(L10n.Settings.changeGestureFunction) { navigate(to: .operationSettings) }
            }
            if presentation.available {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(L10n.Settings.gestureCommands).font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 8)
                        if settings.capabilities.requiresCustomCopy {
                            Button(L10n.Settings.makeCustomGestureCopy, action: requestCustomization).buttonStyle(.link).disabled(!settings.capabilities.convertSource)
                        }
                    }.padding(.horizontal, 16)
                    SpiraSettingsSection {
                        if presentation.showsStages {
                            if settings.capabilities.requiresCustomCopy {
                                templateConnections
                                templatePreview
                            } else { stageFields }
                        } else if presentation.execution == .tapCommand {
                            if settings.capabilities.requiresCustomCopy { templateConnections }
                            triggerControls(.effects)
                        } else if presentation.execution == .shuttleControl { shuttleEffects }
                        else { continuousEffects }
                        if settings.capabilities.layout {
                            navigationRow(L10n.Settings.zoneSettings, icon: "rectangle.split.3x1", destination: .regionSettings)
                        }
                    }
                }
                if supportsValueMapping {
                    SpiraSettingsSection(style: .navigation) { valueRangeNavigation }
                }
                if settings.capabilities.response {
                    responseSettings
                }
            } else {
                Text(L10n.Settings.templateUnavailableHelp).font(.caption).foregroundStyle(SpiraColors.warningContent)
            }
            SpiraSettingsSection(style: .navigation) {
                navigationRow(L10n.Settings.inputSettings, summary: settings.inputTitle, icon: "hand.point.up.left", destination: .triggerSettings)
                navigationRow(L10n.Settings.displayAndFeedback, icon: "waveform", destination: .feedbackSettings)
            }
        case .operationSettings: operationSettings
        case .triggerSettings: triggerSettings.disabled(!settings.capabilities.parameters)
        case .feedbackSettings: feedbackSettings.disabled(!settings.capabilities.feedback)
        case .regionSettings:
            if presentation.execution == .tapCommand {
                SpiraSettingsSection(L10n.Settings.zoneSettings) { triggerControls(.zones) }
                if let zones = value.triggerConfiguration.tapZones {
                    SpiraSettingsSection(L10n.Settings.stageSelectionBoundaries) {
                        ForEach(Array(zones.enumerated()), id: \.element.id) { index, zone in
                            SpiraSettingsRow(L10n.Settings.zoneNumber(index + 1), systemImage: "hand.tap") {
                                HStack(spacing: 4) {
                                    Text(zone.lower, format: .percent.precision(.fractionLength(0...2)))
                                    Text(verbatim: "–")
                                    Text(zone.upper, format: .percent.precision(.fractionLength(0...2)))
                                }.monospacedDigit().foregroundStyle(SpiraColors.contentSecondary)
                            }
                        }
                    }
                }
            } else {
                SpiraSettingsSection(L10n.Settings.zoneSettings) {
                    if settings.capabilities.layout { stageCountFields }
                    else {
                        SpiraSettingsRow(L10n.Settings.zonesPerDirection, systemImage: "rectangle.split.3x1") {
                            Text(L10n.Settings.zoneCount(value.stageCount)).foregroundStyle(SpiraColors.contentSecondary)
                        }
                    }
                }
                SpiraSettingsSection(L10n.Settings.stageSelectionBoundaries) {
                    ForEach(Array(value.stageThresholds(negative: false).enumerated()), id: \.offset) { index, boundary in
                        SpiraSettingsRow(L10n.Settings.zoneNumber(index + 1), systemImage: "arrow.left.and.right") {
                            Text(boundary, format: .percent.precision(.fractionLength(0...2)))
                                .monospacedDigit().foregroundStyle(SpiraColors.contentSecondary)
                        }
                    }
                }
            }
        case .valueSettings:
            ValueMappingSettingsView(mapping: value.valueMapping, policy: value.valueMappingPolicy,
                apply: applyValueMapping, presets: value.valueMappingPresets,
                templateDefault: value.hasAuthoringConstraints ? value.defaultValueMapping : nil)

        }
    }

    @ViewBuilder private var functionName: some View {
        if let reference = value.authoredOrigin,
           let definition = definitions.first(where: { $0.matches(origin: reference) }) {
            SpiraTemplateText(definition: definition)
        } else if settings.kind == .value, let action = actions.first(where: { $0.id == value.continuousActionID }) {
            SpiraNameText(action)
        } else { Text(settings.title) }
    }
    private var operationSettings: some View {
        VStack(alignment: .leading, spacing: GestureDetailMetrics.groupSpacing) {
            SpiraSearchField(prompt: L10n.Settings.compatibleGestureSearch, text: $templateQuery)
            let items = TemplateLibraryResults(query: templateQuery, section: .gestures,
                definitions: definitions.filter { $0.supports(value.startRegion) && !hiddenTemplateIDs.contains($0.reference.visibilityID) }, presets: [])
            if !items.gestures.isEmpty {
                SpiraSettingsSection(L10n.Settings.gestureTemplates) {
                    ForEach(items.gestures) { definition in
                        let accessibilityName = [definition.displayTitle, definition.reference.source.packageID].joined(separator: " · ")
                        SpiraSettingsNavigationRow(action: { sourceChange = .init(original: value, content: .template(definition)) }) {
                            SpiraGestureTemplateRow(definition: definition) { EmptyView() }
                        }
                        .accessibilityLabel(Text(verbatim: accessibilityName))
                        .accessibilityIdentifier(definition.id)
                    }
                }
            }
            if items.gestures.isEmpty { Text(L10n.Settings.noCompatibleTemplates).foregroundStyle(SpiraColors.contentSecondary) }
            if !settings.capabilities.operations.isEmpty {
                SpiraSettingsSection(L10n.Settings.customGestureMethod) {
                    SpiraSettingsSelectRow(title: L10n.Settings.operationMethod, systemImage: "hand.draw",
                        options: settings.capabilities.operations, selected: GestureOperation(binding: value), optionTitle: { $0.title }) { operation in
                            guard let next = operation.preparing(value) else { return }
                            if operation == .tap { commands.onComposeTap(next) }
                            else { reviewStructure(next) }
                        }
                    Text(L10n.Settings.operationChangeHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                }
            }
        }
    }
    private var shuttleEffects: some View {
        VStack(alignment: .leading, spacing: GestureDetailMetrics.contentSpacing) {
            if case .shuttle(let control) = value.interaction.operation {
                ForEach(ShuttleActionRole.allCases, id: \.self) { role in
                    let id = role.actionID(in: control)
                    SpiraSettingsRow(role.title, systemImage: "keyboard") {
                        if let action = actions.first(where: { $0.id == id }) {
                            if settings.capabilities.commands {
                                Button { commands.onComposeAction(.shuttle(role), value.startRegion) } label: {
                                    SpiraSettingsSelectionLabel { shuttleActionLabel(action) }
                                }.buttonStyle(.plain)
                            } else { shuttleActionLabel(action).foregroundStyle(SpiraColors.contentSecondary) }
                        } else { Text(L10n.Settings.notConfigured) }
                    }
                }
            }

        }
    }
    private func shuttleActionLabel(_ action: SpiraAction) -> some View {
        HStack(spacing: 8) {
            SpiraNameText(action)
            if case .keyboardShortcut(let shortcut) = action.configuration {
                Text(verbatim: shortcut.display).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            }
        }
    }
    private var continuousEffects: some View {
        VStack(alignment: .leading, spacing: GestureDetailMetrics.contentSpacing) {
            if settings.capabilities.commands {
                SpiraSettingsNavigationRow(action: { commands.onComposeAction(.continuous, value.startRegion) }) {
                    scalarEffectRow
                }
            } else { scalarEffectRow; templateConnections }
            if actions.first(where: { $0.id == value.continuousActionID })?.type == .brightness {
                SpiraSettingsRow(L10n.Settings.controlTarget, systemImage: "display") {
                    Text(L10n.Settings.mainDisplay).foregroundStyle(SpiraColors.contentSecondary)
                }
                Text(L10n.Settings.brightnessTargetHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            }

        }
    }
    private var scalarEffectRow: some View {
        SpiraSettingsRow(L10n.Settings.effectAction, systemImage: "slider.horizontal.3") {
            if let action = actions.first(where: { $0.id == value.continuousActionID }) { SpiraNameText(action) }
            else { Text(L10n.Settings.notConfigured) }
        }
    }
    private func triggerControls(_ scope: GestureTriggerSettingsView.Scope) -> some View {
        GestureTriggerSettingsView(binding: value, actions: actions, editableBehavior: scope == .effects ? settings.capabilities.commands : scope == .zones ? settings.capabilities.layout : settings.capabilities.trigger,
            scope: scope, chooseAction: { commands.onComposeAction(.tap($0), value.startRegion) }, prepareTap: commands.onComposeTap) { trigger, arming in
                var next = value; next.armingSeconds = arming
                do {
                    let candidate = try GestureParameterMutation.applyingTrigger(trigger, to: next)
                    if candidate.triggerConfiguration.tapZones?.count != value.triggerConfiguration.tapZones?.count {
                        reviewStructure(candidate)
                    } else { submitCandidate(candidate) }
                } catch { editState.rejectValidation() }
            }
    }
    private var valueRangeNavigation: some View {
        SpiraSettingsNavigationRow(action: { navigate(to: .valueSettings) }) {
            SpiraSettingsRow(L10n.Settings.valueRange, systemImage: "arrow.left.and.right") {
                HStack(spacing: 3) {
                    Text(value.valueMapping.minimum, format: .percent.precision(.fractionLength(0)))
                    Text(verbatim: "–")
                    Text(value.valueMapping.maximum, format: .percent.precision(.fractionLength(0)))
                }.monospacedDigit().foregroundStyle(SpiraColors.contentSecondary)
            }
        }
    }
    @ViewBuilder private var templateConnections: some View {
        let connections = value.slotBindings ?? []
        if connections.contains(where: { connection in
            connection.slot.required && !actions.contains { $0.id == connection.actionID && $0.isConfigured && $0.isEnabled }
        }) {
            Text(L10n.Settings.requiredCommandsMissing).font(.caption).foregroundStyle(SpiraColors.warningContent)
        }
        ForEach(connections) { connection in
            let action = actions.first { $0.id == connection.actionID }
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: connection.slot.title).font(.subheadline.bold())
                Text(verbatim: connection.slot.summary).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                HStack {
                    Button(action?.isConfigured == true ? L10n.Common.edit : L10n.Settings.connectCommand) { commands.onEditAction(connection.actionID) }
                        .disabled(action == nil)

                }
            }.padding(.vertical, 6)
        }
    }

    private var templatePreview: some View {
        GestureStageMappingRows(binding: value, actions: actions,
            selectedStage: selectedStage, selectionToken: stageSelectionToken) { index, negative, action in
            Button { selectedStage = .init(index: index, negative: negative) } label: {
                GestureStageCommandLabel(index: index, action: action, selected: selectedStage == GestureStageSelection(index: index, negative: negative))
            }.buttonStyle(.plain)
                .accessibilityAddTraits(selectedStage == GestureStageSelection(index: index, negative: negative) ? .isSelected : [])
        }
    }
    private var triggerSettings: some View {
        VStack(alignment: .leading, spacing: GestureDetailMetrics.groupSpacing) {

            SpiraSettingsSection(L10n.Settings.gestureActivation, footer: L10n.Settings.edgeHelp) {
                VStack(alignment: .leading, spacing: GestureDetailMetrics.contentSpacing) {
                    SpiraSettingsRow(L10n.Settings.inputSettings, systemImage: "hand.draw") {
                        Text(L10n.Settings.inputEdge).foregroundStyle(SpiraColors.contentSecondary)
                    }
                    number(L10n.Settings.armingSeconds, Binding(get: { value.armingSeconds }, set: {
                        applyParameters(.init(values: [.armingSeconds: .number($0)]))
                    }))
                }
            }
            SpiraSettingsSection(L10n.Settings.triggerRegion, footer: L10n.Settings.triggerSizeHelp) {
                VStack(alignment: .leading, spacing: GestureDetailMetrics.contentSpacing) {
                    regionSize(L10n.Settings.triggerDepth, \.depth, ratio: \.depth)
                    if value.triggerConfiguration.coverage == .region {
                        regionSize(L10n.Settings.triggerLength, \.length, ratio: \.span)
                    }
                }
            }
        }
    }
    private var responseSettings: some View {
        VStack(alignment: .leading, spacing: GestureDetailMetrics.groupSpacing) {
            if let tuning = value.continuousTuning, settings.capabilities.response {
                SpiraSettingsSection(L10n.Settings.responseSettings) {
                    ContinuousControlSettingsView(tuning: Binding(get: { value.continuousTuning ?? tuning }, set: { tuning in
                        applyParameters(.init(values: [.speed: .number(tuning.relativeSpeed)]))
                    }), calibration: .init(action: settings.kind == .shuttle ? nil : actions.first { $0.id == value.continuousActionID }?.type))
                    if value.triggerConfiguration.activation == .motion {
                        SpiraSettingsControlRow(L10n.Settings.neutralDistance, systemImage: "shield") {
                            Text(value.neutralDistance, format: .percent.precision(.fractionLength(0...2)))
                                .monospacedDigit().foregroundStyle(SpiraColors.contentSecondary)
                        } control: {
                            SpiraSlider(title: L10n.Settings.neutralDistance, value: Binding(get: { value.neutralDistance }, set: {
                                applyParameters(.init(values: [.neutralDistance: .number($0)]))
                            }), bounds: GestureParameterRegistry.continuousNeutralRange, step: 0.01)
                        }
                    }
                }
            }
        }
    }
    private var feedbackSettings: some View {
        VStack(alignment: .leading, spacing: 16) {
            SpiraSettingsSection(L10n.Settings.gestureFeedback) {
                VStack(alignment: .leading, spacing: GestureDetailMetrics.contentSpacing) {
                    if value.presentationChoices.count > 1 {
                        SpiraSettingsSelectRow(title: L10n.Settings.interactionPresentation, systemImage: "rectangle.split.3x1",
                            options: value.presentationChoices, selected: value.interaction.presentation,
                            optionTitle: { $0 == .regions ? L10n.Settings.presentationRegions : L10n.Settings.presentationRail }) { choice in
                                update { $0.setPresentation(choice) }
                            }
                    }
                    SpiraSettingsToggleRow(title: L10n.Settings.haptics, systemImage: "waveform", isOn: Binding(get: { value.hapticEnabled }, set: {
                        applyParameters(.init(values: [.hapticEnabled: .boolean($0)]))
                    }))
                    SpiraSettingsToggleRow(title: L10n.Settings.freezePointer, systemImage: "cursorarrow.motionlines", isOn: Binding(get: { value.freezePointer }, set: {
                        applyParameters(.init(values: [.freezePointer: .boolean($0)]))
                    }))
                }
            }

        }
    }

    private func regionSize(_ label: LocalizedStringResource, _ key: WritableKeyPath<EdgeTriggerSize, Double>,
                            ratio: KeyPath<GestureRegionSize, Double>) -> some View {
        let current = value.triggerSize[keyPath: key]
        let sizes = GestureRegionSize.allCases
        let presets = sizes.map { $0[keyPath: ratio] }
        let selection = presets.first { abs($0 - current) < 0.000001 } ?? current
        let options = presets.contains(selection) ? presets : presets + [selection]
        return SpiraSettingsRow(label, systemImage: "arrow.up.left.and.arrow.down.right") {
            SpiraSettingsMenu(title: label, options: options, selected: selection, optionLabel: { ratioValue in
                if let size = sizes.first(where: { $0[keyPath: ratio] == ratioValue }) {
                    return Text(size.title)
                }
                return Text(ratioValue, format: .percent.precision(.fractionLength(0...2)))
            }, choose: { size in update { $0.triggerSize[keyPath: key] = size } })
        }
    }
    private var stageCountFields: some View {
        SpiraSettingsSelectRow(title: L10n.Settings.zonesPerDirection, systemImage: "rectangle.split.3x1",
            options: Array(1...5), selected: value.stageCount, optionTitle: { L10n.Settings.zoneCount($0) }) { count in
                guard let next = try? GestureCustomMutation.settingStageCount(count, in: value) else {
                    editState.rejectValidation(); return
                }
                reviewStructure(next)
        }
    }

    private var stageFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            GestureStageMappingRows(binding: value, actions: actions,
                selectedStage: selectedStage, selectionToken: stageSelectionToken) { index, negative, action in
                actionPicker(index: index, negative: negative, action: action)
            }
            if actions.filter({ ![.volume, .brightness].contains($0.type) }).isEmpty {
                Text(L10n.Settings.assignHelp)
                    .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            }
        }
    }

    private func actionPicker(index: Int, negative: Bool, action: SpiraAction?) -> some View {
        Button {
            selectedStage = .init(index: index, negative: negative)
            commands.onComposeAction(.stage(index, negative: negative), value.startRegion)
        } label: {
            GestureStageCommandLabel(index: index, action: action, showsDisclosure: true, selected: selectedStage == GestureStageSelection(index: index, negative: negative))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selectedStage == GestureStageSelection(index: index, negative: negative) ? .isSelected : [])
        .help(L10n.Settings.editActionSettings)
    }

    private func number(_ label: LocalizedStringResource, _ value: Binding<Double>) -> some View {
        SpiraSettingsRow(label, systemImage: "number") {
            ImmediateNumberField(label: label, showsLabel: false, value: value).frame(width: 75)
        }
    }

}

/// Partial numeric text belongs to the control; every parseable value writes immediately.
private struct ImmediateNumberField: View {
    let label: LocalizedStringResource
    var showsLabel = true
    @Binding var value: Double
    @State private var text = ""
    private func formatted(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...4)).grouping(.never).locale(LocalizationContext.locale))
    }
    @FocusState private var focused: Bool
    var body: some View {
        HStack {
            if showsLabel { Text(label).font(.caption); Spacer() }
            TextField(label, text: Binding(get: { text }, set: { input in
                text = input
                if let number = try? Double(input, format: .number.locale(LocalizationContext.locale), lenient: false), number.isFinite { value = number }
            }))
                .textFieldStyle(.roundedBorder).frame(width: 75).focused($focused)
        }
        .onAppear { text = formatted(value) }
        .onChange(of: value) { _, number in if !focused { text = formatted(number) } }
        .onChange(of: focused) { _, focused in if !focused { text = formatted(value) } }
    }
}

extension GestureStartRegion {
    var defaultRect: NormalizedRect {
        switch self {
        case .top, .bottom, .left, .right: EdgeActivationRegion.standardRect(for: self)
        case .center: .init(x: 0.3, y: 0.3, width: 0.4, height: 0.4)
        }
    }
}

#if DEBUG
extension GestureEditorView {
    func previewCustomizationConfirmation() -> Self {
        var view = self
        view.previewShowsCustomization = true
        return view
    }
    /// Seed inert Canvas/capture navigation without exposing live navigation state.
    func previewNavigationPath(_ path: [DetailRoute]) -> Self {
        var view = self
        view._navigationPath = State(initialValue: path)
        return view
    }
}
private struct GestureDetailCanvasPreview: View {
    @State private var model: SettingsFeatureModel
    var path: [GestureEditorView.DetailRoute] = []
    init(scenario: GestureDetailPreviewScenario, custom: Bool = false, enabled: Bool = true, path: [GestureEditorView.DetailRoute] = []) {
        self.path = path
        _model = State(initialValue: scenario.makeModel(custom: custom, enabled: enabled))
    }
    var body: some View {
        if let selected = model.selectedGesture {
            GestureEditorView(read: { model.selectedGesture ?? selected },
                onUpdate: { [profileID = model.profile.id] in await model.updateGesture($0, profileID: profileID) }, actions: model.configuration.actions, selectedStage: Binding(get: { model.previewStage }, set: model.selectStage), embedded: true,
                commands: model.gestureEditorCommands(for: model.selectedGesture ?? selected, profileID: model.profile.id), stageSelectionToken: model.previewStageToken)
                .previewNavigationPath(path)
                .frame(width: 360, height: 800)
        }
    }
}
#Preview("Detail · Resolve shuttle") { GestureDetailCanvasPreview(scenario: .resolveShuttle) }
#Preview("Detail · Continuous volume") { GestureDetailCanvasPreview(scenario: .volumeContinuous) }
#Preview("Detail · Continuous volume · Custom") { GestureDetailCanvasPreview(scenario: .volumeContinuous, custom: true) }
#Preview("Detail · Windows · Left-right") { GestureDetailCanvasPreview(scenario: .windowSplit) }
#Preview("Detail · Windows · Up-down") { GestureDetailCanvasPreview(scenario: .windowVerticalSplit) }
#Preview("Detail · Windows · Fill-restore") { GestureDetailCanvasPreview(scenario: .windowSize) }
#Preview("Detail · Windows · Four corners") { GestureDetailCanvasPreview(scenario: .windowQuarters) }
#Preview("Detail · Windows · Centered narrow window") { GestureDetailCanvasPreview(scenario: .windowCenterSizes) }
#Preview("Detail · Windows · Fill and full screen") { GestureDetailCanvasPreview(scenario: .windowFocus) }
#Preview("Detail · Windows · Center and restore") { GestureDetailCanvasPreview(scenario: .windowCenterPosition) }
#Preview("Detail · Windows · Custom") { GestureDetailCanvasPreview(scenario: .windowVerticalSplit, custom: true) }
#Preview("Detail · Windows · Dark") { GestureDetailCanvasPreview(scenario: .windowSplit).preferredColorScheme(.dark) }
#Preview("Detail · Centered edge trigger") { GestureDetailCanvasPreview(scenario: .windowSplit, path: [.triggerSettings]) }
#Preview("Detail · Centered edge trigger · Custom") { GestureDetailCanvasPreview(scenario: .windowSplit, custom: true, path: [.triggerSettings]) }
#Preview("Detail navigation · Templates") { GestureDetailCanvasPreview(scenario: .windowSplit, path: [.operationSettings]) }
#Preview("Detail navigation · Templates · Dark") { GestureDetailCanvasPreview(scenario: .windowSplit, path: [.operationSettings]).preferredColorScheme(.dark) }
#Preview("Detail navigation · Trigger and feedback") { GestureDetailCanvasPreview(scenario: .windowSplit, path: [.triggerSettings]) }
#Preview("Detail navigation · Custom trigger and feedback") { GestureDetailCanvasPreview(scenario: .windowSplit, custom: true, path: [.triggerSettings]) }
#Preview("Detail · Disabled") { GestureDetailCanvasPreview(scenario: .windowSplit, enabled: false) }
#endif

struct GestureSourceChangeReview: View {
    @Environment(\.gestureDestinationName) private var destinationName
    let draft: GestureSourceChangeDraft
    let submission: SettingsSubmissionLifecycle
    let apply: () async -> Bool
    let finished: () -> Void
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            templateReview
            SpiraActionBar(isBusy: submission.isSaving) {
                Button(L10n.Common.cancel, action: close).keyboardShortcut(.cancelAction)
                Button(draft.confirmTitle) {
                    submission.submit(apply: apply, finished: { finished() })
                }.keyboardShortcut(.defaultAction)
            }
        }.frame(width: 480).background(SpiraColors.canvas)
        .disabled(submission.isSaving).interactiveDismissDisabled(submission.isSaving)
        .onAppear { submission.enter() }.onDisappear { submission.leave() }
    }

    private var templateReview: some View {
        VStack(alignment: .leading, spacing: 0) {
            SpiraContextHeader { Text(draft.title) }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let destinationName { Text(verbatim: destinationName).font(.headline) }
                    Text(draft.original.startRegion.title).font(.headline)
                    Text(draft.help)
                    SpiraSettingsSection(L10n.Settings.beforeTemplateUse) {
                        Text(InteractionSettingsPresentation(binding: draft.original).title)
                    }
                    SpiraSettingsSection(L10n.Settings.afterTemplateUse) {
                        Text(verbatim: draft.contentTitle)
                        if case .template(let definition) = draft.content { SpiraTemplateSource(definition: definition) }
                    }
                    Text(L10n.Settings.gestureDestinationScope).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                    if submission.rejected { Text(L10n.Settings.rejectedChange).foregroundStyle(SpiraColors.warningContent) }
                }.padding(24)
            }
        }.frame(height: 374)
    }
}

#if DEBUG
#Preview("Customization · Native alert") {
    let model = GestureDetailPreviewScenario.windowSplit.makeModel()
    if let binding = model.selectedGesture {
        GestureEditorView(read: { binding }, onUpdate: { _ in false }, actions: model.configuration.actions,
            selectedStage: .constant(nil), commands: .preview)
            .previewCustomizationConfirmation()
    }
}
#endif
