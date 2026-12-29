#if SPIRA_APP_CLI || !SPIRA_AUTHOR_SDK
import Foundation
import Darwin
import SpiraExtensionKit
import SpiraControlClient

enum ControlCommands {
    static let usage = """
    App configuration (requires the selected Spira App to be running):
      spira app status|capabilities --json
      spira profile|package|gesture|dial|operation|preset|preference|backup COMMAND --json
      spira catalog list [--kind operation|gesture|configuration] --json
      spira config plan --input FILE|- --json
      spira config apply --plan PLAN_ID --expected-revision REVISION --request-id UUID --json
      spira request status UUID --json
      spira diagnostic check --json
    Start with spira capabilities --json for callable CLI commands and argument styles.
    app capabilities lists control-protocol commands and batch operations, not CLI syntax.
    configuration.apply and advanced gesture operations are batch-only: submit through config plan.
    Gesture commands: use spira gesture --help for daily configuration.
    Advanced configuration mutations produce a plan. Use --apply --expected-revision REVISION --request-id UUID
    for explicit application. Complex fields use --input FILE|-; all JSON is literal data.
    Use app capabilities for supported commands/fields. No command executes desktop Actions.
    """
    /// Internal transport helpers are not standalone CLI commands.
    static let protocolOnlyCommands: Set<String> = ["gesture.summary", "gesture.prepare", "gesture.describe"]
    static let batchOnlyCommands = Set(ControlOperationRegistry.fields.keys.filter {
        $0.hasPrefix("gesture.") && !NativeGestureCommands.commandNames.contains($0)
    }).union(["configuration.apply"])
    static var discovery: [[String: Any]] {
        ControlCommandRegistry.fields.keys.sorted().filter {
            !protocolOnlyCommands.contains($0) && !batchOnlyCommands.contains($0) && !NativeGestureCommands.commandNames.contains($0)
        }.map { name in
            ["name": name, "command": "spira " + name.replacingOccurrences(of: ".", with: " "),
             "argumentStyle": "control", "fields": ControlCommandRegistry.fields[name]!.sorted(),
             "options": options(name), "requiredOptions": requiredOptions(name),
             "optionValueForms": valueForms(name),
             "recommended": ControlCommandRegistry.preferredName(name) == name,
             "preferredCommand": ControlCommandRegistry.preferredName(name),
             "operationRequiredFields": ControlOperationRegistry.fields[name] == nil ? [] : ControlOperationRegistry.required(name).subtracting(["id", "type"]).sorted(),
             "inputRule": ControlOperationRegistry.fields[name] == nil ? "Use the listed command fields." : "Supply operation fields through --input JSON_FILE|- or individual flags; --input cannot mix with operation flags. --expected-revision is required. --apply additionally requires --request-id UUID.",
             "help": "spira " + name.replacingOccurrences(of: ".", with: " ") + " --help",
             "requiresRunningHost": name != "config.schema"]
        }
    }
    static let aliases = ["plan": "planID", "request-id": "requestID", "profile": "profileID", "package-id": "packageID", "offer-id": "offerID", "gesture-id": "gestureID", "configuration-id": "configurationID", "gesture-type": "gestureType", "operation-id": "operationID", "action-id": "actionID", "preset-id": "presetID", "item-id": "itemID", "item-ids": "itemIDs", "expected-revision": "expectedRevision", "disk-revision": "diskRevision", "bundle-identifier": "bundleIdentifier", "value-mapping": "valueMapping"]
    static let jsonFields: Set<String> = ["input", "source", "action", "slot", "operations", "interaction", "trigger", "parameters", "valueMapping", "parts", "package", "placement", "destination", "target", "appearance", "fields", "value", "itemIDs"]
    static func optionName(_ field: String) -> String {
        aliases.keys.sorted().first { aliases[$0] == field } ?? field
    }
    static func options(_ command: String) -> [String] {
        var options = Set((ControlCommandRegistry.fields[command] ?? []).map { "--" + optionName($0) })
        options.formUnion(["--json", "--host-app", "--timeout"])
        if ControlCommandRegistry.writes(command) || command == "config.plan" || ControlOperationRegistry.fields[command] != nil {
            options.formUnion(["--request-id"])
            if command == "config.plan" || ControlOperationRegistry.fields[command] != nil { options.insert("--apply") }
        }
        if ["config.export", "backup.describe"].contains(command) { options.insert("--output") }
        return options.sorted()
    }
    static func requiredOptions(_ command: String) -> [String] {
        switch command {
        case "config.apply": return ["--plan", "--expected-revision", "--request-id"]
        case "config.plan": return ["--input"]
        case "config.discard": return ["--plan"]
        case "config.undo": return ["--request-id", "--expected-revision"]
        case "config.restore": return ["--input", "--expected-revision"]
        case "config.recover": return ["--expected-revision", "--disk-revision"]
        case "config.export": return ["--purpose"]
        case "profile.describe", "dial.describe", "operation.describe": return ["--profile"]
        case "app.resolve": return ["--query"]
        case "package.describe", "preset.describe", "backup.describe": return ["--id"]
        case "catalog.describe": return ["--id", "--kind", "--package-id"]
        case "preference.get", "preference.describe": return ["--key"]
        case "preference.set": return ["--key", "--value", "--expected-revision"]
        case "preference.reset": return ["--key", "--expected-revision"]
        case "catalog.visibility": return ["--source", "--gesture-id", "--visible", "--expected-revision"]
        default: return ControlOperationRegistry.fields[command] != nil ? ["--expected-revision"] : []
        }
    }
    static func valueForms(_ command: String) -> [String: String] {
        var forms: [String: String] = [:]
        for field in ControlCommandRegistry.fields[command] ?? [] {
            forms["--" + optionName(field)] = jsonFields.contains(field) ? "JSON_FILE|-" :
                ["depth", "length"].contains(field) ? "FINITE_NUMBER" : field == "limit" ? "INTEGER" :
                ["enabled", "visible"].contains(field) ? "true|false" : "STRING"
        }
        if options(command).contains("--request-id") {
            forms["--request-id"] = command == "config.plan" || ControlOperationRegistry.fields[command] != nil ? "UUID (required with --apply)" : "UUID"
        }
        if ControlCommandRegistry.writes(command) { forms["--request-id"] = "UUID" }
        forms["--host-app"] = "APP_PATH (bundled CLI requires its containing App)"
        forms["--timeout"] = "INTEGER 1...60"
        if options(command).contains("--output") { forms["--output"] = "NEW_FILE" }
        return forms
    }
    static func help(_ command: String) -> String {
        guard ControlCommandRegistry.fields[command] != nil else { return usage }
        let forms = valueForms(command)
        let lines = options(command).map { "  " + $0 + (forms[$0].map { " " + $0 } ?? "") }.joined(separator: "\n")
        return usage + "\n\n" + command.replacingOccurrences(of: ".", with: " ") + " options:\n" + lines +
            "\nRequired options: " + requiredOptions(command).joined(separator: ", ") +
            "\nFor control writes, --profile takes a Profile ID. Operation wrappers take one --input operation object; config plan takes a complete batch. --apply also requires --request-id UUID."
    }
    /// Both CLI facades must address the same host, including receipt recovery.
    static func hostPath(_ selected: String?) throws -> String {
#if SPIRA_APP_CLI
        let bundled = try BundledCLI.current().app.path
        guard selected == nil || URL(fileURLWithPath: selected!).standardizedFileURL.path == URL(fileURLWithPath: bundled).standardizedFileURL.path else {
            throw ControlFailure("cli.wrong_app", message: "Use the CLI inside the selected Spira App.")
        }
        return bundled
#else
        return selected ?? "/Applications/Spira.app"
#endif
    }
    static func readJSON(_ path: String, option: String) throws -> ControlValue {
        let data: Data
        do {
            data = path == "-" ? try FileHandle.standardInput.read(upToCount: 2_000_001) ?? Data() : try boundedRead(URL(fileURLWithPath: path))
        } catch let failure as ControlFailure { throw ControlFailure(failure.code, path: option, message: failure.message) }
        catch { throw ControlFailure("cli.input_unreadable", path: option, message: "Cannot read the JSON input. Check the file and permissions.") }
        guard data.count <= 2_000_000 else { throw ControlFailure("cli.input_too_large", path: option, message: "Input exceeds 2 MB.") }
        do { return try JSONDecoder().decode(ControlValue.self, from: data) }
        catch { throw ControlFailure("cli.invalid_json", path: option, message: "Input must contain valid JSON.") }
    }
    static func handles(_ args: [String]) -> Bool {
        guard args.count >= 2 else { return false }
        let name = args[0] + "." + args[1]
        if args[1] == "--help", ControlCommandRegistry.fields.keys.contains(where: { $0.hasPrefix(args[0] + ".") }) { return true }

        return ControlCommandRegistry.fields[name] != nil
    }
    static func run(_ arguments: [String]) -> Int32 {
        let command = arguments.prefix(2).joined(separator: ".")
        var request = ControlRequest(command: command)
        var writeMayHaveStarted = false
        do {
            if batchOnlyCommands.contains(command) {
                throw ControlFailure("cli.batch_only_operation", message: "Submit " + command + " through config plan --input FILE. Use gesture --help for daily edits and package apply-configuration for arranged application.")
            }
            if protocolOnlyCommands.contains(command) {
                throw ControlFailure("cli.protocol_only_command", message: "Use gesture list/show --help for daily CLI syntax; this name belongs to the internal control protocol.")
            }
            if arguments.contains("--help") { print(help(command)); return 0 }
            guard let allowed = ControlCommandRegistry.fields[command] else { throw ControlFailure("cli.unknown_command", message: "Unknown App configuration command.") }
            let mutation = ControlOperationRegistry.fields[command] != nil
            var values: [String: ControlValue] = [:]; var seen = Set<String>(); var apply = false
            var requestID: String?; var app: String?; var timeout = 10; var output: String?
            var i = 2
            var aliases = Self.aliases
            if mutation { aliases["profile"] = "profile" }
            while i < arguments.count {
                let flag = arguments[i]
                if command == "request.status", !flag.hasPrefix("--"), values["requestID"] == nil { values["requestID"] = .string(flag); i += 1; continue }
                guard flag.hasPrefix("--"), seen.insert(flag).inserted else { throw ControlFailure("cli.invalid_option", path: flag, message: "Unknown, duplicate or positional argument.") }
                if flag == "--json" { i += 1; continue }
                if flag == "--apply" { apply = true; i += 1; continue }
                guard i + 1 < arguments.count, !arguments[i + 1].hasPrefix("--") else { throw ControlFailure("cli.missing_value", path: flag, message: "An option value is required.") }
                let raw = arguments[i + 1]; i += 2
                switch flag {
                case "--host-app": app = raw; continue
                case "--timeout": guard let n = Int(raw), (1...60).contains(n) else { throw ControlFailure("cli.invalid_timeout", message: "Timeout must be 1 through 60 seconds.") }; timeout = n; continue
                case "--output": output = raw; continue
                case "--request-id":
                    if command == "config.undo" || command == "request.status" { values["requestID"] = .string(raw) }
                    else { requestID = raw }; continue
                default: break
                }
                let key = aliases[String(flag.dropFirst(2))] ?? String(flag.dropFirst(2))
                guard allowed.contains(key) else { throw ControlFailure("cli.unknown_option", path: flag, message: "Option does not belong to this command.") }
                guard values[key] == nil else { throw ControlFailure("cli.invalid_option", path: flag, message: "Option aliases cannot repeat the same field.") }
                if jsonFields.contains(key) {
                    values[key] = try readJSON(raw, option: flag)
                } else if key == "profile", mutation { values[key] = .object(["id": .string(raw)]) }
                else if ["limit", "depth", "length"].contains(key) {
                    guard let n = Double(raw), n.isFinite, key != "limit" || n.rounded() == n else {
                        throw ControlFailure("cli.invalid_number", path: flag, message: key == "limit" ? "Supply an integer limit." : "Supply a finite number.")
                    }
                    values[key] = .number(n)
                }
                else if ["enabled", "visible"].contains(key) { guard ["true", "false"].contains(raw) else { throw ControlFailure("cli.invalid_boolean", message: "Supply true or false.") }; values[key] = .bool(raw == "true") }
                else { values[key] = .string(raw) }
            }
            if command == "config.schema" {
                guard !apply, output == nil, requestID == nil else { throw ControlFailure("cli.invalid_arguments", message: "Schema discovery is read-only.") }
                request.arguments = .object(values)
                try emit(ControlResponse(request: request, data: ControlOperationRegistry.schema))
                return 0
            }
            let appPath = try hostPath(app)
            if mutation {
                let input = values.removeValue(forKey: "input")
                if let input {
                    guard case .object = input, Set(values.keys).isSubset(of: ["expectedRevision"]) else {
                        throw ControlFailure("cli.invalid_arguments", message: "Operation input must be an object; do not mix it with operation flags.")
                    }
                }
                var op = input?.object ?? values
                let expected = values["expectedRevision"]?.string ?? op.removeValue(forKey: "expectedRevision")?.string
                op.removeValue(forKey: "expectedRevision")
                op["id"] = op["id"] ?? .string(UUID().uuidString); op["type"] = .string(command)
                try ControlOperationRegistry.validate(.object(op))
                guard let expected else { throw ControlFailure("cli.revision_required", message: "Supply --expected-revision from an App read.") }
                request = .init(command: "config.plan", arguments: .object(["input": .object(["controlProtocolVersion": .number(Double(ControlProtocol.version)), "baseRevision": .string(expected), "operations": .array([.object(op)])])]))
            } else { request = .init(id: requestID ?? UUID().uuidString, command: command, arguments: .object(values)) }
            if command == "config.apply", requestID == nil { throw ControlFailure("cli.request_id_required", message: "Apply requires --request-id UUID.") }
            if let id = requestID, UUID(uuidString: id) == nil { throw ControlFailure("cli.invalid_request_id", message: "Request ID must be a UUID.") }
            if output != nil, !["config.export", "backup.describe"].contains(command) { throw ControlFailure("cli.invalid_output", message: "Output files belong only to export and backup describe.") }
            if apply, !mutation && command != "config.plan" { throw ControlFailure("cli.invalid_apply", message: "Use --apply only with a planned configuration mutation.") }
            if apply, requestID == nil { throw ControlFailure("cli.request_id_required", message: "Explicit apply requires --request-id UUID.") }
            writeMayHaveStarted = ControlCommandRegistry.writes(command)
            var response = try ControlSocket.perform(request, appPath: appPath, timeout: timeout)
            writeMayHaveStarted = false
            if apply && response.ok {
                let planID = try response.data.require("planID")
                request = .init(id: requestID!, command: "config.apply", arguments: .object(["planID": .string(planID), "expectedRevision": response.data["baseRevision"]]))
                writeMayHaveStarted = true
                response = try ControlSocket.perform(request, appPath: appPath, timeout: timeout)
                writeMayHaveStarted = false
            }
            if let output, response.ok {
                let url = URL(fileURLWithPath: output)
                let data = try JSONEncoder().encode(response.data)
                let descriptor = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
                guard descriptor >= 0 else { throw ControlFailure("cli.output_failed", message: "Output must be a new file in an existing directory.") }
                let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
                do { try file.write(contentsOf: data); try file.synchronize(); try file.close() }
                catch { try? file.close(); try? FileManager.default.removeItem(at: url); throw error }
            }
            try emit(response); return response.ok ? 0 : 1
        } catch {
            let failure = (error as? ControlFailure) ?? .init("cli.operation_failed", message: "Could not complete the request. Recover by request ID only when commitState is unknown.")
            try? emit(ControlResponse(request: request, failure: failure, commitState: writeMayHaveStarted ? "unknown" : "not-started"))
            let operationFailures: Set<String> = ["cli.operation_failed", "cli.output_failed", "cli.input_too_large", "cli.input_unreadable"]
            return failure.code.hasPrefix("cli.") && !operationFailures.contains(failure.code) ? 2 : 1
        }
    }
    private static func emit(_ response: ControlResponse) throws {
        var output = try CLIOutput.object(response) as? [String: Any] ?? [:]
        output["cliIdentity"] = CLIDistributionIdentity.current
        CLIOutput.write(output)
    }
    private static func boundedRead(_ url: URL) throws -> Data {
        let file = try FileHandle(forReadingFrom: url); defer { try? file.close() }
        let data = try file.read(upToCount: 2_000_001) ?? Data()
        guard data.count <= 2_000_000 else { throw ControlFailure("cli.input_too_large", message: "Input exceeds 2 MB.") }; return data
    }
}
#endif
