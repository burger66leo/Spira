import Foundation
import SpiraExtensionKit

/// Native semantic operations shared by Settings and the local configuration service.
/// Transport authorization and confirmation belong to their callers; storage belongs to ConfigurationStore.
enum GestureConfigurationCommand: Codable {
    case patch(profileID: String, edge: GestureStartRegion, parameters: GestureParameterPatch,
               presentation: InteractionDefinition.Presentation?, valueMapping: ExtensionValueMapping?)
    case enable(profileID: String, edge: GestureStartRegion)
    case disable(profileID: String, edge: GestureStartRegion)
    case inherit(profileID: String, edge: GestureStartRegion)
    case trigger(profileID: String, edge: GestureStartRegion, value: GestureTriggerConfiguration)
    case structure(profileID: String, edge: GestureStartRegion, value: InteractionDefinition, replacing: Bool = false)
    case applyGesture(reference: GestureSourceReference, destination: ConfigurationDestination, placement: GestureSourcePlacement)
    case customize(profileID: String, edge: GestureStartRegion)
    case profileCreate(id: String, bundleIdentifier: String)
    case profileEnabled(id: String, enabled: Bool)
    case profileRemove(id: String)
    case storePackage(ExtensionPackage)
    case storeOffer(String)
    case removePackage(id: String)
    case configuration(id: String, choices: PackageConfigurationChoices, paths: [String: String])
    case placeAction(action: SpiraAction?, placement: ActionPlacement, prepared: GestureBinding?, package: ExtensionPackage?, operationID: String?)
    case editAction(SpiraAction)
    case dialEnabled(profileID: String, enabled: Bool)
    case dial(profileID: String, mutation: DialConfigurationMutation)
    case dialClear(profileID: String)
    case presetSave(SavedActionPreset, replacing: Bool)
    case presetRename(id: String, name: String)
    case presetRemove(id: String)
    case replaceDocument(Data)
    case bindSlot(profileID: String, edge: GestureStartRegion, slotID: String, actionID: String)

    func applying(to original: SpiraConfiguration, catalog: ((SpiraConfiguration) throws -> NativeContentCatalog)? = nil, validating: Bool = true, allocateID: @escaping InteractionOwnership.AllocateID = { UUID().uuidString }) throws -> SpiraConfiguration {
        var next = original
        func content(_ configuration: SpiraConfiguration) throws -> NativeContentCatalog {
            guard let catalog else { throw ConfigurationOperationError.invalidFormat }
            return try catalog(configuration)
        }
        func index(_ id: String) throws -> Int {
            guard let i = next.profiles.firstIndex(where: { $0.id == id }) else { throw ConfigurationOperationError.stalePreview }
            return i
        }
        func binding(_ id: String, _ edge: GestureStartRegion) throws -> GestureBinding {
            guard GestureStartRegion.edges.contains(edge) else { throw ConfigurationOperationError.invalidFormat }
            let i = try index(id)
            // Disabled overrides retain editable settings even though they are not executable.
            guard let b = next.effectiveGestures(for: next.profiles[i]).first(where: { $0.startRegion == edge }) else {
                throw ConfigurationOperationError.stalePreview
            }
            return b
        }
        func editableBinding(_ id: String, _ edge: GestureStartRegion) throws -> GestureBinding {
            try next.materializeEdge(profileID: id, edge: edge, allocateID: allocateID).binding
        }
        func edits(_ id: String) throws -> GestureSourceEdits {
            let definitions = try content(next).gestures
            let i = try index(id)
            let retained = try GestureStartRegion.edges.map { try binding(next.profiles[i].id, $0) }
            return .init(configuration: next, profileID: id, gestures: retained, definitions: definitions, allocateID: allocateID)
        }
        switch self {
        case .dialEnabled(let id, let enabled):
            next.profiles[try index(id)].setDialEnabled(enabled)
        case .dial(let id, let mutation):
            next = try mutation.applying(to: next, profileID: id, validating: false, allocateID: allocateID)
        case .dialClear(let id):
            var dial = try next.materializeDial(profileID: id, allocateID: allocateID)
            dial.actionIDs = []; dial.localActions = []
            next.profiles[try index(id)].storeDial(dial)
        case .presetSave(var preset, let replacing):
            if let effective = try next.extractedAction(preset.action.id) { preset.action.scope = effective.scope }
            preset.action.id = allocateID()
            preset.name = preset.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !preset.name.isEmpty, preset.action.isConfigured else { throw ConfigurationOperationError.invalidFormat }
            preset.action.templateSlot = nil
            if let i = next.savedActionPresets.firstIndex(where: { $0.id == preset.id }) {
                guard replacing else { throw ConfigurationOperationError.stalePreview }
                next.savedActionPresets[i] = preset
            } else {
                guard !replacing else { throw ConfigurationOperationError.stalePreview }
                next.savedActionPresets.append(preset)
            }
        case .presetRename(let id, let name):
            guard let i = next.savedActionPresets.firstIndex(where: { $0.id == id }), !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ConfigurationOperationError.invalidFormat }
            next.savedActionPresets[i].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        case .presetRemove(let id):
            guard next.savedActionPresets.contains(where: { $0.id == id }) else { throw ConfigurationOperationError.stalePreview }
            next.savedActionPresets.removeAll { $0.id == id }
        case .replaceDocument(let data):
            next = try ConfigurationRecovery.candidate(data)
        case .profileCreate(let id, let bundle):
            next = try ProfileConfigurationMutation.create(bundle, id: id, in: next)
        case .profileEnabled(let id, let enabled):
            guard id != AppProfile.defaultID else { throw ConfigurationOperationError.invalidFormat }
            next = try ProfileConfigurationMutation.enabled(enabled, profileID: id, in: next)
        case .profileRemove(let id):
            next = try ProfileConfigurationMutation.remove(id, in: next)
        case .storeOffer(let id):
            guard let offer = try content(next).offers.first(where: { $0.id == id }),
                  AuthoringCompatibility.diagnostics(offer.package, hostVersion: AuthoringCompatibility.minimumHostVersion).isEmpty else { throw ConfigurationOperationError.invalidFormat }
            next = try PackageSourceLifecycle.storing(offer.package, in: next, acquisition: .appResource)
        case .storePackage(let package):
            guard AuthoringCompatibility.diagnostics(package, hostVersion: AuthoringCompatibility.minimumHostVersion).isEmpty else { throw ConfigurationOperationError.invalidFormat }
            next = try PackageSourceLifecycle.storing(package, in: next)
        case .removePackage(let id):
            next = PackageSourceLifecycle.removing(id, from: next)
        case .configuration(let id, let choices, let paths):
            next = try PackageConfigurationPlanner.applying(id: id, choices: choices, paths: paths, to: next, catalog: catalog, allocateID: allocateID)
        case .placeAction(let action, let placement, let prepared, let package, let operationID):
            var value = action
            if let package, let operationID {
                let catalog = try content(original)
                guard let source = catalog.packages.first(where: { $0.package == package }),
                      let operation = source.operations.first(where: { $0.id == operationID }) else { throw ConfigurationOperationError.stalePreview }
                value?.scope = operation.action.scope; value?.origin = operation.action.origin
                // A source ID is local to its package and must not be interpreted as an existing local value.
                value?.id = allocateID()
            }
            next = try next.settingAction(value, at: placement, preparedBinding: prepared, validating: false, allocateID: allocateID)
        case .editAction(var action):
            guard let old = next.actions.first(where: { $0.id == action.id }) else { throw ConfigurationOperationError.stalePreview }
            action.scope = old.scope; action.origin = old.origin
            action.appearance = old.appearance
            if case .needsLocalSetup = old.configuration, action.isConfigured { action.isEnabled = true }
            for p in next.profiles.indices {
                next.profiles[p] = next.profiles[p].mappingOwnedActions { $0.id == action.id ? action : $0 }
                if var dial = next.profiles[p].dial, dial.actionIDs.contains(action.id), action.capability != .oneShot {
                    dial.actionIDs.removeAll { $0 == action.id }
                    next.profiles[p].storeDial(InteractionOwnership.finish(dial))
                }
            }
        case .enable(let id, let edge), .disable(let id, let edge):
            let i = try index(id)
            let enabled: Bool
            if case .enable = self { enabled = true } else { enabled = false }
            if !enabled, next.profiles[i].edges[edge]?.isDisabled == true { return original }
            var b = try editableBinding(id, edge); b.isEnabled = enabled
            next.profiles[i].storeGesture(b)
        case .inherit(let id, let edge):
            let i = try index(id)
            guard GestureStartRegion.edges.contains(edge), !next.profiles[i].isDefault else { throw ConfigurationOperationError.invalidFormat }
            next.profiles[i].edges.removeValue(forKey: edge)
        case .patch(let id, let edge, let parameters, let presentation, let mapping):
            let i = try index(id); var b = try editableBinding(id, edge)
            guard parameters.values[.isEnabled] == nil else { throw ConfigurationOperationError.invalidFormat }
            let enabled = b.isEnabled
            if let presentation {
                guard b.presentationChoices.contains(presentation) else { throw ConfigurationOperationError.invalidFormat }
                b.setPresentation(presentation)
            }
            if let mapping { b = try GestureParameterMutation.applyingValueMapping(mapping, to: b) }
            b = try GestureParameterMutation.applying(parameters, to: b)
            b.isEnabled = enabled
            next.profiles[i].storeGesture(b)
        case .trigger(let id, let edge, let value):
            guard value == .init() else { throw ConfigurationOperationError.invalidFormat }
            let i = try index(id); var b = try editableBinding(id, edge)
            try b.setTriggerConfiguration(value); next.profiles[i].storeGesture(b)
        case .structure(let id, let edge, let value, let replacing):
            let i = try index(id)
            let materialized = try next.materializeEdge(profileID: id, edge: edge, allocateID: allocateID)
            var b = materialized.binding
            guard replacing || !b.hasAuthoringConstraints else { throw ConfigurationOperationError.invalidFormat }
            if replacing {
                b.localActions = try b.localActions.map { original in
                    var action = original; action.scope = try action.scope.combined(with: b.scope); return action
                }
                b.scope = .universal; b.origin = nil
                b.triggerConfiguration = .init()
            }
            b.tuning = b.tuningForReplacement(with: value)
            b.interaction = value.remappingActions(materialized.mapping).editableCopy; b.editingPolicy = .unrestricted; b.slotBindings = nil
            var selected: [String: String] = [:]
            for reference in Set(b.referencedActionIDs) where !reference.isEmpty && !b.localActions.contains(where: { $0.id == reference }) {
                guard var source = try original.extractedAction(reference) else { throw LocalActionStorage.ownershipError() }
                source.id = allocateID(); source.templateSlot = nil; selected[reference] = source.id; b.localActions.append(source)
            }
            b.remapActions(selected)
            try InteractionOwnership.independentPositions(&b, allocateID: allocateID)
            next.profiles[i].storeGesture(InteractionOwnership.finish(b))
        case .applyGesture(let reference, let destination, let placement):
            guard let definition = try content(next).gestures.first(where: { $0.reference == reference }) else { throw ConfigurationOperationError.stalePreview }
            next = try GestureSourceMaterializer.applying(definition, destination: destination, placement: placement, to: next, allocateID: allocateID)
        case .customize(let id, let edge):
            guard let candidate = try edits(id).convertToCustom(binding(id, edge)) else { throw ConfigurationOperationError.invalidFormat }
            next = candidate
        case .bindSlot(let id, let edge, let slot, let action):
            guard let candidate = try edits(id).bindTemplateSlot(slot, to: action, in: binding(id, edge)) else { throw ConfigurationOperationError.invalidFormat }
            next = candidate
        }
        if validating { try ConfigurationValidator.validate(next) }
        return next
    }

    /// Turn an inert editor draft into declared operations, never a writable snapshot.
    static func editing(_ draft: GestureBinding, profileID: String, in configuration: SpiraConfiguration) throws -> [Self] {
        guard let profile = configuration.profiles.first(where: { $0.id == profileID }),
              let before = configuration.effectiveGestures(for: profile).first(where: { $0.startRegion == draft.startRegion }),
              before.id == draft.id, before.axis == draft.axis, before.fingerCount == draft.fingerCount,
              before.localActions == draft.localActions, before.slotBindings == draft.slotBindings,
              before.scope == draft.scope, before.origin == draft.origin,
              before.appearance == draft.appearance else { throw ConfigurationOperationError.invalidFormat }
        let edge = draft.startRegion
        var commands: [Self] = []
        var parameters: [GestureParameterID: GestureParameterValue] = [:]
        if draft.hapticEnabled != before.hapticEnabled { parameters[.hapticEnabled] = .boolean(draft.hapticEnabled) }
        if draft.freezePointer != before.freezePointer { parameters[.freezePointer] = .boolean(draft.freezePointer) }
        if draft.armingSeconds != before.armingSeconds { parameters[.armingSeconds] = .number(draft.armingSeconds) }
        let modeChanged = draft.interaction.behaviorContract().route != before.interaction.behaviorContract().route
        if draft.neutralDistance != before.neutralDistance, !modeChanged, draft.continuousTuning != nil { parameters[.neutralDistance] = .number(draft.neutralDistance) }
        if let tuning = draft.continuousTuning, !modeChanged, tuning != before.continuousTuning { parameters[.speed] = .number(tuning.relativeSpeed) }
        if draft.triggerSize.depth != before.triggerSize.depth { parameters[.regionDepth] = .number(draft.triggerSize.depth) }
        if draft.triggerSize.length != before.triggerSize.length { parameters[.regionSpan] = .number(draft.triggerSize.length) }
        let presentation = !modeChanged && draft.interaction.presentation != before.interaction.presentation ? draft.interaction.presentation : nil
        let mapping = !modeChanged && draft.isScalarInteraction && draft.valueMapping != before.valueMapping ? draft.valueMapping : nil
        if !parameters.isEmpty || presentation != nil || mapping != nil {
            commands.append(.patch(profileID: profileID, edge: edge, parameters: .init(values: parameters), presentation: presentation, valueMapping: mapping))
        }
        if draft.triggerConfiguration != before.triggerConfiguration { commands.append(.trigger(profileID: profileID, edge: edge, value: draft.triggerConfiguration)) }
        // Compare the editor draft before ownership isolation allocates new local action IDs.
        var adjusted = before
        if let presentation { adjusted.setPresentation(presentation) }
        if let mapping { adjusted = try GestureParameterMutation.applyingValueMapping(mapping, to: adjusted) }
        adjusted = try GestureParameterMutation.applying(.init(values: parameters), to: adjusted)
        if adjusted.interaction != draft.interaction {
            guard !before.hasAuthoringConstraints, !draft.hasAuthoringConstraints else { throw ConfigurationOperationError.invalidFormat }
            commands.append(.structure(profileID: profileID, edge: edge, value: draft.interaction))
        }
        if draft.isEnabled != before.isEnabled { commands.append(draft.isEnabled ? .enable(profileID: profileID, edge: edge) : .disable(profileID: profileID, edge: edge)) }
        return commands
    }

    static func applying(_ operations: [Self], to original: SpiraConfiguration,
                         catalog: ((SpiraConfiguration) throws -> NativeContentCatalog)? = nil, allocateID: @escaping InteractionOwnership.AllocateID = { UUID().uuidString }) throws -> SpiraConfiguration {
        let candidate = try operations.reduce(original) { try $1.applying(to: $0, catalog: catalog, validating: false, allocateID: allocateID) }
        try ConfigurationValidator.validate(candidate)
        return candidate
    }
}

/// Typed authoring intents shared by host entry points. Wire parsers cannot create
/// candidates, Profiles or final local IDs.
struct ConfigurationBatchOperation {
    enum Profile { case existing(String), result(String) }
    enum Source {
        case current(packageID: String, version: String, hash: String)
        case result(String)
    }
    enum Supply { case package(ExtensionPackage), offer(String) }
    enum Action {
        case value(SpiraAction), source(Source, operationID: String), local(String), preset(String)
    }
    struct Slot { let edge: GestureStartRegion?; let slot: ActionPlacement.Slot }
    enum Intent {
        case profileCreate(String), profileEnabled(Bool), profileRemove
        case sourceStore(Supply, updating: Bool), sourceRemove(String)
        case gesture(Source, id: String, destination: ConfigurationDestination, placement: GestureSourcePlacement)
        case configuration(Source, id: String, parts: [String: Bool], destination: ConfigurationDestination)
        case edge(GestureStartRegion, ConfigurationPlanner.EdgeEdit)
        case customize(GestureStartRegion)
        case structure(GestureStartRegion, InteractionDefinition, replacing: Bool)
        case tune(GestureStartRegion, GestureParameterPatch?, GestureTriggerConfiguration?, ExtensionValueMapping?, InteractionDefinition.Presentation?)
        case dialEnabled(Bool), dialReset, dialHaptic(Bool), dialReorder([String]), dialRemove(String)
        case dialSet([Action]), dialInsert(Action, before: String?)
        case place(Slot, Action, replacing: Bool), remove(Slot)
        case presetSave(String, Action), presetRename(String, String), presetRemove(String)
    }
    let id: String
    let profile: Profile?
    let intent: Intent
}
