import Foundation
import SpiraExtensionKit

/// Wire decoding, catalog projections and source-pin validation. Candidate semantics and ID allocation belong to ConfigurationPlanner.
enum ConfigurationControlMutation {
    static func catalog(_ config: SpiraConfiguration, hostVersion: String = AuthoringCompatibility.minimumHostVersion) throws -> NativeContentCatalog {
        try .init(configuration: config, sources: .app, locale: "en", hostVersion: hostVersion)
    }
    static func decode(_ operations: [ControlValue]) throws -> [ConfigurationBatchOperation] {
        try operations.map { op in
            try ControlOperationRegistry.validate(op)
            let id = try op.require("id"), type = try op.require("type")
            let profile: ConfigurationBatchOperation.Profile?
            if op.object["profile"] != nil {
                let value = op["profile"]; try value.fields(["id", "local"], path: "profile")
                guard value.object.count == 1 else { throw fail("invalid_profile_reference") }
                if let id = value["id"].string { profile = .existing(id) }
                else if let id = value["local"].string { profile = .result(id) }
                else { throw fail("invalid_profile_reference") }
            } else { profile = nil }
            func edge() throws -> GestureStartRegion {
                guard let value = GestureStartRegion(rawValue: try op.require("edge")), value != .center else { throw fail("invalid_edge") }
                return value
            }
            func policy(_ expected: String) throws {
                guard op["existing"].string == expected else { throw fail("explicit_policy_required") }
            }
            func slot() throws -> ConfigurationBatchOperation.Slot {
                let placement = try self.placement(op, profileID: "")
                return .init(edge: placement.region, slot: placement.slot)
            }
            let intent: ConfigurationBatchOperation.Intent
            switch type {
            case "profile.create": intent = .profileCreate(try op.require("bundleIdentifier"))
            case "profile.enable", "profile.disable": intent = .profileEnabled(type == "profile.enable")
            case "profile.remove": try policy("remove"); intent = .profileRemove
            case "package.import", "package.update":
                let supply: ConfigurationBatchOperation.Supply
                if let offer = op["offerID"].string {
                    guard op.object["package"] == nil else { throw fail("one_package_source_required") }
                    supply = .offer(offer)
                } else { supply = .package(try op["package"].decode(ExtensionPackage.self, path: "package")) }
                intent = .sourceStore(supply, updating: type == "package.update")
            case "package.remove":
                intent = .sourceRemove(try op.require("packageID"))
            case "gesture.apply":
                try policy("replace")
                intent = try .gesture(decodeSource(op["source"]), id: op.require("gestureID"), destination: op["destination"].decode(ConfigurationDestination.self, path: "destination"), placement: op["placement"].decode(GestureSourcePlacement.self, path: "placement"))
            case "configuration.apply":
                var parts: [String: Bool] = [:]
                guard !op["parts"].object.isEmpty else { throw fail("explicit_policy_required") }
                for (key, value) in op["parts"].object {
                    guard let choice = value.string, ["keep", "replace"].contains(choice) else { throw fail("explicit_policy_required") }
                    parts[key] = choice == "replace"
                }
                intent = try .configuration(decodeSource(op["source"]), id: op.require("configurationID"), parts: parts, destination: op["destination"].decode(ConfigurationDestination.self, path: "destination"))
            case "gesture.enable": intent = .edge(try edge(), .enable)
            case "gesture.disable": intent = .edge(try edge(), .disable)
            case "gesture.inherit": intent = .edge(try edge(), .inherit)
            case "gesture.customize": intent = .customize(try edge())
            case "gesture.replace", "gesture.structure":
                if type == "gesture.replace" { try policy("replace") }
                intent = try .structure(edge(), op["interaction"].decode(InteractionDefinition.self, path: "interaction"), replacing: type == "gesture.replace")
            case "gesture.tune":
                var presentation: InteractionDefinition.Presentation?
                if let text = op["presentation"].string {
                    guard let value = InteractionDefinition.Presentation(rawValue: text) else { throw fail("invalid_presentation") }
                    presentation = value
                }
                intent = try .tune(edge(), op.object["parameters"].map { try $0.decode(GestureParameterPatch.self, path: "parameters") },
                    op.object["trigger"].map { try $0.decode(GestureTriggerConfiguration.self, path: "trigger") },
                    op.object["valueMapping"].map { try $0.decode(ExtensionValueMapping.self, path: "valueMapping") }, presentation)
            case "dial.enable", "dial.disable": intent = .dialEnabled(type == "dial.enable")
            case "dial.reset": intent = .dialReset
            case "dial.haptic":
                guard let enabled = op["enabled"].bool else { throw fail("boolean_required") }; intent = .dialHaptic(enabled)
            case "dial.reorder": intent = .dialReorder(try op["itemIDs"].decode([String].self))
            case "dial.remove": intent = .dialRemove(try op.require("itemID"))
            case "dial.set":
                try policy("replace")
                guard case .array(let values) = op["operations"], values.count <= 5 else { throw fail("invalid_dial") }
                intent = .dialSet(try values.map { value in
                    try value.fields(["action", "source", "operationID", "actionID", "presetID"])
                    return try decodeAction(value)
                })
            case "dial.insert": intent = .dialInsert(try decodeAction(op), before: op["before"].string)
            case "operation.remove": try policy("remove"); intent = .remove(try slot())
            case "operation.set", "gesture.assign", "preset.apply":
                intent = try .place(slot(), decodeAction(op), replacing: op["existing"].string == "replace")
            case "preset.save": intent = try .presetSave(op.require("name"), decodeAction(op))
            case "preset.rename": intent = try .presetRename(op.require("presetID"), op.require("name"))
            case "preset.remove": try policy("remove"); intent = .presetRemove(try op.require("presetID"))
            default: throw fail("unsupported_operation")
            }
            return .init(id: id, profile: profile, intent: intent)
        }
    }
    static func decodeSource(_ value: ControlValue) throws -> ConfigurationBatchOperation.Source {
        if value.object["local"] != nil {
            try value.fields(["local"], required: ["local"], path: "source")
            return .result(try value.require("local"))
        }
        try value.fields(["packageID", "packageVersion", "contentHash"], required: ["packageID", "packageVersion", "contentHash"], path: "source")
        return try .current(packageID: value.require("packageID"), version: value.require("packageVersion"), hash: value.require("contentHash"))
    }
    static func decodeAction(_ input: ControlValue) throws -> ConfigurationBatchOperation.Action {
        let selectors = ["action", "source", "actionID", "presetID"].filter { input.object[$0] != nil }
        guard selectors.count == 1 else { throw fail("one_operation_source_required") }
        if input.object["source"] != nil { return try .source(decodeSource(input["source"]), operationID: input.require("operationID")) }
        if let id = input["actionID"].string { return .local(id) }
        if let id = input["presetID"].string { return .preset(id) }
        let value = input["action"]; try value.fields(["name", "title", "configuration", "isEnabled"], required: ["name", "configuration"], path: "action")
        guard value.object["isEnabled"] == nil || value["isEnabled"].bool != nil else { throw fail("boolean_required") }
        var action = try SpiraAction(id: "", name: value.require("name"), configuration: value["configuration"].decode(ActionConfiguration.self, path: "configuration"), isEnabled: value["isEnabled"].bool ?? true)
        if value.object["title"] != nil { action.title = try value["title"].decode([String: String].self, path: "title") }
        return .value(action)
    }
    static func source(_ ref: ControlValue, packages: [NativeContentPackage]) throws -> NativeContentPackage {
        try ref.fields(["packageID", "packageVersion", "contentHash"], required: ["packageID", "packageVersion", "contentHash"])
        guard let p = packages.first(where: { $0.id == ref["packageID"].string }) else { throw fail("source_unavailable") }
        guard p.package.manifest.version == ref["packageVersion"].string,
              try hash(p.package) == ref["contentHash"].string else { throw fail("source_changed") }; return p
    }
    static func hash(_ package: ExtensionPackage) throws -> String {
        ConfigurationSnapshot.revision(for: try package.canonicalContentData())
    }
    static func catalogItems(_ catalog: NativeContentCatalog, args: ControlValue, hidden: Set<String>) throws -> [ControlValue] {
        guard args.object.values.allSatisfy({ $0 != .null }) else { throw fail("invalid_catalog_filter") }
        for field in ["kind", "packageID", "gestureType", "id", "cursor"] where args.object[field] != nil {
            guard args[field].string?.isEmpty == false else { throw fail("invalid_catalog_filter") }
        }
        let kind = args["kind"].string
        guard kind == nil || ["operation", "gesture", "configuration"].contains(kind!) else { throw fail("invalid_content_kind") }
        let gestureType = args["gestureType"].string
        guard gestureType == nil || ["edge", "dial"].contains(gestureType!) else { throw fail("invalid_gesture_type") }
        let placement = try args.object["placement"].map { try $0.decode(GestureSourcePlacement.self, path: "placement") }
        let destination = try args.object["destination"].map { try $0.decode(ConfigurationDestination.self, path: "destination") }
        guard (gestureType == nil && placement == nil) || kind == "gesture",
              destination == nil || kind == "gesture" || kind == "configuration" else { throw fail("invalid_catalog_filter") }
        if let gestureType, let placement {
            guard (gestureType == "dial") == (placement == .dial) else { throw fail("invalid_catalog_filter") }
        }
        var values: [ControlValue] = []
        for package in catalog.packages where args["packageID"].string == nil || args["packageID"].string == package.id {
            let pin = try ControlValue.value(package.pin)
            if kind == nil || kind == "operation" {
                for operation in package.package.manifest.operations { values.append(.object(["id": .string(operation.id), "kind": .string("operation"), "source": pin, "definition": try .value(operation)])) }
            }
            if kind == nil || kind == "gesture" {
                for gesture in package.gestures {
                    if let gestureType, gesture.definition.type.rawValue != gestureType { continue }
                    if let destination, !gesture.allows(destination) { continue }
                    if let placement {
                        switch placement { case .dial: if !gesture.isDial { continue }
                        case .edge(let edge): if gesture.isDial || !gesture.supports(edge) { continue } }
                    }
                    values.append(.object(["id": .string(gesture.reference.gestureID), "kind": .string("gesture"), "source": pin, "definition": try .value(gesture.definition), "visible": .bool(!hidden.contains(gesture.reference.visibilityID))]))
                }
            }
            if kind == nil || kind == "configuration" {
                for configuration in package.configurations {
                    if let destination {
                        let projection = package.application(for: configuration)
                        guard PackageConfigurationPlanner.allows(projection, destination: destination, definitions: package.gestures) else { continue }
                    }
                    values.append(.object(["id": .string(configuration.id), "kind": .string("configuration"), "source": pin, "definition": try .value(configuration.definition)]))
                }
            }
        }
        if let id = args["id"].string { values.removeAll { $0["id"].string != id } }
        return values
    }
    static func hash<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]; return ConfigurationSnapshot.revision(for: try encoder.encode(value))
    }
    static func placement(_ op: ControlValue, profileID: String) throws -> ActionPlacement {
        let v = op["slot"]; try v.fields(["kind", "index", "negative", "role", "id"], path: "slot")
        let slot: ActionPlacement.Slot
        switch try v.require("kind") {
        case "dial": slot = .dial(v["id"].string)
        case "continuous": slot = .continuous
        case "stage": guard let n = v["index"].number, n.rounded() == n, (0...64).contains(n), let negative = v["negative"].bool else { throw fail("invalid_stage") }; slot = .stage(Int(n), negative: negative)
        case "tap": slot = .tap(v["id"].string)
        case "template": slot = .template(try v.require("id"))
        case "shuttle":
            switch try v.require("role") { case "reverse": slot = .shuttle(.reverse); case "stop": slot = .shuttle(.stop); case "forward": slot = .shuttle(.forward); default: throw fail("invalid_shuttle_role") }
        default: throw fail("invalid_placement")
        }
        let region = op["edge"].string.flatMap(GestureStartRegion.init(rawValue:))
        if case .dial = slot {} else { guard let region, region != .center else { throw fail("edge_required") } }
        return .init(profileID: profileID, region: region, slot: slot)
    }
    static func fail(_ code: String) -> ControlFailure { .init("control." + code, message: code.replacingOccurrences(of: "_", with: " ")) }
}
