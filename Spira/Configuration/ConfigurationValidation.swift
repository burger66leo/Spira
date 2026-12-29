import Foundation
import SpiraExtensionKit

enum ConfigurationValidator {
    static func validateIconBudget(_ actions: [SpiraAction], additionalIcons: [ExtensionIcon] = []) throws {
        var budget = ExtensionIconBudget()
        for (index, action) in actions.enumerated() { try include(action.appearance, in: &budget, path: "actions.\(index).appearance") }
        for (index, icon) in additionalIcons.enumerated() { try budget.include(icon, path: "icons.\(index)") }
    }
    private static func include(_ appearance: ContentAppearanceState, in budget: inout ExtensionIconBudget, path: String) throws {
        try budget.include(appearance.icon, path: path + ".icon")
    }
    static func validateStoredIconBudget(profiles: [AppProfile], presets: [SavedActionPreset], packages: [ExtensionPackage] = []) throws {
        var budget = ExtensionIconBudget()
        for (p, profile) in profiles.enumerated() {
            let path = "profiles.\(p)"
            for binding in profile.gestureBindings {
                try include(binding.appearance, in: &budget, path: path + ".edges.\(binding.id).appearance")
                for action in binding.localActions { try include(action.appearance, in: &budget, path: path + ".edges.\(binding.id).actions.\(action.id).appearance") }
            }
            if let dial = profile.dial {
                try include(dial.appearance, in: &budget, path: path + ".dial.appearance")
                for action in dial.localActions { try include(action.appearance, in: &budget, path: path + ".dial.actions.\(action.id).appearance") }
            }
        }
        for preset in presets { try include(preset.action.appearance, in: &budget, path: "presets.\(preset.id).appearance") }
        for package in packages {
            let path = "sources.\(package.manifest.id)"
            if let icon = package.manifest.icon { try budget.include(icon, path: path + ".appearance") }
            for operation in package.manifest.operations { if let icon = operation.icon { try budget.include(icon, path: path + ".operations.\(operation.id).appearance") } }
            for gesture in package.gestures { if let icon = gesture.icon { try budget.include(icon, path: path + ".gestures.\(gesture.id).appearance") } }
        }
    }
    static func validate(_ configuration: SpiraConfiguration) throws {
        try validateStoredIconBudget(profiles: configuration.profiles, presets: configuration.savedActionPresets, packages: configuration.sourcePackages)
        guard configuration.schemaVersion == SpiraConfiguration.currentSchemaVersion else {
            throw ConfigurationError.unsupportedVersion(configuration.schemaVersion)
        }
        guard configuration.profiles.filter(\.isDefault).count == 1 else {
            throw ConfigurationError.localized(.defaultProfileRequired)
        }
        guard configuration.defaultProfile.dial != nil else {
            throw ConfigurationError.localized(.dialRequired)
        }
        try LocalActionStorage.validate(configuration.profiles)
        try PackageSourceLifecycle.validate(configuration)
        try validateSavedActionPresets(configuration.savedActionPresets)
        try validateProfiles(configuration.profiles)
        for profile in configuration.profiles {
            let gestures = configuration.effectiveGestures(for: profile).filter(\.isEnabled)
            for index in gestures.indices {
                for other in gestures.indices where other > index {
                    if gestures[index].fingerCount == gestures[other].fingerCount &&
                        gestures[index].activationRect.intersects(gestures[other].activationRect) {
                        throw ConfigurationError.localized(.gestureOverlap(gestures[index], gestures[other], profile))
                    }
                }
            }
        }
    }

    static func validateSavedActionPresets(_ presets: [SavedActionPreset]) throws {
        guard Set(presets.map(\.id)).count == presets.count else {
            throw ConfigurationError.localized(.invalidActionPreset)
        }
        try validateIconBudget(presets.map(\.action))
        for preset in presets {
            guard !preset.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !preset.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  preset.action.templateSlot == nil else {
                throw ConfigurationError.localized(.invalidActionPreset)
            }
            try validate(preset.action)
        }
    }

    /// Dial validation does not require a complete Global Profile's edge assignments.
    static func validateDial(_ dial: DialConfiguration, profile: AppProfile) throws {
        try LocalActionStorage.validate([profile])
        try validateActions(dial.localActions)
        guard dial.scope.isValid, dial.scope.allows(destination: profile.bundleIdentifier) else { throw ConfigurationOperationError.invalidFormat }
        try dial.origin?.validate()
        for action in dial.localActions {
            let effective = try action.scope.combined(with: dial.scope)
            guard effective.allows(destination: profile.bundleIdentifier) else {
                throw ConfigurationControlDiagnostic(code: "restricted_destination", message: "An operation is restricted to another App.")
            }
        }
        guard case .rotary = dial.definition.operation, dial.definition.supportsPresentation,
              dial.actionIDs.count <= 5, Set(dial.actionIDs).count == dial.actionIDs.count,
              dial.actionIDs.allSatisfy({ id in dial.localActions.contains { $0.id == id && $0.capability == .oneShot } }) else {
            throw ConfigurationError.localized(.invalidDial(profile))
        }
    }

    static func validateProfiles(_ profiles: [AppProfile]) throws {
        try LocalActionStorage.validate(profiles)
        try validateActions(LocalActionStorage.actions(in: profiles))
        guard Set(profiles.map(\.id)).count == profiles.count else {
            throw ConfigurationError.localized(.duplicateProfile)
        }
        let applications = profiles.compactMap(\.bundleIdentifier)
        guard Set(applications).count == applications.count else {
            throw ConfigurationError.localized(.duplicateApplicationProfile)
        }
        for profile in profiles {
            if let dial = profile.dial { try validateDial(dial, profile: profile) }
            for binding in profile.gestureBindings {
                guard binding.scope.isValid, binding.scope.allows(destination: profile.bundleIdentifier) else { throw ConfigurationControlDiagnostic(code: "restricted_destination", message: "A gesture is restricted to another App.") }
                if let required = binding.behaviorContract.requiredForegroundBundleIdentifier,
                   let destination = profile.bundleIdentifier, destination != required {
                    throw ConfigurationControlDiagnostic(code: "unsupported_runtime_destination", message: "This gesture requires a different foreground App.")
                }
                for action in binding.localActions {
                    let effective = try action.scope.combined(with: binding.scope)
                    guard effective.allows(destination: profile.bundleIdentifier) else { throw ConfigurationControlDiagnostic(code: "restricted_destination", message: "An operation is restricted to another App.") }
                }
            }
            guard !profile.id.isEmpty else {
                throw ConfigurationError.localized(.profileIDRequired)
            }

            guard profile.isDefault == (profile.bundleIdentifier == nil),
                  profile.bundleIdentifier.map({ id in
                      id.range(of: ActionRegistry.bundleIdentifierPattern, options: .regularExpression) == id.startIndex..<id.endIndex
                  }) ?? true else { throw ConfigurationError.localized(.invalidProfileApplication) }
            for (region, setting) in profile.edges {
                guard GestureStartRegion.edges.contains(region),
                      setting.settings.map({ $0.id == region.rawValue && $0.startRegion == region }) ?? !profile.isDefault else {
                    throw ConfigurationError.localized(.invalidEdgeSlots(profile))
                }
            }
            guard Set(profile.gestureBindings.map(\.id)).count == profile.gestureBindings.count else {
                throw ConfigurationError.localized(.duplicateGesture(profile))
            }
            let regions = profile.gestureBindings.map(\.startRegion)
            guard Set(regions).count == regions.count,
                  profile.gestureBindings.allSatisfy({ GestureStartRegion.edges.contains($0.startRegion) && $0.id == $0.startRegion.rawValue }),
                  !profile.isDefault || Set(regions) == Set(GestureStartRegion.edges) else {
                throw ConfigurationError.localized(.invalidEdgeSlots(profile))
            }
            for gesture in profile.gestureBindings {
                try validate(gesture, actions: gesture.localActions)
            }
        }
    }

    private static func validateActions(_ actions: [SpiraAction]) throws {
        try validateIconBudget(actions)
        let actionIDs = actions.map(\.id)
        guard Set(actionIDs).count == actionIDs.count, !actionIDs.contains("") else {
            throw ConfigurationError.localized(.duplicateAction)
        }
        for action in actions { try validate(action) }
    }

    private static func validate(_ action: SpiraAction) throws {
        guard action.scope.isValid else { throw ConfigurationOperationError.invalidFormat }
        try action.origin?.validate()
        guard !action.id.isEmpty else { throw ConfigurationError.localized(.actionIDRequired) }
        if let title = action.title {
            guard !(title["en"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  title.allSatisfy({ !$0.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { throw ConfigurationError.localized(.actionIDRequired) }
        }
        if let slot = action.templateSlot {
            guard slot.id == action.id, slot.provider == "raycast", slot.capability == "oneShot",
                  action.type == .raycastCommand, !slot.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ConfigurationError.localized(.actionIDRequired)
            }
        }
        if let issue = action.icon.diagnostics(path: "actions.\(action.id).icon", allowEmptySymbol: true).first { throw issue }
        // Input completeness belongs to execution eligibility, not file validity.
    }

    private static func validate(_ gesture: GestureBinding, actions: [SpiraAction]) throws {
        guard gesture.triggerConfiguration == .init() else {
            throw ExtensionDiagnostic(code: "unsupported_edge_interaction", path: "behavior", message: "Edge triggers must use the fixed center.")
        }
        let mode: Int
        switch gesture.interaction.operation {
        case .staged: mode = 0
        case .continuous: mode = 1
        case .shuttle: mode = 2
        default: throw ExtensionDiagnostic(code: "unsupported_edge_interaction", path: "behavior", message: "Only windows, volume and Resolve shuttle are available on edges.")
        }
        for id in gesture.referencedActionIDs where !id.isEmpty {
            guard let action = actions.first(where: { $0.id == id }) else { continue }
            if mode == 0 && action.capability == .oneShot { continue }
            switch (mode, action.configuration) {
            case (1, .volume), (2, .keyboardShortcut): break
            default: throw ExtensionDiagnostic(code: "unsupported_edge_action", path: "behavior", message: "Edge action is unavailable for this interaction.")
            }
        }
        guard gesture.interaction.supportsPresentation else {
            throw ExtensionDiagnostic(code: "invalid_interaction_recipe", path: "behavior.presentation", message: "Unsupported presentation for this operation")
        }
        if case .rotary = gesture.interaction.operation {
            throw ExtensionDiagnostic(code: "invalid_edge_input", path: "behavior.mapping", message: "Rotation belongs to Dial")
        }
        var triggerCandidate = gesture
        try triggerCandidate.setTriggerConfiguration(gesture.triggerConfiguration)
        if gesture.triggerConfiguration.activation == .tap && gesture.armingSeconds > gesture.triggerConfiguration.tapMaximumDuration {
            throw ExtensionDiagnostic(code: "invalid_tap_duration", path: "/trigger/tapMaximumDuration", message: "Tap duration must allow the configured arming duration.")
        }
        if let zones = gesture.triggerConfiguration.tapZones {
            let rect = gesture.activationRect
            let lower = gesture.axis == .horizontal ? rect.x : rect.y
            let upper = lower + (gesture.axis == .horizontal ? rect.width : rect.height)
            if zones.contains(where: { min(upper, $0.upper) <= max(lower, $0.lower) }) {
                throw ExtensionDiagnostic(code: "tap_zone_outside_trigger", path: "/trigger/tapZones", message: "Each tap zone needs available space in the resolved trigger region.")
            }
        }
        for id in gesture.triggerActionIDs {
            guard actions.first(where: { $0.id == id })?.capability == .oneShot else {
                throw ConfigurationError.localized(.invalidGestureAction(id, gesture))
            }
        }
        guard gesture.triggerSize.isValid else {
            throw ExtensionDiagnostic(code: "invalid_trigger_size", path: "triggerSize", message: "Trigger dimensions must be finite and within supported ranges.")
        }
        guard !gesture.id.isEmpty,
              gesture.fingerCount == 1,
              gesture.startRegion.requiredAxis == gesture.axis,
              [gesture.neutralDistance, gesture.armingSeconds].allSatisfy(\.isFinite),
              (gesture.mode == .continuous ? GestureParameterRegistry.continuousNeutralRange : GestureParameterRegistry.neutralRange).contains(gesture.neutralDistance),
              GestureParameterRegistry.armingRange.contains(gesture.armingSeconds) else {
            throw ConfigurationError.localized(.invalidGeometry(gesture))
        }
        guard gesture.tuning?.isValid != false,
              (gesture.tuning != nil) == (ContinuousControlTuning.defaults(for: gesture.interaction) != nil) else {
            throw ConfigurationError.localized(.invalidSensitivity(gesture))
        }
        if case .continuous(let control) = gesture.interaction.operation {
            if let error = ExtensionValueMappingValidation.diagnostics(mapping: control.valueMapping,
                policy: control.valueMappingPolicy, presets: control.valueMappingPresets, path: "/control").first { throw error }
        }
        do {
            guard gesture.interaction == gesture.interaction.editableCopy else { throw ConfigurationOperationError.invalidFormat }
            try gesture.origin?.validate()
            let editing = gesture.editingPolicy
            if let error = ExtensionValueMappingValidation.diagnostics(mapping: editing.defaultValueMapping,
                policy: editing.valueMappingPolicy, presets: editing.valueMappingPresets, path: "/editing").first { throw error }
            if case .continuous = gesture.interaction.operation {
                if let error = gesture.valueMappingPolicy.diagnostics(from: gesture.defaultValueMapping, to: gesture.valueMapping,
                    path: "/editing/valueMapping").first { throw error }
            } else if editing.defaultValueMapping != nil || editing.valueMappingPolicy != nil || editing.valueMappingPresets != nil {
                throw ConfigurationOperationError.invalidFormat
            }
            guard !editing.allowsStructuralChanges || (editing.actionRequirements.isEmpty && editing.valueMappingPolicy == nil && editing.valueMappingPresets == nil) else {
                throw ConfigurationOperationError.invalidFormat
            }
            for (id, requirement) in editing.actionRequirements {
                guard actions.first(where: { $0.id == id })?.configuration == requirement else {
                    throw ConfigurationError.localized(.invalidGestureAction(id, gesture))
                }
            }
        }
        if case .shuttle(let control) = gesture.interaction.operation {
            guard gesture.triggerConfiguration.activation == .motion,
                  gesture.triggerConfiguration.reference == .fixed,
                  Set(control.actionIDs).count == 3 else {
                throw ConfigurationError.localized(.invalidGestureAction(control.stopActionID, gesture))
            }
            var shortcuts: [ShortcutSpec] = []
            for id in control.actionIDs {
                guard let action = actions.first(where: { $0.id == id }), action.isEnabled,
                      case .keyboardShortcut(let shortcut) = action.configuration,
                      action.isConfigured, !shortcuts.contains(where: { $0.keyCode == shortcut.keyCode && Set($0.modifiers) == Set(shortcut.modifiers) }) else {
                    throw ConfigurationError.localized(.invalidGestureAction(id, gesture))
                }
                shortcuts.append(shortcut)
            }
        }
        // Unassigned slots are valid configuration; assigned IDs must exist and fit.
        for id in gesture.negativeActionIDs + gesture.positiveActionIDs + (gesture.continuousActionID.map { [$0] } ?? []) where !id.isEmpty {
            guard let action = actions.first(where: { $0.id == id }),
                  action.capability == (gesture.mode == .continuous ? .continuous : .oneShot) else {
                throw ConfigurationError.localized(.invalidGestureAction(id, gesture))
            }
        }
        if let slots = gesture.slotBindings {
            guard Set(slots.map(\.id)).count == slots.count else { throw ConfigurationError.localized(.duplicateAction) }
            for connection in slots {
                guard !connection.id.isEmpty, connection.slot.provider == "raycast", connection.slot.capability == "oneShot",
                      !connection.slot.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      let action = actions.first(where: { $0.id == connection.actionID }), action.type == .raycastCommand,
                      !connection.negativeStages.isEmpty || !connection.positiveStages.isEmpty || connection.tapTarget == true || connection.tapZoneIDs?.isEmpty == false,
                      Set(connection.negativeStages).count == connection.negativeStages.count,
                      Set(connection.positiveStages).count == connection.positiveStages.count else {
                    throw ConfigurationError.localized(.invalidGestureAction(connection.actionID, gesture))
                }
                if case .staged(let selection) = gesture.interaction.operation {
                    guard connection.negativeStages.allSatisfy({ selection.indices.contains($0) && selection[$0].negativeActionID == connection.actionID }),
                          connection.positiveStages.allSatisfy({ selection.indices.contains($0) && selection[$0].positiveActionID == connection.actionID }) else {
                        throw ConfigurationError.localized(.invalidGestureAction(connection.actionID, gesture))
                    }
                } else if !connection.negativeStages.isEmpty || !connection.positiveStages.isEmpty {
                    throw ConfigurationError.localized(.invalidGestureAction(connection.actionID, gesture))
                }
                if connection.tapTarget == true && gesture.triggerConfiguration.tapActionID != connection.actionID {
                    throw ConfigurationError.localized(.invalidGestureAction(connection.actionID, gesture))
                }
                let zones = connection.tapZoneIDs ?? []
                guard Set(zones).count == zones.count,
                      zones.allSatisfy({ id in gesture.triggerConfiguration.tapZones?.contains { $0.id == id && $0.actionID == connection.actionID } == true }) else {
                    throw ConfigurationError.localized(.invalidGestureAction(connection.actionID, gesture))
                }
            }
        }
        if !gesture.isEnabled || !gesture.isBehaviorAvailable { return }
        if gesture.startRegion == .center && gesture.fingerCount == 1 && gesture.armingSeconds < 0.15 {
            throw ConfigurationError.localized(.centerHold)
        }
        switch gesture.mode {
        case .discrete:
            guard (1...5).contains(gesture.stageCount),
                  gesture.negativeActionIDs.count == gesture.stageCount,
                  gesture.positiveActionIDs.count == gesture.stageCount else {
                throw ConfigurationError.localized(.invalidDetents(gesture))
            }
        case .continuous: break
        }
    }
}
