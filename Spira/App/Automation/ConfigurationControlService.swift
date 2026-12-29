import Foundation
import SpiraExtensionKit
import SpiraExtensionIO

/// App-owned public configuration service. All calls are serialized on the main actor.
@MainActor final class ConfigurationControlService {
    /// Wire-only metadata; the Engine owns the sole retained candidate and expiry.
    struct PlanMetadata {
        let reviewHandle: UUID, hash: String
        var recoveryDisk: String? = nil
        var gestureTarget: ControlValue? = nil
        var gestureEdge: String? = nil
    }
    struct Plan {
        let id: String, metadata: PlanMetadata, review: ConfigurationReview
        var prepared: PreparedConfiguration { review.prepared }
        var base: String { prepared.baseRevision }
        var previous: SpiraConfiguration { prepared.previous }
        var candidate: SpiraConfiguration { prepared.candidate }
        var changes: [String] { prepared.changedPaths }
        var ids: [String: String] { prepared.resolvedIDs }
        let expires: Date
        var reviewHandle: UUID { review.handle }
        var hash: String { metadata.hash }
        var recoveryDisk: String? { metadata.recoveryDisk }
        var gestureTarget: ControlValue? { metadata.gestureTarget }
        var gestureEdge: String? { metadata.gestureEdge }
    }
    struct PreferenceReceipt { let hash: String; let response: ControlResponse; let date: Date; let previous: String }
    let store: ConfigurationStore
    let preferences: PreferenceStore
    let sessionID = UUID().uuidString
    let version: String
    let host: ControlValue
    var changed: () -> Void = {}
    var runtime: () -> ControlValue = { .object(["availability": .string("unknown")]) }
    var now: () -> Date = Date.init
    private var plans: [String: PlanMetadata] = [:]
    private var preferenceReceipts: [String: PreferenceReceipt] = [:]
    init(store: ConfigurationStore, defaults: UserDefaults = PreferenceStore.liveDefaults, version: String? = nil) {
        self.store = store; preferences = .init(defaults: defaults)
        self.version = version ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? AuthoringCompatibility.minimumHostVersion
        host = .object(["sessionID": .string(sessionID), "pid": .number(Double(ProcessInfo.processInfo.processIdentifier)),
            "appPath": .string(Bundle.main.bundlePath), "appVersion": .string(self.version),
            "buildIdentity": (try? .value(InstalledBuildIdentity.current())) ?? .object(["status": .string("unavailable")])])
    }
    private var stopped = false
    func stop() {
        stopped = true
        plans.removeAll(); preferenceReceipts.removeAll()
        store.configurationEngine.discard(owner: "control/" + sessionID)
    }
    private func validate(_ request: ControlRequest) throws {
        guard request.controlProtocolVersion == ControlProtocol.version, UUID(uuidString: request.id) != nil else {
            throw fail("invalid_request")
        }
        guard !stopped else { throw fail("unavailable") }
    }
    func handleWithDiscovery(_ request: ControlRequest) async -> ControlResponse {
        guard request.command == "app.resolve" else { return handle(request) }
        do {
            try validate(request)
            try request.arguments.fields(["query"], required: ["query"])
            let identities = await InstalledApplicationCatalog.load(store.snapshot().profiles.compactMap(\.bundleIdentifier))
            try Task.checkCancellation()
            return try resolveApplication(request, identities: identities)
        } catch {
            return .init(request: request, host: host, failure: (error as? ControlFailure) ?? fail("application_discovery_failed"))
        }
    }
    func resolveApplication(_ request: ControlRequest, identities: [InstalledApplicationIdentity]) throws -> ControlResponse {
        try validate(request)
        let values = GestureApplicationTarget.matches(try request.arguments.require("query"), installed: identities, configuration: store.snapshot())
        return .init(request: request, data: .object(["matches": try .value(values)]), host: host,
                     failure: values.count == 1 ? nil : fail(values.isEmpty ? "unknown_app" : "ambiguous_app"))
    }
    func handle(_ request: ControlRequest) -> ControlResponse {
        do {
            try validate(request)
            store.configurationEngine.now = now
            plans = plans.filter { store.configurationEngine.review($0.value.reviewHandle, owner: "control/" + sessionID) != nil }
            preferenceReceipts = preferenceReceipts.filter { now().timeIntervalSince($0.value.date) < 1800 }
            let args = request.arguments
            let command = request.command
            guard let fields = ControlCommandRegistry.fields[command] else { throw fail("unsupported_command") }
            try args.fields(fields)

            if command == "request.status" {
                let id = try args.require("requestID")
                if let uuid = UUID(uuidString: id), let status = store.configurationEngine.requestStatus(uuid, owner: "control/" + sessionID) {
                    switch status {
                    case .inProgress: throw fail("in_progress")
                    case .completed(let outcome):
                        let receipt = try outcome.get()
                        return .init(request: request, data: try .value(writeResponse(receipt, request: .init(id: id, command: "config.apply"))), revision: receipt.snapshot.revision, host: host)
                    }
                }
                guard let receipt = preferenceReceipts[id] else { throw fail("outcome_unknown") }
                return .init(request: request, data: try .value(receipt.response), host: host)
            }
            let snapshot = try store.read()
            let config = snapshot.configuration
            let revision = snapshot.revision
            func result(_ value: ControlValue, revision: String? = nil) -> ControlResponse {
                .init(request: request, data: value, revision: revision ?? snapshot.revision, host: host)
            }
            switch command {
            case "app.status":
                return result(.object(["runtime": runtime(), "configurationAvailable": .bool(snapshot.loadError == nil), "recoveryRevision": .string(try store.recoveryRevision())]))
            case "app.capabilities":
                return result(.object(["commands": ControlCommandRegistry.discovery, "operations": ControlOperationRegistry.discovery, "operationSchema": ControlOperationRegistry.schema,
                    "actions": try .value(ActionRegistry.descriptors), "limits": .object(["inputBytes": .number(2_000_000), "plans": .number(16), "planSeconds": .number(600), "receiptSeconds": .number(1800), "receipts": .number(256)])]))
            case "gesture.summary", "gesture.show":
                guard snapshot.loadError == nil else { throw fail("configuration_unavailable") }
                if command == "gesture.show" {
                    let value = try gestureState(target: args["target"], edge: args.require("edge"), in: config)
                    return result(.object(["result": envelope(status: "read", state: value, revision: revision, requestID: request.id)]))
                }
                let value: ControlValue
                if args.object["target"] == nil {
                    let profiles = config.profiles.sorted { a, b in a.isDefault ? !b.isDefault : !b.isDefault && (a.bundleIdentifier ?? "") < (b.bundleIdentifier ?? "") }
                    let items = profiles.map { p -> ControlValue in
                        .object(["id": .string(p.isDefault ? "" : p.bundleIdentifier ?? p.id), "profileID": .string(p.id),
                                 "bundleIdentifier": p.bundleIdentifier.map(ControlValue.string) ?? .null,
                                 "displayName": .string(p.bundleIdentifier.map { InstalledApplicationCatalog.displayName(for: $0) } ?? "Global"), "enabled": .bool(p.isEnabled),
                                 "customEdges": .number(Double(p.edges.values.filter { $0.settings != nil || $0.isDisabled }.count)),
                                 "dialSource": .string(p.isDefault || p.dialOverride == .inherit ? "global" : "app")])
                    }
                    value = try page(items, args: args, revision: revision)
                } else {
                    let target = try profileTarget(args["target"], in: config)
                    let requested: ConfigurationInspectionTarget = target.bundle.map(ConfigurationInspectionTarget.application) ?? .global
                    let view = try ConfigurationResolver.resolve(config, mode: .inspect(target: requested))
                    value = .object(["items": .array(try GestureStartRegion.edges.map { try gestureState(target: args["target"], edge: $0.rawValue, in: config) }),
                                     "dial": .object(["source": .string(view.dialOwnership.rawValue),
                                                      "enabled": .bool(view.dial.isEnabled), "count": .number(Double(view.dial.configuration.actionIDs.count))])])
                }
                return result(.object(["result": .object(["status": .string("read"), "current": value, "changes": .object([:]), "revision": .string(revision), "requestID": .string(request.id)])]))
            case "gesture.prepare":
                guard snapshot.loadError == nil else { throw fail("configuration_unavailable") }
                let execution = try args.require("execution")
                guard ["preview", "review", "apply"].contains(execution) else { throw fail("invalid_execution") }
                let hash = try ConfigurationControlMutation.hash(ControlValue.object(["command": .string(command), "arguments": args]))
                if execution == "apply", let receipt = try store.configurationEngine.replayRequest(id: UUID(uuidString: request.id)!, owner: "control/" + sessionID, hash: hash) {
                    return writeResponse(receipt, request: request)
                }
                guard args["expectedRevision"].string == revision else { throw fail("stale_revision") }
                let edgeName = try args.require("edge")
                guard let edge = GestureStartRegion(rawValue: edgeName), GestureStartRegion.edges.contains(edge) else { throw fail("invalid_edge") }
                let selection = try profileTarget(args["target"], in: config)
                let operation = args["operation"]
                try operation.fields(["type", "parameters"], required: ["type"])
                let type = try operation.require("type")
                switch type {
                case "enable", "disable", "inherit": try operation.fields(["type"], required: ["type"])
                case "patch": try operation.fields(["type", "parameters"], required: ["type", "parameters"])
                default: throw fail("unsupported_command")
                }
                let edit: ConfigurationPlanner.EdgeEdit
                switch type {
                case "enable": edit = .enable
                case "disable": edit = .disable
                case "inherit": edit = .inherit
                case "patch":
                    let parameters = try operation["parameters"].decode(GestureParameterPatch.self)
                    guard !parameters.values.isEmpty else { throw fail("parameters_required") }
                    edit = .patch(parameters)
                default: throw fail("unsupported_command")
                }
                let target: ConfigurationPlanner.Target = selection.bundle.map(ConfigurationPlanner.Target.application) ?? .global
                let prepared = try ConfigurationPlanner.prepareGesture(target: target, edge: edge, edit: edit, in: config,
                    catalog: { try ConfigurationControlMutation.catalog($0, hostVersion: self.version) })
                let candidate = prepared.candidate
                try checkDependencies(candidate, previous: config)
                if execution == "preview" {
                    return result(.object(["result": try gestureResult(previous: config, candidate: candidate, target: args["target"], edge: edgeName,
                        status: "preview", revision: revision, requestID: request.id)]))
                }
                if execution == "apply" {
                    let receipt = try store.configurationEngine.writeRequest(id: UUID(uuidString: request.id)!, owner: "control/" + sessionID, hash: hash,
                        prepare: { prepared }, presentation: { prepared in
                            let projection = try self.gestureResult(previous: config, candidate: prepared.candidate,
                                target: args["target"], edge: edgeName, status: prepared.candidateRevision == revision ? "unchanged" : "applied",
                                revision: prepared.candidateRevision, requestID: request.id)
                            return try JSONEncoder().encode(ControlResponse(request: request, data: .object(["result": projection]),
                                revision: prepared.candidateRevision, host: self.host, commitState: "committed"))
                        }, write: { try self.store.configurationEngine.commit($0, valid: { !Task.isCancelled && !self.stopped }) })
                    changed(); return writeResponse(receipt, request: request)
                }
                let data = try makePlan(previous: config, candidate: candidate)
                let planID = try data.require("planID")
                plans[planID]?.gestureTarget = args["target"]; plans[planID]?.gestureEdge = edgeName
                var object = data.object
                object["result"] = try gestureResult(previous: config, candidate: candidate, target: args["target"], edge: edgeName,
                    status: "preview", revision: revision, requestID: request.id)
                return result(.object(object))
            case "gesture.parameters":
                let mode = args["mode"].string
                guard mode == nil || mode == "staged" || mode == "continuous" else { throw fail("invalid_mode") }
                return result(.object(["parameters": try .value(GestureParameterRegistry.applicable(to: mode ?? "staged")),
                    "preferenceDefinitions": try .value(GesturePreferenceRegistry.definitions(mode: mode)),
                    "tuningProfiles": try .value(GestureControlCalibration.allCases.map { GestureTuningDescription(calibration: $0) }),
                    "parameterSchema": try JSONDecoder().decode(ControlValue.self, from: JSONSerialization.data(withJSONObject: GestureParameterRegistry.schema(mode: mode ?? "staged"))), "triggerSchema": try JSONDecoder().decode(ControlValue.self, from: JSONSerialization.data(withJSONObject: GestureTriggerConfiguration.centeredEdgeSchema)),
                    "valueMappingSchema": try JSONDecoder().decode(ControlValue.self, from: JSONSerialization.data(withJSONObject: ExtensionValueMapping.schema))]))
            case "package.available":
                let offers = try ConfigurationControlMutation.catalog(config, hostVersion: version).offers
                let items: [ControlValue] = offers.map { offer in
                    let state: String
                    switch offer.state { case .available: state = "available"; case .installed: state = "installed"; case .updateAvailable: state = "update-available"; case .newerInstalled: state = "newer-installed"; case .unavailable: state = "unavailable" }
                    return .object(["id": .string(offer.id), "version": .string(offer.package.manifest.version), "state": .string(state), "canImport": .bool(offer.state.canReview)])
                }
                return result(try page(items, args: args, revision: revision))
            case "config.plan":
                guard snapshot.loadError == nil else { throw fail("configuration_unavailable") }
                let input = args["input"]; try input.fields(["controlProtocolVersion", "baseRevision", "operations"], required: ["controlProtocolVersion", "baseRevision", "operations"])
                guard input["controlProtocolVersion"].number == Double(ControlProtocol.version) else { throw fail("unsupported_protocol") }
                guard input["baseRevision"].string == revision else { throw fail("stale_revision") }
                guard case .array(let operations) = input["operations"], !operations.isEmpty else { throw fail("operations_required") }
                let prepared = try store.configurationEngine.prepareBatch(ConfigurationControlMutation.decode(operations), revision: revision, hostVersion: version)
                return result(try makePlan(prepared, operationHash: ConfigurationControlMutation.hash(input)))
            case "config.discard":
                guard let plan = plans.removeValue(forKey: try args.require("planID")) else { throw fail("plan_expired") }
                store.configurationEngine.discard(plan.reviewHandle, owner: "control/" + sessionID)
                return result(.object(["discarded": .bool(true)]))
            case "config.apply":
                let hash = try ConfigurationControlMutation.hash(ControlValue.object(["command": .string(command), "arguments": args]))
                let receipt = try store.configurationEngine.writeRequest(id: UUID(uuidString: request.id)!, owner: "control/" + sessionID, hash: hash, prepare: {
                    guard let plan = self.plan(try args.require("planID")) else { throw self.fail("plan_expired") }
                    guard args["expectedRevision"].string == plan.base, revision == plan.base else {
                        self.plans.removeValue(forKey: plan.id)
                        self.store.configurationEngine.discard(plan.reviewHandle, owner: "control/" + self.sessionID)
                        throw self.fail("stale_revision")
                    }
                    if plan.recoveryDisk == nil, snapshot.loadError != nil { throw self.fail("configuration_unavailable") }
                    try self.checkDependencies(plan.candidate, previous: plan.previous)
                    return plan.prepared
                }, presentation: { prepared in
                    guard let plan = self.plan(try args.require("planID")) else { throw self.fail("plan_expired") }
                    let after = prepared.candidateRevision
                    var data: [String: ControlValue] = ["requestID": .string(request.id), "planID": .string(plan.id),
                        "beforeRevision": .string(prepared.baseRevision), "afterRevision": .string(after),
                        "outcome": .string(plan.recoveryDisk == nil && after == prepared.baseRevision ? "noop" : "applied"), "operationHash": .string(plan.hash),
                        "changedPaths": .array((plan.recoveryDisk == nil ? prepared.changedPaths : [""]).map(ControlValue.string)), "resolvedIDs": .object(prepared.resolvedIDs.mapValues(ControlValue.string))]
                    if let disk = plan.recoveryDisk { data["recoveryDiskRevision"] = .string(disk) }
                    if let target = plan.gestureTarget, let edge = plan.gestureEdge {
                        data["result"] = try self.gestureResult(previous: prepared.previous, candidate: prepared.candidate,
                            target: target, edge: edge, status: after == prepared.baseRevision ? "unchanged" : "applied", revision: after, requestID: request.id)
                    }
                    return try JSONEncoder().encode(ControlResponse(request: request, data: .object(data), revision: after, host: self.host, commitState: "committed"))
                }, write: { _ in
                    guard let plan = self.plan(try args.require("planID")) else { throw self.fail("plan_expired") }
                    let snapshot = try self.store.configurationEngine.confirm(plan.reviewHandle, owner: "control/" + self.sessionID, valid: { !Task.isCancelled && !self.stopped })
                    self.plans.removeValue(forKey: plan.id)
                    return snapshot
                })
                changed(); return writeResponse(receipt, request: request)
            case "config.undo":
                guard let id = UUID(uuidString: try args.require("requestID")),
                      case .completed(let outcome)? = store.configurationEngine.requestStatus(id, owner: "control/" + sessionID),
                      case .success(let receipt) = outcome,
                      receipt.presentation.flatMap({ try? JSONDecoder().decode(ControlResponse.self, from: $0) })?.data["recoveryDiskRevision"].string == nil,
                      args["expectedRevision"].string == revision, receipt.snapshot.revision == revision else { throw fail("undo_conflict") }
                let previous = receipt.prepared.baseRevision
                if previous == revision { return result(try makePlan(previous: config, candidate: config)) }
                guard let data = try backups().compactMap({ try? Data(contentsOf: $0) }).first(where: { (try? ConfigurationRecovery.candidate($0)).flatMap { try? ConfigurationSnapshot(configuration: $0, loadError: nil).revision } == previous }) else { throw fail("backup_unavailable") }
                return result(try makePlan(previous: config, candidate: ConfigurationRecovery.candidate(data)))
            case "config.restore", "config.recover":
                guard args["expectedRevision"].string == revision else { throw fail("stale_revision") }
                let candidate: SpiraConfiguration
                if command == "config.recover" {
                    guard snapshot.loadError != nil else { throw fail("configuration_available") }
                    if let input = args.object["input"] {
                        guard input != .null else { throw fail("invalid_recovery_input") }
                        candidate = try ConfigurationRecovery.candidate(JSONEncoder().encode(input))
                    } else { candidate = .demo }
                } else {
                    guard snapshot.loadError == nil else { throw fail("configuration_unavailable") }
                    candidate = try ConfigurationRecovery.candidate(JSONEncoder().encode(args["input"]))
                }
                let disk = command == "config.recover" ? try args.require("diskRevision") : nil
                if let disk { guard disk == (try store.recoveryRevision()) else { throw fail("stale_disk_revision") } }
                return result(try makePlan(previous: config, candidate: candidate, recoveryDisk: disk))
            case "config.export":
                switch try args.require("purpose") {
                case "private-backup":
                    guard snapshot.loadError == nil else { throw fail("configuration_unavailable") }
                    return result(try .value(config))
                default: throw fail("invalid_export_purpose")
                }
            case "backup.list", "backup.describe":
                let files = try backups()
                if command == "backup.list" { return result(try page(files.map { .object(["id": .string($0.lastPathComponent)]) }, args: args, revision: revision)) }
                guard let file = files.first(where: { $0.lastPathComponent == args["id"].string }) else { throw fail("backup_unavailable") }
                return result(try JSONDecoder().decode(ControlValue.self, from: Data(contentsOf: file)))
            case "preference.list", "preference.describe", "preference.get", "preference.set", "preference.reset", "catalog.visibility":
                let mutates = ["preference.set", "preference.reset", "catalog.visibility"].contains(command)
                let hash = try ConfigurationControlMutation.hash(ControlValue.object(["command": .string(command), "arguments": args]))
                if mutates, let receipt = preferenceReceipts[request.id] {
                    guard receipt.hash == hash else { throw fail("request_id_conflict") }; return receipt.response
                }
                let response = try preference(request)
                if mutates {
                    if preferenceReceipts.count >= 256, let oldest = preferenceReceipts.min(by: { $0.value.date < $1.value.date })?.key { preferenceReceipts.removeValue(forKey: oldest) }
                    preferenceReceipts[request.id] = .init(hash: hash, response: response, date: now(), previous: "preference")
                }
                return response
            case "diagnostic.check":
                let values = config.actions.compactMap { $0.configuration.portableDefinition }
                let dependencies = try LocalCommandDependencies.inspect(values)
                return result(.array(dependencies.map { .object(["path": .string($0.path), "kind": .string($0.kind.rawValue), "isAvailable": .bool($0.isAvailable)]) }))
            default: break
            }
            if ControlOperationRegistry.fields[command] != nil {
                var operation = args.object["input"]?.object ?? args.object
                let expected = operation.removeValue(forKey: "expectedRevision") ?? args["expectedRevision"]
                operation["id"] = operation["id"] ?? .string(request.id); operation["type"] = .string(command)
                let planned = handle(.init(id: request.id, command: "config.plan", arguments: .object(["input": .object(["controlProtocolVersion": .number(Double(ControlProtocol.version)), "baseRevision": expected, "operations": .array([.object(operation)])])])))
                return .init(request: request, data: planned.data, revision: planned.revision, host: host, failure: planned.diagnostics.first, commitState: planned.commitState)
            }
            guard snapshot.loadError == nil else { throw fail("configuration_unavailable") }
            let packages = try ConfigurationControlMutation.catalog(config, hostVersion: version).packages
            if ["profile.list", "profile.describe", "config.read"].contains(command) {
                let values = try config.profiles.map { p -> ControlValue in
                    .object(["id": .string(p.id), "bundleIdentifier": p.bundleIdentifier.map(ControlValue.string) ?? .null, "global": .bool(p.isDefault), "enabled": .bool(p.isEnabled), "edges": try .value(Dictionary(uniqueKeysWithValues: GestureStartRegion.edges.map { ($0.rawValue, p.gestureMode(for: $0).rawValue) }))])
                }
                if command == "profile.describe" { guard let value = values.first(where: { $0["id"].string == args["profileID"].string }) else { throw fail("profile_not_found") }; return result(value) }
                return result(try page(values, args: args, revision: revision))
            }
            if ["catalog.list", "catalog.describe", "package.list", "package.describe"].contains(command) {
                let values: [ControlValue]
                if command.hasPrefix("package.") {
                    values = try packages.filter { args["id"].string == nil || args["id"].string == $0.id }.map {
                        var value: [String: ControlValue] = ["id": .string($0.id), "source": try .value($0.pin), "manifest": try .value($0.package.manifest)]
                        if command == "package.describe" {
                            value["relatedSettings"] = try .value(config.relatedSettings(toPackageID: $0.id))
                        }
                        return .object(value)
                    }
                } else {
                    if command == "catalog.describe" { try args.fields(["id", "kind", "packageID"], required: ["id", "kind", "packageID"]) }
                    values = try ConfigurationControlMutation.catalogItems(.init(configuration: config, sources: .app, locale: "en", hostVersion: version), args: args, hidden: hiddenTemplates())
                }
                if command.hasSuffix("describe") { guard values.count == 1 else { throw fail("resource_not_found") }; return result(values[0]) }
                return result(try page(values, args: args, revision: revision))
            }
            if command == "preset.list" || command == "preset.describe" {
                var values = try config.savedActionPresets.map { try ControlValue.value($0) }
                if let id = args["id"].string { values = values.filter { $0["id"].string == id } }
                return result(try page(values, args: args, revision: revision))
            }
            if command.hasPrefix("gesture.") || command.hasPrefix("dial.") || command == "operation.describe" {
                guard let p = config.profiles.first(where: { $0.id == args["profileID"].string }) else { throw fail("profile_not_found") }
                if command.hasPrefix("dial.") {
                    let dial = config.dialConfiguration(for: p)
                    return result(.object(["profileID": .string(p.id), "enabled": .bool(config.dialPreview(for: p).isEnabled), "inherited": .bool(p.dial == nil), "definition": try .value(dial), "operations": try .value(dial.actionIDs.compactMap { id in config.actions.first { $0.id == id } })]))
                }
                var values: [ControlValue] = []
                for binding in config.effectiveGestures(for: p) {
                    if let edge = args["edge"].string, binding.startRegion.rawValue != edge { continue }
                    let description = try GestureConfigurationService.describe(.init(profileID: p.id, edge: binding.startRegion.rawValue), in: config)
                    values.append(.object(["edge": .string(binding.startRegion.rawValue), "mode": .string(p.gestureMode(for: binding.startRegion).rawValue), "description": try .value(description), "operations": try .value(binding.referencedActionIDs.compactMap { id in config.actions.first { $0.id == id } })]))
                }
                guard !values.isEmpty else { throw fail("binding_unavailable") }
                return result(try page(values, args: args, revision: revision))
            }
            throw fail("unsupported_command")
        } catch {
            let failure = (error as? ControlFailure) ?? (error as? ConfigurationControlDiagnostic).map { ControlFailure("control." + $0.code, path: $0.path, message: $0.message) } ?? (error as? ExtensionDiagnostic).map { ControlFailure($0.code, path: $0.path, message: $0.message) } ?? ControlFailure.decoding(error) ?? ControlFailure("control.validation_failed", message: "The operation failed validation or storage. Read the current state before retrying.")
            let uncertain = failure.code == "control.outcome_unknown"
            return .init(request: request, host: host, failure: failure, commitState: uncertain ? "unknown" : "not-committed")
        }
    }
    private func profileTarget(_ target: ControlValue, in configuration: SpiraConfiguration) throws -> (profileID: String?, bundle: String?) {
        try target.fields(["global", "bundleIdentifier", "displayName"])
        if target["global"].bool == true {
            guard target.object["bundleIdentifier"] == nil else { throw fail("ambiguous_target") }
            return (AppProfile.defaultID, nil)
        }
        let bundle = try target.require("bundleIdentifier")
        guard target.object["global"] == nil, bundle.range(of: ActionRegistry.bundleIdentifierPattern, options: .regularExpression) != nil else { throw fail("invalid_target") }
        return (configuration.profiles.first { $0.bundleIdentifier == bundle }?.id, bundle)
    }
    private func gestureState(target: ControlValue, edge: String, in configuration: SpiraConfiguration) throws -> ControlValue {
        let selection = try profileTarget(target, in: configuration)
        guard let edge = GestureStartRegion(rawValue: edge), GestureStartRegion.edges.contains(edge) else { throw fail("invalid_edge") }
        let requested: ConfigurationInspectionTarget = selection.bundle.map(ConfigurationInspectionTarget.application) ?? .global
        let state = try GestureConfigurationDescription.make(target: requested, edge: edge, configuration: configuration,
            displayName: selection.bundle.map { InstalledApplicationCatalog.displayName(for: $0) } ?? "Global")
        var value = try ControlValue.value(state).object
        // Keep daily CLI output focused on editable values and their exact native constraints.
        value.removeValue(forKey: "description")
        let parameterIDs = Set(state.description.definitions.map { $0.id.rawValue })
        value["parameters"] = try .value(state.description.values.filter { parameterIDs.contains($0.key) })
        value["parameterDefinitions"] = try .value(state.description.definitions)
        value["parameterStates"] = try .value(state.description.preferences?.parameterStates.filter { parameterIDs.contains($0.key) } ?? [:])
        value["function"] = .string(state.description.behaviorContract?.route.rawValue ?? "unavailable")
        return .object(value)
    }
    private func envelope(status: String, state: ControlValue, revision: String, requestID: String, changes: ControlValue = .object([:])) -> ControlValue {
        .object(["status": .string(status), "target": state["target"], "current": state, "changes": changes,
                 "revision": .string(revision), "requestID": .string(requestID)])
    }
    private func gestureResult(previous: SpiraConfiguration, candidate: SpiraConfiguration, target: ControlValue, edge: String,
                               status: String, revision: String, requestID: String) throws -> ControlValue {
        let before = try gestureState(target: target, edge: edge, in: previous)
        let after = try gestureState(target: target, edge: edge, in: candidate)
        var changes: [String: ControlValue] = [:]
        for field in ["source", "overrideMode", "configuredEnabled", "contentOrigin", "function"] where before[field] != after[field] {
            changes[field] = .object(["before": before[field], "after": after[field]])
        }
        for key in Set(before["parameters"].object.keys).union(after["parameters"].object.keys) where before["parameters"][key] != after["parameters"][key] {
            changes[key] = .object(["before": before["parameters"][key], "after": after["parameters"][key]])
        }
        if before["target"]["profileID"] != after["target"]["profileID"] { changes["profileID"] = .object(["before": before["target"]["profileID"], "after": after["target"]["profileID"]]) }
        var result = envelope(status: status, state: status == "preview" ? before : after, revision: revision, requestID: requestID, changes: .object(changes)).object
        if status == "preview" { result["candidate"] = after }
        return .object(result)
    }
    private func writeResponse(_ receipt: ConfigurationEngine.WriteReceipt, request: ControlRequest) -> ControlResponse {
        if let data = receipt.presentation, let response = try? JSONDecoder().decode(ControlResponse.self, from: data) { return response }
        return .init(request: request, data: .object(["requestID": .string(request.id),
            "beforeRevision": .string(receipt.prepared.baseRevision), "afterRevision": .string(receipt.snapshot.revision)]),
            revision: receipt.snapshot.revision, host: host, commitState: "committed")
    }
    private func plan(_ id: String) -> Plan? {
        guard let metadata = plans[id],
              let review = store.configurationEngine.review(metadata.reviewHandle, owner: "control/" + sessionID),
              let expires = store.configurationEngine.reviewExpiration(metadata.reviewHandle, owner: "control/" + sessionID) else { return nil }
        return Plan(id: id, metadata: metadata, review: review, expires: expires)
    }
    private func makePlan(previous: SpiraConfiguration, candidate: SpiraConfiguration, ids: [String: String] = [:], operationHash: String? = nil, recoveryDisk: String? = nil) throws -> ControlValue {
        try makePlan(ConfigurationPlanner.prepared(candidate, previous: previous, resolvedIDs: ids), operationHash: operationHash, recoveryDisk: recoveryDisk)
    }
    private func makePlan(_ prepared: PreparedConfiguration, operationHash: String? = nil, recoveryDisk: String? = nil) throws -> ControlValue {
        guard plans.count < 16 else { throw fail("busy") }
        let candidate = prepared.candidate, ids = prepared.resolvedIDs
        let before = try ConfigurationSnapshot(configuration: prepared.previous, loadError: nil)
        let after = try ConfigurationSnapshot(configuration: candidate, loadError: nil)
        let retained = try store.configurationEngine.retain(prepared, owner: "control/" + sessionID, recoveryDisk: recoveryDisk)
        let id = retained.handle.uuidString
        let metadata = PlanMetadata(reviewHandle: retained.handle, hash: operationHash ?? after.revision, recoveryDisk: recoveryDisk)
        plans[id] = metadata
        let p = Plan(id: id, metadata: metadata, review: retained, expires: store.configurationEngine.reviewExpiration(retained.handle, owner: "control/" + sessionID)!)
        let beforeValue = try JSONDecoder().decode(ControlValue.self, from: before.data)
        let afterValue = try JSONDecoder().decode(ControlValue.self, from: after.data)
        let paths = recoveryDisk == nil ? p.changes : [""]
        var data: [String: ControlValue] = ["planID": .string(p.id), "baseRevision": .string(p.base), "candidateRevision": .string(after.revision), "operationHash": .string(p.hash), "expiresAt": .number(p.expires.timeIntervalSince1970),
            "changes": .array(paths.map { .object(["path": .string($0), "before": recoveryDisk == nil ? preview(beforeValue, path: $0) : .null, "after": preview(afterValue, path: $0)]) }), "changedPaths": .array(paths.map(ControlValue.string)), "resolvedIDs": .object(ids.mapValues(ControlValue.string)), "prerequisites": .array(candidate.actions.compactMap { action in
                let requirement = ActionRegistry.descriptor(action.type).setupRequirement
                guard requirement != .none else { return nil }
                return ControlValue.object(["operationID": .string(action.id), "requirement": .string(requirement.rawValue), "availability": .string(action.isConfigured ? "not-checked" : "local-setup-required")])
            })]
        if let recoveryDisk { data["recoveryDiskRevision"] = .string(recoveryDisk) }
        return .object(data)
    }
    private func preview(_ root: ControlValue, path: String) -> ControlValue {
        let segments = path.split(separator: "/").map { String($0).replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~") }
        var value = root
        for segment in segments {
            if case .array(let xs) = value, let i = Int(segment), xs.indices.contains(i) { value = xs[i] }
            else { value = value[segment] }
        }
        if let bytes = try? JSONEncoder().encode(value), bytes.count > 4096 { return .object(["summary": .string("Large value; inspect resource details"), "bytes": .number(Double(bytes.count))]) }
        return value
    }
    private func backups() throws -> [URL] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: store.recoveryBackupDirectory.path) else { return [] }
        return try fm.contentsOfDirectory(at: store.recoveryBackupDirectory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]).filter {
            let v = try $0.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]); return v.isRegularFile == true && v.isSymbolicLink != true && ConfigurationRecovery.isRawCandidate($0)
        }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    private func checkDependencies(_ candidate: SpiraConfiguration, previous: SpiraConfiguration) throws {
        try ConfigurationEngine.validate(candidate, previous: previous)
    }

    private func page(_ values: [ControlValue], args: ControlValue, revision: String) throws -> ControlValue {
        func key(_ value: ControlValue) -> String { [value["kind"].string, value["source"]["packageID"].string, value["id"].string, value["edge"].string].compactMap { $0 }.joined(separator: "/") }
        let sorted = values.sorted { key($0) < key($1) }
        var filter = args.object; filter.removeValue(forKey: "cursor"); filter.removeValue(forKey: "limit")
        let scope = revision + "." + (try ConfigurationControlMutation.hash(ControlValue.object(["items": .array(sorted), "filter": .object(filter)])))
        let limit = args["limit"].number ?? 50
        guard limit.rounded() == limit, (1...100).contains(limit) else { throw fail("invalid_limit") }
        var offset = 0
        if let cursor = args["cursor"].string {
            let parts = cursor.split(separator: ":"); guard parts.count == 2, parts[0] == scope, let n = Int(parts[1]), n >= 0, n <= sorted.count else { throw fail("stale_cursor") }; offset = n
        }
        let end = min(offset + Int(limit), sorted.count)
        return .object(["items": .array(Array(sorted[offset..<end])), "nextCursor": end < sorted.count ? .string(scope + ":" + String(end)) : .null])
    }
    private func preference(_ request: ControlRequest) throws -> ControlResponse {
        let args = request.arguments; let command = request.command
        let allowed = AppPreference.allCases.filter { $0.isSettingsEditable && $0.controlName != nil }
        func plain(_ value: PreferenceValue) -> ControlValue {
            switch value { case .boolean(let x): .bool(x); case .number(let x): .number(x); case .text(let x): .string(x) }
        }
        func snapshot() -> ControlValue { .object(Dictionary(uniqueKeysWithValues: allowed.map { ($0.controlName!, plain(preferences.value($0))) })) }
        let revision = try ConfigurationControlMutation.hash(snapshot())
        if command == "preference.list" {
            return .init(request: request, data: .array(allowed.map { .object(["id": .string($0.controlName!), "value": plain(preferences.value($0)), "default": plain($0.defaultValue)]) }), revision: revision, host: host)
        }
        let key = command == "catalog.visibility" ? "hiddenGestureTemplates" : try args.require("key")
        guard let p = allowed.first(where: { $0.controlName == key }) else { throw fail("preference_not_editable") }
        if ["preference.set", "preference.reset", "catalog.visibility"].contains(command) {
            guard args["expectedRevision"].string == revision else { throw fail("stale_preference_revision") }
            let value: PreferenceValue
            if command == "preference.reset" { value = p.defaultValue }
            else if command == "catalog.visibility" {
                let packages = try ConfigurationControlMutation.catalog(store.snapshot(), hostVersion: version).packages
                let source = try ConfigurationControlMutation.source(args["source"], packages: packages)
                guard let definition = source.gestures.first(where: { $0.reference.gestureID == args["gestureID"].string }), let visible = args["visible"].bool else { throw fail("gesture_not_found") }
                var hidden = Set((try? JSONDecoder().decode([String].self, from: Data(preferences.text(p).utf8))) ?? [])
                if visible { hidden.remove(definition.reference.visibilityID) } else { hidden.insert(definition.reference.visibilityID) }
                value = .text(String(decoding: try JSONEncoder().encode(hidden.sorted()), as: UTF8.self))
            } else {
                switch args["value"] {
                case .bool(let v): value = .boolean(v)
                case .integer(let v): value = .number(Double(v))
                case .number(let v): value = .number(v)
                case .string(let v): value = .text(v)
                default: throw fail("invalid_preference_value")
                }
            }
            try preferences.write(value, for: p); changed()
        }
        let responseData: ControlValue
        if command == "catalog.visibility" { responseData = .object(["source": args["source"], "gestureID": args["gestureID"], "visible": args["visible"]]) }
        else { responseData = plain(preferences.value(p)) }
        return .init(request: request, data: responseData, revision: try ConfigurationControlMutation.hash(snapshot()), host: host,
            commitState: command == "preference.get" || command == "preference.describe" ? "not-started" : "committed")
    }
    private func hiddenTemplates() -> Set<String> {
        Set((try? JSONDecoder().decode([String].self, from: Data(preferences.text(.hiddenGestureTemplates).utf8))) ?? [])
    }
    private func fail(_ code: String) -> ControlFailure { ConfigurationControlMutation.fail(code) }
}
