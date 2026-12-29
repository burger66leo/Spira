import Foundation
import SpiraExtensionKit
import SpiraExtensionIO

enum ExtensionScaffold {
    static let starterNames = ["window-halves", "window-dial", "volume", "resolve-shuttle", "calendar-days", "raycast-command"]
    static let starterDescriptions = [
        "window-halves": "Edge · release to place a window on the left or right half",
        "window-dial": "Dial · rotate to choose a window position, release to apply",
        "volume": "Edge · slide to adjust system volume",
        "resolve-shuttle": "Edge · Resolve playback with J/K/L (Resolve only)",
        "calendar-days": "Edge · choose Apple Calendar's displayed day count",
        "raycast-command": "Operation only · paste a Raycast command link before use"
    ]
    static func package(_ input: ExtensionInitInput) throws -> ExtensionPackage {
        var operations: [ExtensionAction] = []
        var gestures: [ExtensionGesture] = []
        func operation(_ id: String, _ name: String, _ icon: String, _ configuration: ExtensionActionConfiguration) -> ExtensionAction {
            .init(id: id, name: name, icon: .systemSymbol(icon), configuration: configuration)
        }
        func edge(_ id: String, _ category: String, _ interaction: InteractionDefinition, axis: String? = "horizontal") {
            gestures.append(.init(id: id, title: ["en": input.name], summary: ["en": starterDescriptions[input.starter]!],
                definition: .edge(.init(category: category, axis: axis, interaction: interaction))))
        }
        switch input.starter {
        case "window-halves", "window-dial":
            operations = [operation("left", "Left Half", "rectangle.lefthalf.filled", .windowCommand(.leftHalf)),
                          operation("right", "Right Half", "rectangle.righthalf.filled", .windowCommand(.rightHalf))]
            if input.starter == "window-dial" {
                gestures = [.init(id: "window-dial", title: ["en": input.name], summary: ["en": starterDescriptions[input.starter]!],
                    definition: .dial(.init(operationIDs: operations.map(\.id))))]
            } else { edge("window-halves", "windows", .staged([.init(negativeActionID: "left", positiveActionID: "right")])) }
        case "volume":
            operations = [operation("volume", "Volume", "speaker.wave.2.fill", .volume)]
            edge("volume", "volume", .continuous(.init(actionID: "volume")), axis: nil)
        case "resolve-shuttle":
            let commands: [(String, String, String, Int, String)] = [
                ("resolve.reverse", "Shuttle reverse", "backward.fill", 38, "J"),
                ("resolve.stop", "Shuttle stop", "stop.fill", 40, "K"),
                ("resolve.forward", "Shuttle forward", "forward.fill", 37, "L")]
            operations = commands.map { operation($0.0, $0.1, $0.2, .keyboardShortcut(.init(keyCode: UInt16($0.3), modifiers: [], display: $0.4))) }
            edge("shuttle", "automation", .shuttle(.init(reverseActionID: "resolve.reverse", stopActionID: "resolve.stop", forwardActionID: "resolve.forward")))
        case "calendar-days":
            operations = (2...7).map { operation("days-\($0)", "\($0) Days", "\($0).square", .localCommand(executable: "/usr/bin/defaults", arguments: ["write", "com.apple.iCal", "n days of week", "\($0)"])) }
            edge("calendar-days", "automation", .staged((0..<3).map { .init(negativeActionID: "days-\($0 + 2)", positiveActionID: "days-\($0 + 5)") }))
        case "raycast-command":
            operations = [.init(id: "command", name: "Raycast Command", icon: "bolt", isEnabled: false,
                configuration: .needsLocalSetup("raycastCommand"), slot: .init(required: true, title: ["en": "Raycast command"], summary: ["en": "Copy a command deeplink from Raycast."]))]
        default: throw CLIError(code: "cli.invalid_starter", path: "--starter", message: "Choose a listed starter.", status: 2)
        }
        var manifest = ExtensionManifest(id: input.id, title: ["en": input.name], summary: ["en": starterDescriptions[input.starter]!],
            guide: ["en": "## Quick start\n\n" + starterDescriptions[input.starter]!],
            version: "1.0.0", author: input.author, license: input.license, scope: input.scope,
            gestures: gestures.map { $0.id + ".json" }, operations: operations)
        if input.withConfiguration {
            guard let gesture = gestures.first else { throw CLIError(code: "cli.invalid_init", path: "with-configuration", message: "This starter has no gesture to arrange.", status: 2) }
            manifest.configurations = [.init(id: "workspace", title: ["en": input.name + " Configuration"], summary: ["en": "Suggested placement."],
                edges: gesture.type == .edge ? [.init(region: "top", gestureID: gesture.id)] : [],
                dialGestureID: gesture.type == .dial ? gesture.id : nil)]
        }
        let package = ExtensionPackage(manifest: manifest, gestures: gestures)
        let issues = ExtensionPackageValidator.validate(package)
        guard issues.isEmpty else { throw CLIError(diagnostics: issues) }
        return package
    }
    static func write(to destination: URL, input: ExtensionInitInput) throws -> [String] {
        let manager = FileManager.default
        guard !manager.fileExists(atPath: destination.path) else { throw CLIError(code: "cli.destination_exists", path: "path", message: "Init destination already exists: " + destination.path) }
        let package = try package(input)
        let parent = destination.deletingLastPathComponent()
        try manager.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appendingPathComponent(".spira-init-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: staging) }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(package.manifest).write(to: staging.appendingPathComponent("manifest.json"))
        for (path, gesture) in zip(package.manifest.gestures, package.gestures) { try encoder.encode(gesture).write(to: staging.appendingPathComponent(path)) }
        _ = try ExtensionPackageLoader.load(from: staging)
        try manager.moveItem(at: staging, to: destination)
        return ["manifest.json"] + package.manifest.gestures
    }
}

enum ExtensionSchemas {
    static func load(explicitDirectory: URL?) throws -> [String: Any] {
        let directories: [URL]
        if let explicitDirectory {
            directories = [explicitDirectory]
        } else {
#if SPIRA_APP_CLI
            directories = [try BundledCLI.current().schemas]
#elseif SPIRA_AUTHOR_SDK
            directories = [Bundle.module.resourceURL?.appendingPathComponent("Schemas")].compactMap { $0 }
#else
            let source = URL(fileURLWithPath: #filePath)
            let package = source.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            let repo = package.deletingLastPathComponent().deletingLastPathComponent()
            directories = [
                package.appendingPathComponent("Schemas"),
                repo.appendingPathComponent("docs/schemas/extensions"),
                repo.appendingPathComponent("Schemas/Extensions"),
                repo.appendingPathComponent("Schemas"),
                Bundle.main.resourceURL?.appendingPathComponent("Schemas")
            ].compactMap { $0 }
#endif
        }
        for directory in directories {
            guard FileManager.default.fileExists(atPath: directory.path) else { continue }
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            guard !files.isEmpty else { continue }
            var schemas: [String: Any] = [:]
            for file in files {
                let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
                guard let schema = object as? [String: Any], schema["$schema"] != nil else {
                    throw CLIError(code: "cli.invalid_schema", path: file.path, message: "Expected a JSON Schema object with '$schema'.")
                }
                schemas[file.lastPathComponent] = schema
            }
            return schemas
        }
        throw CLIError(code: "cli.schema_unavailable", path: "schema", message: "JSON schemas are unavailable. Supply --schema-dir PATH with the repository schemas.")
    }
}
