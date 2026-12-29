#if SPIRA_APP_CLI || !SPIRA_AUTHOR_SDK
import Foundation
import Darwin
import SpiraExtensionKit
import SpiraControlClient

/// Daily configuration UX over the App-owned transaction service.
enum NativeGestureCommands {
    static let usage = """
    spira gesture list [--app NAME_OR_BUNDLE | --global] [--limit N] [--cursor CURSOR] [--json]
    spira gesture show (--app NAME_OR_BUNDLE | --global) --edge EDGE [--json]
    spira gesture set (--app NAME_OR_BUNDLE | --global) --edge EDGE PARAMETERS [--preview | --yes] [--json]
    spira gesture enable|disable|inherit (--app NAME_OR_BUNDLE | --global) --edge EDGE [--preview | --yes] [--json]
    spira gesture apply --package-id ID --gesture-id ID (--edge EDGE | --dial) (--app NAME_OR_BUNDLE | --global) [--preview | --yes] [--json]
    spira package apply-configuration --package-id ID --configuration-id ID --parts JSON_FILE (--app NAME_OR_BUNDLE | --global) [--preview | --yes] [--json]
    spira request status REQUEST_ID [--host-app APP_PATH] [--json]
    Read parameter discovery: spira gesture parameters [--mode staged|continuous] [--json]
    PARAMETERS: --arming-seconds NUMBER, --speed NUMBER, --neutral-distance FRACTION,
                --region-depth FRACTION,
                --region-span FRACTION, --haptic-enabled true|false, --freeze-pointer true|false
    Interactive terminals confirm changes once. Noninteractive calls apply directly.
    --preview does not save. --yes explicitly skips terminal confirmation.
    --host-app APP_PATH selects a development host; bundled CLI requires its containing App.
    The selected Spira App must be running.
    """
    /// The daily parser owns only these commands; other registered gesture commands
    /// use the existing control parser and its wire-shaped arguments.
    static let commandNames: Set<String> = [
        "gesture.list", "gesture.show", "gesture.set", "gesture.enable", "gesture.disable",
        "gesture.inherit", "gesture.apply", "package.apply-configuration", "request.status"
    ]
    static var discovery: [[String: Any]] {
        commandNames.sorted().map { name in
            ["name": name, "command": "spira " + name.replacingOccurrences(of: ".", with: " "),
             "argumentStyle": "daily", "help": "spira gesture --help", "requiresRunningHost": true,
             "commonOptions": ["--json", "--host-app"], "hostSelection": "Containing App for bundled CLI; --host-app or /Applications/Spira.app for development.",
             "responseProfile": name == "request.status" ? "receipt (or historical gesture)" :
                ["gesture.apply", "package.apply-configuration"].contains(name) ? "sourceApplication" : "gesture"]
        }
    }
    static func handles(_ args: [String]) -> Bool {
        let name = args.prefix(2).joined(separator: ".")
        if commandNames.contains(name) { return true }
        // Keep daily usage errors/help, while allowing known control commands through.
        return args.first == "gesture" && (args.count < 2 || args[1] == "--help" || ControlCommandRegistry.fields[name] == nil)
    }
    static func run(_ args: [String]) -> Int32 {
        let json = args.contains("--json")
        var dispatched = false
        var requestID = UUID().uuidString
        var host: ControlValue = .null
        var selectedHost: String?
        func emitWithHost(_ value: ControlValue, json: Bool, commitState: String = "not-started") {
            emit(value, json: json, commitState: commitState, host: host)
        }
        do {
            if args.contains("--help") || args.count == 1 { print(usage); return 0 }
            guard args.count >= 2 else { throw invalid("Supply a command.") }
            let group = args[0], verb = args[1]
            let reads = ["list", "show"]
            let mutations = ["set", "enable", "disable", "inherit", "apply"]
            guard (group == "gesture" && (reads + mutations).contains(verb)) || (group == "package" && verb == "apply-configuration") || (group == "request" && verb == "status") else {
                throw invalid("Unknown command. Use gesture list/show/set/enable/disable/inherit.")
            }
            var flags: [String: String] = [:]; var switches = Set<String>(); var seen = Set<String>(); var positional: [String] = []
            let bools: Set<String> = ["--global", "--json", "--yes", "--preview", "--dial"]
            let valueFlags: Set<String> = ["--arming-seconds", "--app", "--edge", "--speed", "--neutral-distance", "--region-depth", "--region-span", "--haptic-enabled", "--freeze-pointer", "--package-id", "--gesture-id", "--configuration-id", "--parts", "--limit", "--cursor", "--host-app"]
            var i = 2
            while i < args.count {
                let flag = args[i]
                if !flag.hasPrefix("--") { positional.append(flag); i += 1; continue }
                guard seen.insert(flag).inserted else { throw invalid("Duplicate option: \(flag).") }
                if bools.contains(flag) { switches.insert(flag); i += 1; continue }
                guard valueFlags.contains(flag), i + 1 < args.count, !args[i + 1].hasPrefix("--") else { throw invalid("Unknown option or missing value: \(flag).") }
                flags[flag] = args[i + 1]; i += 2
            }
            guard !(switches.contains("--yes") && switches.contains("--preview")), !(flags["--app"] != nil && switches.contains("--global")) else { throw invalid("Conflicting options.") }
            let parameterIDs = ["--arming-seconds": "armingSeconds", "--speed": "speed", "--neutral-distance": "neutralDistance", "--region-depth": "regionDepth", "--region-span": "regionSpan", "--haptic-enabled": "hapticEnabled", "--freeze-pointer": "freezePointer"]
            var parameters: [String: ControlValue] = [:]
            for (flag, name) in parameterIDs where flags[flag] != nil {
                let raw = flags[flag]!
                if flag == "--haptic-enabled" || flag == "--freeze-pointer" {
                    guard raw == "true" || raw == "false" else { throw invalid("\(flag) requires true or false.") }; parameters[name] = .bool(raw == "true")
                } else {
                    guard let number = Double(raw), number.isFinite else { throw invalid("\(flag) requires a finite number.") }; parameters[name] = .number(number)
                }
            }
            let sourceApplication = verb == "apply" || verb == "apply-configuration"
            let mutation = sourceApplication || (group == "gesture" && mutations.contains(verb))
            if !mutation, switches.contains("--yes") || switches.contains("--preview") { throw invalid("Confirmation options apply only to writes.") }
            if verb != "set", !parameters.isEmpty { throw invalid("Parameters belong to gesture set.") }
            if verb != "list", flags["--limit"] != nil || flags["--cursor"] != nil { throw invalid("Pagination applies only to lists.") }
            if group != "request", !positional.isEmpty { throw invalid("Use named App and edge options.") }
            selectedHost = flags["--host-app"]
            let hostPath = try ControlCommands.hostPath(selectedHost)
            func call(_ command: String, _ values: [String: ControlValue] = [:], id: String = UUID().uuidString) throws -> ControlResponse {
                let response = try ControlSocket.perform(.init(id: id, command: command, arguments: .object(values)), appPath: hostPath)
                host = response.host
                if !response.ok { throw Rejected(response: response) }
                return response
            }
            if group == "request" {
                guard positional.count == 1, UUID(uuidString: positional[0]) != nil, seen.isSubset(of: ["--json", "--host-app"]) else { throw invalid("Supply one request UUID, optionally --json and --host-app.") }
                requestID = positional[0]
                let response = try call("request.status", ["requestID": .string(positional[0])])
                let historical = response.data
                let result = historical["data"]["result"]
                if !result.object.isEmpty { emitWithHost(result, json: json, commitState: historical["commitState"].string ?? "unknown") }
                else {
                    emitWithHost(.object(["status": .string("read"), "responseProfile": .string("receipt"), "current": historical,
                        "revision": historical["revision"], "requestID": .string(positional[0])]), json: json,
                        commitState: historical["commitState"].string ?? "unknown")
                }
                return 0
            }
            var target: ControlValue?
            if let query = flags["--app"] {
                let resolved = try call("app.resolve", ["query": .string(query)])
                guard let identity = resolved.data["matches"].array.first else { throw invalid("No matching App.") }
                target = .object(["bundleIdentifier": identity["bundleIdentifier"], "displayName": identity["name"]])
            } else if switches.contains("--global") { target = .object(["global": .bool(true)]) }
            let edge = flags["--edge"]
            if let edge, !["top", "bottom", "left", "right"].contains(edge) { throw invalid("Edge must be top, bottom, left or right.") }
            if group == "gesture", verb == "list", edge != nil { throw invalid("Use gesture show to inspect one edge.") }
            if !sourceApplication && verb != "list" { guard edge != nil else { throw invalid("Supply --edge.") } }
            if (group == "gesture" || sourceApplication), verb != "list" { guard target != nil else { throw invalid("Supply --app or --global.") } }
            if verb == "inherit", switches.contains("--global") { throw invalid("Global cannot inherit.") }
            if sourceApplication {
                let allowed: Set<String> = verb == "apply"
                    ? ["--app", "--global", "--edge", "--dial", "--package-id", "--gesture-id", "--preview", "--yes", "--json", "--host-app"]
                    : ["--app", "--global", "--package-id", "--configuration-id", "--parts", "--preview", "--yes", "--json", "--host-app"]
                guard seen.isSubset(of: allowed), let packageID = flags["--package-id"], let target else { throw invalid("Supply the source package and destination.") }
                let destination: ControlValue = switches.contains("--global") ? .object(["kind": .string("global")])
                    : .object(["kind": .string("application"), "bundleIdentifier": target["bundleIdentifier"]])
                let idKey = verb == "apply" ? "--gesture-id" : "--configuration-id"
                guard let contentID = flags[idKey] else { throw invalid("Supply " + idKey + ".") }
                let described = try call("catalog.describe", ["kind": .string(verb == "apply" ? "gesture" : "configuration"), "packageID": .string(packageID), "id": .string(contentID)])
                guard let revision = described.revision else { throw invalid("The App returned no configuration revision.") }
                var operation: [String: ControlValue] = ["id": .string("apply"), "type": .string(verb == "apply" ? "gesture.apply" : "configuration.apply"),
                    "source": described.data["source"], "destination": destination]
                if verb == "apply" {
                    guard (edge != nil) != switches.contains("--dial") else { throw invalid("Choose --edge or --dial.") }
                    operation["gestureID"] = .string(contentID); operation["existing"] = .string("replace")
                    operation["placement"] = edge.map { .object(["kind": .string("edge"), "edge": .string($0)]) } ?? .object(["kind": .string("dial")])
                } else {
                    guard let path = flags["--parts"] else { throw invalid("Supply --parts JSON_FILE.") }
                    operation["configurationID"] = .string(contentID)
                    operation["parts"] = try ControlCommands.readJSON(path, option: "--parts")
                }
                try ControlOperationRegistry.validate(.object(operation))
                let planned = try call("config.plan", ["input": .object(["controlProtocolVersion": .number(Double(ControlProtocol.version)), "baseRevision": .string(revision), "operations": .array([.object(operation)])])])
                var review = planned.data.object; review["status"] = .string("preview")
                review["responseProfile"] = .string("sourceApplication")
                review["requestID"] = .string(planned.requestID); review["revision"] = .string(revision)
                if switches.contains("--preview") {
                    _ = try? call("config.discard", ["planID": planned.data["planID"]])
                    emitWithHost(.object(review), json: json); return 0
                }
                if isatty(STDIN_FILENO) != 0 && !switches.contains("--yes") {
                    guard isatty(STDERR_FILENO) != 0 else { throw invalid("Confirmation needs terminal stderr; use --yes or --preview.") }
                    FileHandle.standardError.write(Data((String(decoding: try JSONEncoder().encode(planned.data), as: UTF8.self) + "\nApply these changes? [y/N] ").utf8))
                    guard let answer = readLine(), ["y", "yes"].contains(answer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) else {
                        _ = try? call("config.discard", ["planID": planned.data["planID"]])
                        review["status"] = .string("cancelled")
                        emitWithHost(.object(review), json: json, commitState: "not-committed"); return 3
                    }
                }
                requestID = UUID().uuidString; dispatched = true
                let response = try call("config.apply", ["planID": planned.data["planID"], "expectedRevision": .string(revision)], id: requestID)
                dispatched = false
                var result = response.data.object
                result["status"] = .string(response.data["outcome"].string == "noop" ? "unchanged" : "applied")
                result["responseProfile"] = .string("sourceApplication")
                result["requestID"] = .string(response.requestID)
                result["revision"] = response.revision.map(ControlValue.string) ?? .null
                emitWithHost(.object(result), json: json, commitState: response.commitState); return 0
            }
            guard seen.isDisjoint(with: ["--package-id", "--gesture-id", "--configuration-id", "--parts", "--dial"]) else { throw invalid("Source options belong to gesture apply or package apply-configuration.") }
            var query: [String: ControlValue] = [:]
            if let target { query["target"] = target }
            if let edge { query["edge"] = .string(edge) }
            if let cursor = flags["--cursor"] { query["cursor"] = .string(cursor) }
            if let raw = flags["--limit"] {
                guard let limit = Int(raw), (1...100).contains(limit) else { throw invalid("Limit must be 1 through 100.") }; query["limit"] = .number(Double(limit))
            }
            if !mutation {
                let command = verb == "show" ? "gesture.show" : "gesture.summary"
                emitWithHost(try call(command, query).data["result"], json: json)
                return 0
            }
            var operation: [String: ControlValue] = ["type": .string(verb)]
            if verb == "set" {
                guard !parameters.isEmpty else { throw invalid("Supply parameter updates.") }
                operation = ["type": .string("patch"), "parameters": .object(parameters)]
            }
            let observed = try call("gesture.show", ["target": target!, "edge": .string(edge!)])
            guard let revision = observed.revision else { throw invalid("The App returned no configuration revision.") }
            let previewOnly = switches.contains("--preview")
            let needsConfirmation = !previewOnly && isatty(STDIN_FILENO) != 0 && !switches.contains("--yes")
            requestID = UUID().uuidString
            dispatched = !previewOnly && !needsConfirmation
            let planned = try call("gesture.prepare", ["target": target!, "edge": .string(edge!), "operation": .object(operation), "expectedRevision": .string(revision),
                "execution": .string(previewOnly ? "preview" : needsConfirmation ? "review" : "apply")], id: requestID)
            dispatched = false
            if !previewOnly && !needsConfirmation { emitWithHost(planned.data["result"], json: json, commitState: planned.commitState); return 0 }
            let preview = planned.data["result"]
            if switches.contains("--preview") { emitWithHost(preview, json: json); return 0 }
            if isatty(STDIN_FILENO) != 0, !switches.contains("--yes") {
                guard isatty(STDERR_FILENO) != 0 else { throw invalid("Confirmation needs terminal stderr; use --yes or --preview.") }
                FileHandle.standardError.write(Data((text(preview) + "\nApply these changes? [y/N] ").utf8))
                guard let answer = readLine(), ["y", "yes"].contains(answer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) else {
                    _ = try? call("config.discard", ["planID": planned.data["planID"]])
                    var cancelled = preview.object; cancelled["status"] = .string("cancelled"); cancelled["changes"] = .object([:]); cancelled.removeValue(forKey: "candidate")
                    emitWithHost(.object(cancelled), json: json, commitState: "not-committed"); return 3
                }
            }
            requestID = UUID().uuidString
            dispatched = true
            let response = try call("config.apply", ["planID": planned.data["planID"], "expectedRevision": .string(revision)], id: requestID)
            dispatched = false
            emitWithHost(response.data["result"], json: json, commitState: response.commitState)
            return 0
        } catch let rejected as Rejected {
            let response = rejected.response
            emitFailure(response.diagnostics.first ?? .init("control.failed", message: "The App rejected the operation."), requestID: response.command == "request.status" ? requestID : response.requestID,
                        commitState: response.commitState, candidates: response.data["matches"], json: json, host: response.host, selectedHost: selectedHost)
            return 1
        } catch {
            let failure = (error as? ControlFailure) ?? .init("control.connection_failed", message: "Could not complete the App request.")
            emitFailure(failure, requestID: requestID, commitState: dispatched ? "unknown" : "not-committed", json: json, host: host, selectedHost: selectedHost)
            return failure.code.hasPrefix("cli.") && failure.code != "cli.input_unreadable" && failure.code != "cli.input_too_large" ? 2 : 1
        }
    }
    private struct Rejected: Error { var response: ControlResponse }
    private static func invalid(_ message: String) -> ControlFailure { .init("cli.invalid_arguments", message: message) }
    private static func emitFailure(_ failure: ControlFailure, requestID: String, commitState: String, candidates: ControlValue = .null, json: Bool, host: ControlValue = .null, selectedHost: String? = nil) {
        let nextStep: String
        if commitState == "unknown" { nextStep = "Run spira request status \(requestID) --json\(selectedHost == nil ? "" : " with the same --host-app selection"); inspect current settings before retrying if the receipt is unavailable." }
        else if failure.code == "control.configuration_unavailable" { nextStep = "Open Spira Settings and review configuration recovery. Keep the original settings until recovery is confirmed." }
        else if failure.code == "control.unavailable" { nextStep = "Start the selected Spira App, then retry the read." }
        else if failure.code.contains("access") || failure.code.contains("write") { nextStep = "Inspect the diagnostic and configuration recovery state in Spira Settings." }
        else { nextStep = "Inspect gesture show or --help, then correct the request." }
        emit(.object(["status": .string("failed"), "target": .null, "changes": .object([:]), "current": .null,
                      "requestID": .string(requestID), "error": .object(["code": .string(failure.code), "message": .string(failure.message), "path": .string(failure.path), "nextStep": .string(nextStep), "candidates": candidates])]), json: json, commitState: commitState, host: host)
    }
    private static func emit(_ value: ControlValue, json: Bool, commitState: String = "not-started", host: ControlValue = .null) {
        var result = value.object
        result["protocolVersion"] = .number(Double(ControlProtocol.cliVersion)); result["controlProtocolVersion"] = .number(Double(ControlProtocol.version)); result["commitState"] = .string(commitState)
        result["host"] = host
        if result["responseProfile"] == nil { result["responseProfile"] = .string(result["status"]?.string == "failed" ? "failure" : "gesture") }
        if json {
            var output = (try? CLIOutput.object(ControlValue.object(result))) as? [String: Any] ?? [:]
            output["cliIdentity"] = CLIDistributionIdentity.current
            CLIOutput.write(output)
        }
        else if result["status"]?.string == "failed" { FileHandle.standardError.write(Data((text(.object(result)) + "\n").utf8)) }
        else { print(text(.object(result))) }
    }
    private static func plain(_ value: ControlValue) -> String {
        if let value = value.string { return value }
        if let value = value.bool { return value ? "enabled" : "disabled" }
        if let value = value.number { return String(format: "%.4g", value) }
        if case .null = value { return "—" }
        if let bytes = try? JSONEncoder().encode(value) { return String(decoding: bytes, as: UTF8.self) }
        return "—"
    }
    private static func text(_ result: ControlValue) -> String {
        if result["status"].string == "failed" {
            return "\(plain(result["error"]["code"])): \(plain(result["error"]["message"]))\n\(plain(result["error"]["nextStep"]))" +
                (result["error"]["candidates"].array.isEmpty ? "" : "\nCandidates: " + result["error"]["candidates"].array.map { plain($0["bundleIdentifier"]) }.joined(separator: ", "))
        }
        if result["current"].object["items"] != nil {
            var lines = result["current"]["items"].array.map { item -> String in
                if item["target"].object.isEmpty {
                    if item["displayName"].string != nil { return "\(plain(item["displayName"]))  \(plain(item["enabled"]))  configured edges: \(plain(item["customEdges"]))  Dial: \(plain(item["dialSource"]))" }
                    return plain(item["id"])
                }
                return "\(plain(item["target"]["edge"]))  \(plain(item["function"]))  \(plain(item["configuredEnabled"]))  source: \(plain(item["source"]))"
            }
            if result["current"]["dial"].object.isEmpty == false {
                lines.append("Dial  \(plain(result["current"]["dial"]["count"])) actions  source: \(plain(result["current"]["dial"]["source"]))")
            }
            if let cursor = result["current"]["nextCursor"].string { lines.append("More results: --cursor \(cursor)") }
            return lines.isEmpty ? "No matching entries." : lines.joined(separator: "\n")
        }
        var lines = ["\(plain(result["status"])): \(plain(result["target"]["displayName"])) · \(plain(result["target"]["edge"]))"]
        if result["changes"].object.isEmpty {
            let current = result["current"]
            lines += ["Function: \(plain(current["function"]))", "State: \(plain(current["configuredEnabled"]))", "Source: \(plain(current["source"])) (\(plain(current["sourceProfileID"])))", "Editing: \(plain(current["editingKind"]))"]
            if let provider = current["contentOrigin"]["packageID"].string, let template = current["contentOrigin"]["contentID"].string {
                lines.append("Source: \(provider)/\(template)")
            }
            for key in current["parameters"].object.keys.sorted() {
                let definition = current["parameterDefinitions"].array.first { $0["id"].string == key }
                let limits = definition.flatMap { d in d["minimum"].number != nil ? " [\(plain(d["minimum"]))…\(plain(d["maximum"]))]" : nil } ?? ""
                let reason = current["parameterStates"][key]["reason"].string
                lines.append("\(key): \(plain(current["parameters"][key]))\(limits)" + (reason != nil && reason != "editable" ? " (\(reason!))" : ""))
            }
            if current["routed"]["evaluation"].string == "notEvaluated" { lines.append("Foreground routing: not evaluated.") }
            if current["profileActive"].bool == false, current["routed"]["evaluation"].string == "evaluated" { lines.append("App Profile inactive; actual routing uses \(plain(current["routed"]["source"])).") }
        } else {
            for key in result["changes"].object.keys.sorted() { lines.append("\(key): \(plain(result["changes"][key]["before"])) → \(plain(result["changes"][key]["after"]))") }
            let current = result["status"].string == "preview" ? result["candidate"] : result["current"]
            lines.append("Function: \(plain(current["function"]))  State: \(plain(current["configuredEnabled"]))  Source: \(plain(current["source"]))")
        }
        return lines.joined(separator: "\n")
    }
}
#endif
