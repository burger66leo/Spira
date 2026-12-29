import Foundation
import SpiraExtensionKit

/// Public authoring discovery. Never loads the repository, finds an App or executes an Action.
enum AuthorCLI {
    static let protocolVersion = 3
    static let releaseStatus = "unpublished"
    static let usage = """
    Usage: spira version [--json]
           spira --version [--json]
           spira capabilities [--json]
    Agent entry: spira capabilities --json. Follow agentQuickstart for this build flavor.
    These queries describe the tool without connecting to the running App.
    """

    static var buildFlavor: String {
#if SPIRA_APP_CLI
        "app-bundled"
#elseif SPIRA_AUTHOR_SDK
        "author-source"
#else
        "development-checkout"
#endif
    }

    static func result(command: String) -> [String: Any] {
        ["ok": true, "command": command, "cliProtocolVersion": protocolVersion]
    }

    static func run(command: String, arguments: [String]) throws {
        if arguments == ["--help"] || arguments == ["help"] { print(usage); return }
        var seen = Set<String>()
        for token in arguments {
            guard token == "--json" else {
                throw CLIError(code: token.hasPrefix("-") ? "cli.unknown_option" : "cli.invalid_arguments",
                               path: token, message: "Only --json is supported by this query.", status: 2)
            }
            guard seen.insert(token).inserted else {
                throw CLIError(code: "cli.duplicate_option", path: token, message: "Option was supplied more than once.", status: 2)
            }
        }
        let name = command == "--version" ? "version" : command
        var output = result(command: name)
        output["sdkVersion"] = AuthoringCompatibility.sdkVersion
        output["sdkReleaseStatus"] = releaseStatus
        output["buildFlavor"] = buildFlavor
        output["packageVersions"] = ActionRegistry.supportedPackageVersions
        output["minimumHostVersion"] = AuthoringCompatibility.minimumHostVersion
#if SPIRA_APP_CLI
        let context = try BundledCLI.current()
        output["appVersion"] = context.version
        output["appBuild"] = context.build
        output["bundleIdentifier"] = BundledCLI.bundleIdentifier
#endif
        if name == "capabilities" {
            output["surface"] = "authoring"
            output["agentQuickstart"] = ["spira version --json", "spira capabilities --json", "spira extension schema --json"]
            output["commands"] = [
                ["name": "version", "arguments": [], "options": ["--json"], "requiredOptions": [], "scope": "readOnly"],
                ["name": "capabilities", "arguments": [], "options": ["--json"], "requiredOptions": [], "scope": "readOnly"]
            ] + ExtensionCommandSpecification.all.map(\.discovery)
#if SPIRA_APP_CLI
            output["commands"] = (output["commands"] as! [[String: Any]]) + CLIInstallation.commands + AppHandoff.commands
#endif
            output["iconFormats"] = ["symbol", "svg"]
            output["starters"] = ExtensionScaffold.starterNames
            output["starterDescriptions"] = ExtensionScaffold.starterDescriptions
            output["capabilities"] = ExtensionCapabilities.values
            output["valueMappingSchema"] = ExtensionValueMapping.schema
            output["valueMappingPolicySchema"] = ExtensionValueMappingPolicy.schema
            output["valueMappingPresetsSchema"] = ExtensionValueMappingPreset.schema
            output["packageVersions"] = ActionRegistry.supportedPackageVersions
#if SPIRA_APP_CLI || !SPIRA_AUTHOR_SDK
#if SPIRA_APP_CLI
            output["appIntegration"] = ["launch": true, "import": true, "apply": false, "liveControl": true]
#else
            output["appIntegration"] = ["launch": false, "import": false, "apply": false, "liveControl": true]
#endif
            output["appIntegrationScope"] = "launch/import/apply describe file handoff; liveControl describes the separate running-host configuration pipeline."
            output["batchOperations"] = try CLIOutput.object(ControlOperationRegistry.discovery)
            output["configurationCommands"] = (NativeGestureCommands.discovery + ControlCommands.discovery).sorted {
                let left = $0["recommended"] as? Bool ?? true, right = $1["recommended"] as? Bool ?? true
                return left == right ? ($0["name"] as! String) < ($1["name"] as! String) : left
            }
            output["agentQuickstart"] = ["spira version --json", "spira capabilities --json", "spira config schema --json", "spira app status --json", "spira app capabilities --json"]
            output["configurationDiscovery"] = ["command": "app capabilities", "cliProtocolVersion": ControlProtocol.cliVersion, "requiresRunningHost": true] as [String: Any]
#else
            output["appIntegration"] = ["launch": false, "import": false, "apply": false, "liveControl": false]
#endif
        }
        if seen.contains("--json") { CLIOutput.write(output); return }
        if name == "version" {
            print("Spira author CLI — SDK \(AuthoringCompatibility.sdkVersion) (\(releaseStatus))\nCLI protocol: \(protocolVersion); build: \(buildFlavor)\nPackage formats: \(ActionRegistry.supportedPackageVersions); minimum host: \(AuthoringCompatibility.minimumHostVersion)")
        } else {
            print("Public authoring commands (\(releaseStatus)):\n" +
                  ExtensionCommandSpecification.all.map { "  extension \($0.name)\t\($0.scope)" }.joined(separator: "\n") +
                  "\nUse --json for the complete command and Action descriptions. No App connection is made.")
#if SPIRA_APP_CLI || !SPIRA_AUTHOR_SDK
            print("Configuration CLI: capabilities --json lists directly callable commands. Start with config schema --json, then app status/capabilities --json with Spira running. Use --preview for daily writes; control writes use plan, inspect, apply, then read back.")
#endif
        }
    }
}
