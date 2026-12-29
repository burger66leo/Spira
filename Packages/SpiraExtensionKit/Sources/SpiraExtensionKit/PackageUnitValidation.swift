import Foundation

/// One admission owner for loaded and packed source content.
enum PackageUnitValidation {
    static func validate(_ package: ExtensionPackage) -> [ExtensionDiagnostic] {
        var issues: [ExtensionDiagnostic] = []
        func issue(_ code: String, _ path: String, _ message: String) { issues.append(.init(code: code, path: path, message: message)) }
        func text(_ s: String) -> Bool { !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        func localized(_ values: [String: String], _ path: String) {
            if !text(values["en"] ?? "") { issue("missing_english", path + ".en", "English text is required.") }
            for (locale, value) in values where locale.isEmpty || !text(value) { issue("empty_translation", path + "." + locale, "Locale and text must be nonempty.") }
        }
        func localID(_ id: String, _ path: String) { if !ExtensionPackageValidator.validLocalID(id) { issue("invalid_content_id", path, "Use a stable local identifier.") } }
        let m = package.manifest
        if m.formatVersion != ActionRegistry.currentPackageVersion { issue("unsupported_format_version", "manifest.formatVersion", "Only package format \(ActionRegistry.currentPackageVersion) is supported.") }
        if m.apiVersion != ActionRegistry.currentPackageVersion { issue("unsupported_api_version", "manifest.apiVersion", "API must match the current package format.") }
        if !m.scope.isValid { issue("invalid_execution_scope", "manifest.scope", "Use universal or a nonempty set of exact App identifiers.") }
        if !ExtensionPackageValidator.validPackageID(m.id) { issue("invalid_package_id", "manifest.id", "Use a lowercase reverse-domain package identifier.") }
        if SemanticVersion(m.version) == nil { issue("invalid_version", "manifest.version", "Use a semantic package version.") }
        if let required = SemanticVersion(m.minimumHostVersion), let floor = SemanticVersion(AuthoringCompatibility.minimumHostVersion), required >= floor {} else {
            issue("invalid_host_version", "manifest.minimumHostVersion", "Declare the format's minimum App version or later.")
        }
        for (key, value) in [("author", m.author), ("license", m.license)] where !text(value) { issue("empty_field", "manifest." + key, "A nonempty value is required.") }
        localized(m.title, "manifest.title"); if let summary = m.summary { localized(summary, "manifest.summary") }
        if m.guide.isEmpty { issue("missing_guide", "manifest.guide", "Provide Markdown in at least one language.") }
        for (locale, value) in m.guide.sorted(by: { $0.key < $1.key }) where !text(locale) || !text(value) {
            issue("empty_translation", "manifest.guide." + locale, "Locale and Markdown must be nonempty.")
        }
        if m.operations.isEmpty && package.gestures.isEmpty { issue("empty_content", "manifest", "Declare operations or gestures.") }
        if m.operations.count > 1024 || m.gestures.count > 256 || package.gestures.count > 256 || m.configurations.count > 64 { issue("package_too_large", "manifest", "Content exceeds package limits.") }
        if m.gestures.count != package.gestures.count { issue("gesture_count_mismatch", "gestures", "Gesture definitions must correspond to manifest paths.") }
        var paths = Set<String>()
        for (i, path) in m.gestures.enumerated() {
            if !ExtensionPackageValidator.validGesturePath(path) { issue("unsafe_path", "manifest.gestures.\(i)", "Use a safe relative gesture JSON path.") }
            if !paths.insert(path).inserted { issue("duplicate_path", "manifest.gestures.\(i)", "Gesture paths must be unique.") }
        }
        var actions: [String: ExtensionAction] = [:]
        for (i, action) in m.operations.enumerated() {
            let p = "manifest.operations.\(i)"; localID(action.id, p + ".id")
            if actions.updateValue(action, forKey: action.id) != nil { issue("duplicate_operation_id", p + ".id", "Operation IDs must be unique.") }
            issues += action.contentDiagnostics(path: p)
        }
        var byID: [String: ExtensionGesture] = [:]
        for (i, gesture) in package.gestures.enumerated() {
            let p = "gestures.\(i)"; localID(gesture.id, p + ".id")
            if byID.updateValue(gesture, forKey: gesture.id) != nil { issue("duplicate_gesture_id", p + ".id", "Gesture IDs must be unique.") }
            localized(gesture.title, p + ".title"); localized(gesture.summary, p + ".summary")
            func reference(_ id: String, _ path: String, continuous: Bool, dial: Bool = false, shuttle: Bool = false) {
                guard let action = actions[id] else { issue("invalid_action_reference", path, "Reference an operation declared in this package."); return }
                let surface = shuttle ? "edgeShuttle" : dial ? "dial" : continuous ? "edgeContinuous" : "edgeStage"
                let eligible = ActionKind(rawValue: action.configuration.type).map { ActionRegistry.descriptor($0).eligibleSurfaces.contains(surface) } ?? false
                if !eligible || action.configuration.isContinuous != continuous { issue("capability_mismatch", path, "Operation capability does not match its gesture.") }
                let unbound: Bool
                if case .needsLocalSetup("raycastCommand") = action.configuration { unbound = true } else { unbound = false }
                if (!action.isEnabled && (!unbound || dial)) || (dial && (action.slot != nil || unbound)) { issue("disabled_action_reference", path, "This gesture requires enabled configured operations.") }
            }
            switch gesture.definition {
            case .dial(let dial):
                if dial.operationIDs.isEmpty || dial.operationIDs.count > 5 || Set(dial.operationIDs).count != dial.operationIDs.count { issue("invalid_dial", p + ".definition.operationIDs", "Use one through five distinct operations.") }
                for (j, id) in dial.operationIDs.enumerated() { reference(id, p + ".definition.operationIDs.\(j)", continuous: false, dial: true) }
            case .edge(let edge):
                let q = p + ".definition"
                if !["windows", "volume", "brightness", "automation"].contains(edge.category) { issue("invalid_category", q + ".category", "Unsupported category.") }
                if let axis = edge.axis, !["horizontal", "vertical"].contains(axis) { issue("invalid_axis", q + ".axis", "Unsupported axis.") }
                if !edge.interaction.supportsPresentation { issue("invalid_interaction_recipe", q + ".interaction", "Unsupported presentation.") }
                switch edge.interaction.operation {
                case .staged(let stages):
                    if stages.isEmpty || stages.count > 5 { issue("invalid_stages", q + ".interaction.stages", "Use one through five stages.") }
                    for (j, stage) in stages.enumerated() {
                        let sp = q + ".interaction.stages.\(j)"
                        reference(stage.negativeActionID, sp + ".negativeActionID", continuous: false)
                        reference(stage.positiveActionID, sp + ".positiveActionID", continuous: false)
                    }
                case .continuous(let control):
                    let cp = q + ".interaction.control"
                    reference(control.actionID ?? "", cp + ".actionID", continuous: true)
                    if let action = actions[control.actionID ?? ""], case .volume = action.configuration {} else { issue("unsupported_edge_action", cp, "Continuous edges support system volume only.") }
                    issues += ExtensionValueMappingValidation.diagnostics(mapping: control.valueMapping, policy: control.valueMappingPolicy, presets: control.valueMappingPresets, path: cp)
                case .shuttle(let control):
                    let cp = q + ".interaction.control"
                    let required = GestureBehaviorContract(route: .shuttleControl).requiredForegroundBundleIdentifier!
                    if !m.scope.allows(foreground: required) { issue("unsupported_runtime_scope", "manifest.scope", "Resolve Shuttle requires a scope that permits Resolve.") }
                    var shortcuts = Set<String>()
                    for id in control.actionIDs {
                        reference(id, cp, continuous: false, shuttle: true)
                        if case .keyboardShortcut(let shortcut)? = actions[id]?.configuration {
                            shortcuts.insert(String(shortcut.keyCode) + ":" + shortcut.modifiers.map(\.rawValue).sorted().joined(separator: ","))
                        } else { issue("capability_mismatch", cp, "Shuttle requires keyboard shortcuts.") }
                    }
                    if Set(control.actionIDs).count != 3 || shortcuts.count != 3 { issue("invalid_shuttle_commands", cp, "Use three distinct physical shortcuts.") }
                case .rotary: issue("unsupported_edge_interaction", q + ".interaction", "Rotary selection belongs to Dial.")
                }
            }
        }
        var configurations = Set<String>()
        for (i, configuration) in m.configurations.enumerated() {
            let p = "manifest.configurations.\(i)"; localID(configuration.id, p + ".id")
            if !configurations.insert(configuration.id).inserted { issue("duplicate_configuration_id", p + ".id", "Configuration IDs must be unique.") }
            localized(configuration.title, p + ".title"); localized(configuration.summary, p + ".summary")
            if configuration.edges.isEmpty && configuration.dialGestureID == nil { issue("empty_configuration", p, "Arrange at least one gesture.") }
            if configuration.edges.count > 4 || Set(configuration.edges.map(\.region)).count != configuration.edges.count { issue("invalid_configuration_edges", p + ".edges", "Use at most four distinct edges.") }
            for (j, placement) in configuration.edges.enumerated() {
                let q = p + ".edges.\(j)"
                if !["top", "bottom", "left", "right"].contains(placement.region) { issue("invalid_configuration_edge", q + ".region", "Unsupported edge.") }
                guard let gesture = byID[placement.gestureID] else { issue("missing_configuration_gesture", q + ".gestureID", "Reference a gesture in this package."); continue }
                guard case .edge(let edge) = gesture.definition else { issue("gesture_kind_mismatch", q + ".gestureID", "This position requires an Edge gesture."); continue }
                let axis = ["top", "bottom"].contains(placement.region) ? "horizontal" : "vertical"
                if let authored = edge.axis, authored != axis { issue("configuration.axis_mismatch", q, "Gesture axis must match the selected edge.") }
            }
            if let id = configuration.dialGestureID {
                if let gesture = byID[id], case .dial = gesture.definition {} else { issue("gesture_kind_mismatch", p + ".dialGestureID", "Reference a Dial gesture in this package.") }
            }
        }
        var budget = ExtensionIconBudget()
        do {
            if let icon = m.icon { try budget.include(icon, path: "manifest.icon") }
            for (i, action) in m.operations.enumerated() { if let value = action.icon { try budget.include(value, path: "manifest.operations.\(i).icon") } }
            for (i, gesture) in package.gestures.enumerated() { if let value = gesture.icon { try budget.include(value, path: "gestures.\(i).icon") } }
        } catch let error as ExtensionDiagnostic { issues.append(error) } catch { issue("invalid_appearance", "manifest", "Invalid stored appearance.") }
        if issues.isEmpty {
            do {
                if try JSONEncoder().encode(package).count > 8 * 1024 * 1024 { issue("package_too_large", "package", "Resolved source JSON must not exceed 8 MiB.") }
            } catch { issue("invalid_package", "package", "Source content cannot be encoded.") }
        }
        return issues.sorted { $0.path == $1.path ? $0.code < $1.code : $0.path < $1.path }
    }
}
