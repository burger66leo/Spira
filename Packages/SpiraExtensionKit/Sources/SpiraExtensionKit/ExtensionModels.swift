import Foundation

public struct ExtensionDiagnostic: Codable, Equatable, Error, LocalizedError {
    public var code: String
    public var path: String
    public var message: String
    public init(code: String, path: String, message: String) { self.code = code; self.path = path; self.message = message }
    public var errorDescription: String? { "\(code) at \(path): \(message)" }
}

public struct ExtensionPackageError: Error, LocalizedError {
    public let diagnostics: [ExtensionDiagnostic]
    public init(diagnostics: [ExtensionDiagnostic]) { self.diagnostics = diagnostics }
    public var errorDescription: String? { diagnostics.compactMap(\.errorDescription).joined(separator: "\n") }
}

// Every wire object rejects unknown fields, including fields from incompatible variants.
private struct WireKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}
func wirePath(_ keys: [CodingKey]) -> String { keys.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".") }
func checkFields(_ decoder: Decoder, _ allowed: Set<String>, allowingNull: Set<String> = []) throws {
    let container = try decoder.container(keyedBy: WireKey.self)
    if let key = container.allKeys.sorted(by: { $0.stringValue < $1.stringValue }).first(where: { !allowed.contains($0.stringValue) }) {
        let path = wirePath(decoder.codingPath + [key])
        throw ExtensionDiagnostic(code: "unknown_field", path: path, message: "Field is not supported by this object or variant.")
    }
    for key in container.allKeys where try container.decodeNil(forKey: key) && !allowingNull.contains(key.stringValue) {
        throw DecodingError.valueNotFound(Any.self, .init(codingPath: decoder.codingPath + [key], debugDescription: "Omit absent fields; null is not supported."))
    }
}

public struct ExtensionPackage: Codable, Equatable {
    public var manifest: ExtensionManifest
    public var gestures: [ExtensionGesture]
    public init(manifest: ExtensionManifest, gestures: [ExtensionGesture]) { self.manifest = manifest; self.gestures = gestures }
    private enum CodingKeys: String, CodingKey { case manifest, gestures }
    public init(from decoder: Decoder) throws {
        try self.init(decoding: decoder, storedSource: false)
    }
    /// Reads an already admitted source from the host's configuration snapshot.
    public init(storedSourceFrom decoder: Decoder) throws {
        try self.init(decoding: decoder, storedSource: true)
    }
    private init(decoding decoder: Decoder, storedSource: Bool) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Read the version boundary before fields belonging to the current shape.
        manifest = try ExtensionManifest(decoding: c.superDecoder(forKey: .manifest), storedSource: storedSource)
        try checkFields(decoder, ["manifest", "gestures"])
        gestures = try c.decode([ExtensionGesture].self, forKey: .gestures)
    }
}

public struct ExtensionManifest: Codable, Equatable {
    public var scope: ExecutionScope
    public var formatVersion: Int
    public var id: String
    public var title: [String: String]
    public var icon: ExtensionIcon?
    public var palette: AppearancePalette?
    public var summary: [String: String]?
    public var guide: [String: String]
    public var version: String
    public var apiVersion: Int
    public var author: String
    public var license: String
    public var gestures: [String]
    public var minimumHostVersion: String
    public var operations: [ExtensionAction]
    public var configurations: [ExtensionConfiguration]
    public init(formatVersion: Int = ActionRegistry.currentPackageVersion, id: String, title: [String: String],
                summary: [String: String]? = nil, guide: [String: String], icon: ExtensionIcon? = nil, palette: AppearancePalette? = nil,
                version: String, apiVersion: Int = ActionRegistry.currentPackageVersion,
                author: String, license: String, scope: ExecutionScope, gestures: [String] = [],
                minimumHostVersion: String = AuthoringCompatibility.minimumHostVersion,
                operations: [ExtensionAction] = [], configurations: [ExtensionConfiguration] = []) {
        self.scope = scope; self.formatVersion = formatVersion; self.id = id; self.icon = icon; self.palette = palette
        self.title = title; self.summary = summary; self.guide = guide; self.version = version; self.apiVersion = apiVersion
        self.author = author; self.license = license; self.gestures = gestures
        self.minimumHostVersion = minimumHostVersion; self.operations = operations; self.configurations = configurations
    }
    private enum CodingKeys: String, CodingKey {
        case formatVersion, id, icon, palette, title, summary, guide, version, apiVersion, author, license, gestures, minimumHostVersion, operations, configurations, scope
    }
    public init(from decoder: Decoder) throws {
        try self.init(decoding: decoder, storedSource: false)
    }
    fileprivate init(decoding decoder: Decoder, storedSource: Bool) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try c.decode(Int.self, forKey: .formatVersion)
        guard formatVersion == ActionRegistry.currentPackageVersion else {
            throw ExtensionDiagnostic(code: "unsupported_format_version", path: "manifest.formatVersion", message: "Only package format \(ActionRegistry.currentPackageVersion) is supported.")
        }
        apiVersion = try c.decode(Int.self, forKey: .apiVersion)
        guard apiVersion == ActionRegistry.currentPackageVersion else {
            throw ExtensionDiagnostic(code: "unsupported_api_version", path: "manifest.apiVersion", message: "Format \(ActionRegistry.currentPackageVersion) requires API \(ActionRegistry.currentPackageVersion).")
        }
        try checkFields(decoder, ["formatVersion", "id", "icon", "palette", "title", "summary", "guide", "version", "apiVersion", "author", "license", "gestures", "minimumHostVersion", "operations", "configurations", "scope"])
        scope = try c.decode(ExecutionScope.self, forKey: .scope)
        id = try c.decode(String.self, forKey: .id); title = try c.decode([String: String].self, forKey: .title)
        icon = c.contains(.icon) ? try c.decode(ExtensionIcon.self, forKey: .icon) : nil
        palette = c.contains(.palette) ? try c.decode(AppearancePalette.self, forKey: .palette) : nil
        summary = try c.decodeIfPresent([String: String].self, forKey: .summary)
        if storedSource && !c.contains(.guide) {
            guide = summary ?? title
        } else {
            guide = try c.decode([String: String].self, forKey: .guide)
        }
        version = try c.decode(String.self, forKey: .version); author = try c.decode(String.self, forKey: .author)
        license = try c.decode(String.self, forKey: .license); gestures = try c.decode([String].self, forKey: .gestures)
        minimumHostVersion = try c.decode(String.self, forKey: .minimumHostVersion)
        operations = try c.decode([ExtensionAction].self, forKey: .operations)
        configurations = try c.decodeIfPresent([ExtensionConfiguration].self, forKey: .configurations) ?? []
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(scope, forKey: .scope); try c.encode(formatVersion, forKey: .formatVersion)
        try c.encode(id, forKey: .id); try c.encodeIfPresent(icon, forKey: .icon); try c.encodeIfPresent(palette, forKey: .palette)
        try c.encode(title, forKey: .title); try c.encodeIfPresent(summary, forKey: .summary)
        try c.encode(guide, forKey: .guide)
        try c.encode(version, forKey: .version); try c.encode(apiVersion, forKey: .apiVersion)
        try c.encode(author, forKey: .author); try c.encode(license, forKey: .license)
        try c.encode(gestures, forKey: .gestures); try c.encode(minimumHostVersion, forKey: .minimumHostVersion)
        try c.encode(operations, forKey: .operations)
        if !configurations.isEmpty { try c.encode(configurations, forKey: .configurations) }
    }
    public func localizedTitle(locale: String) -> String { ExtensionLocalization.resolve(title, locale: locale) }
    public func localizedSummary(locale: String) -> String { ExtensionLocalization.resolve(summary ?? [:], locale: locale) }
    public func localizedGuide(locale: String) -> String {
        ExtensionLocalization.resolve(guide, locale: locale, fallback: guide.keys.sorted().first.flatMap { guide[$0] } ?? "")
    }
}

public struct ExtensionStage: Codable, Equatable {
    public var negativeActionID: String
    public var positiveActionID: String
    public init(negativeActionID: String, positiveActionID: String) { self.negativeActionID = negativeActionID; self.positiveActionID = positiveActionID }
    private enum CodingKeys: String, CodingKey { case negativeActionID, positiveActionID }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["negativeActionID", "positiveActionID"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        negativeActionID = try c.decode(String.self, forKey: .negativeActionID); positiveActionID = try c.decode(String.self, forKey: .positiveActionID)
    }
}
public struct ExtensionContinuousControl: Codable, Equatable {
    public var actionID: String?
    public var valueMapping: ExtensionValueMapping?
    public var valueMappingPolicy: ExtensionValueMappingPolicy?
    public var valueMappingPresets: [ExtensionValueMappingPreset]?
    public init(actionID: String? = nil, valueMapping: ExtensionValueMapping? = nil, valueMappingPolicy: ExtensionValueMappingPolicy? = nil, valueMappingPresets: [ExtensionValueMappingPreset]? = nil) {
        self.actionID = actionID
        self.valueMapping = valueMapping; self.valueMappingPolicy = valueMappingPolicy; self.valueMappingPresets = valueMappingPresets
    }
    private enum CodingKeys: String, CodingKey { case actionID, valueMapping, valueMappingPolicy, valueMappingPresets }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["actionID", "valueMapping", "valueMappingPolicy", "valueMappingPresets"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        actionID = try c.decodeIfPresent(String.self, forKey: .actionID)
        valueMapping = c.contains(.valueMapping) ? try c.decode(ExtensionValueMapping.self, forKey: .valueMapping) : nil
        valueMappingPolicy = c.contains(.valueMappingPolicy) ? try c.decode(ExtensionValueMappingPolicy.self, forKey: .valueMappingPolicy) : nil
        valueMappingPresets = c.contains(.valueMappingPresets) ? try c.decode([ExtensionValueMappingPreset].self, forKey: .valueMappingPresets) : nil
    }
}
/// Command-driven playback; tiers are requests, never observed scalar values.
public struct ExtensionShuttleControl: Codable, Equatable {
    public var reverseActionID: String
    public var stopActionID: String
    public var forwardActionID: String
    public init(reverseActionID: String, stopActionID: String, forwardActionID: String) {
        self.reverseActionID = reverseActionID; self.stopActionID = stopActionID
        self.forwardActionID = forwardActionID
    }
    public var actionIDs: [String] { [reverseActionID, stopActionID, forwardActionID] }
    private enum CodingKeys: String, CodingKey { case reverseActionID, stopActionID, forwardActionID }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["reverseActionID", "stopActionID", "forwardActionID"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reverseActionID = try c.decode(String.self, forKey: .reverseActionID)
        stopActionID = try c.decode(String.self, forKey: .stopActionID)
        forwardActionID = try c.decode(String.self, forKey: .forwardActionID)
    }
}
public enum ExtensionActionConfiguration: Codable, Equatable {
    case windowCommand(ExtensionWindowCommand), windowLayout(ExtensionWindowLayout), volume, brightness
    case raycastCommand(deeplink: String), macOSShortcut(shortcutName: String)
    case localCommand(executable: String, arguments: [String], requiredFiles: [String] = [])
    case needsLocalSetup(String)
    case keyboardShortcut(ExtensionKeyboardShortcut), launchApplication(bundleIdentifier: String), openURL(String)
    public var type: String {
        switch self { case .localCommand: return "localCommand"; case .windowCommand: return "windowCommand"; case .windowLayout: return "windowLayout"; case .volume: return "volume"; case .brightness: return "brightness"; case .raycastCommand: return "raycastCommand"; case .macOSShortcut: return "macOSShortcut"; case .needsLocalSetup(let type): return type; case .keyboardShortcut: return "keyboardShortcut"; case .launchApplication: return "launchApplication"; case .openURL: return "openURL" }
    }
    public var descriptor: ActionDescriptor? { ActionKind(rawValue: type).map(ActionRegistry.descriptor) }
    public var isContinuous: Bool { descriptor?.capability == .scalar }
    private enum CodingKeys: String, CodingKey { case type, command, layout, deeplink, shortcutName, needsLocalSetup, shortcut, bundleIdentifier, url, executable, arguments, requiredFiles }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "localCommand": try checkFields(decoder, ["type", "executable", "arguments", "requiredFiles"]); self = .localCommand(executable: try c.decode(String.self, forKey: .executable), arguments: try c.decode([String].self, forKey: .arguments), requiredFiles: c.contains(.requiredFiles) ? try c.decode([String].self, forKey: .requiredFiles) : [])
        case "keyboardShortcut": try checkFields(decoder, ["type", "shortcut"]); self = .keyboardShortcut(try c.decode(ExtensionKeyboardShortcut.self, forKey: .shortcut))
        case "launchApplication": try checkFields(decoder, ["type", "bundleIdentifier"]); self = .launchApplication(bundleIdentifier: try c.decode(String.self, forKey: .bundleIdentifier))
        case "openURL": try checkFields(decoder, ["type", "url"]); self = .openURL(try c.decode(String.self, forKey: .url))
        case "windowLayout": try checkFields(decoder, ["type", "layout"]); self = .windowLayout(try c.decode(ExtensionWindowLayout.self, forKey: .layout))
        case "windowCommand": try checkFields(decoder, ["type", "command"]); self = .windowCommand(try c.decode(ExtensionWindowCommand.self, forKey: .command))
        case "volume": try checkFields(decoder, ["type"]); self = .volume
        case "brightness": try checkFields(decoder, ["type"]); self = .brightness
        case "raycastCommand":
            if c.contains(.needsLocalSetup) {
                try checkFields(decoder, ["type", "needsLocalSetup"])
                guard try c.decode(Bool.self, forKey: .needsLocalSetup) else { throw ExtensionDiagnostic(code: "invalid_setup_state", path: wirePath(decoder.codingPath) + ".needsLocalSetup", message: "Unbound actions must explicitly require local setup.") }
                self = .needsLocalSetup("raycastCommand")
            } else {
                try checkFields(decoder, ["type", "deeplink"]); self = .raycastCommand(deeplink: try c.decode(String.self, forKey: .deeplink))
            }
        case "macOSShortcut": try checkFields(decoder, ["type", "shortcutName"]); self = .macOSShortcut(shortcutName: try c.decode(String.self, forKey: .shortcutName))
        default: throw ExtensionDiagnostic(code: "unsupported_action", path: [wirePath(decoder.codingPath), "type"].filter { !$0.isEmpty }.joined(separator: "."), message: "Executable plugins and this action type are unsupported.")
        }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self); try c.encode(type, forKey: .type)
        switch self { case .localCommand(let executable, let arguments, let requiredFiles): try c.encode(executable, forKey: .executable); try c.encode(arguments, forKey: .arguments); if !requiredFiles.isEmpty { try c.encode(requiredFiles, forKey: .requiredFiles) }; case .windowLayout(let v): try c.encode(v, forKey: .layout); case .windowCommand(let v): try c.encode(v, forKey: .command); case .raycastCommand(let v): try c.encode(v, forKey: .deeplink); case .macOSShortcut(let v): try c.encode(v, forKey: .shortcutName); case .needsLocalSetup: try c.encode(true, forKey: .needsLocalSetup); case .volume, .brightness: break; case .keyboardShortcut(let v): try c.encode(v, forKey: .shortcut); case .launchApplication(let v): try c.encode(v, forKey: .bundleIdentifier); case .openURL(let v): try c.encode(v, forKey: .url) }
    }
}
/// Optional authoring metadata for an action dependency that users bind locally.
public struct ExtensionActionSlot: Codable, Equatable {
    public var capability: String
    public var provider: String
    public var required: Bool
    public var title: [String: String]
    public var summary: [String: String]
    public init(capability: String = "oneShot", provider: String = "raycast", required: Bool, title: [String: String], summary: [String: String]) {
        self.capability = capability; self.provider = provider; self.required = required; self.title = title; self.summary = summary
    }
    private enum CodingKeys: String, CodingKey { case capability, provider, required, title, summary }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["capability", "provider", "required", "title", "summary"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        capability = try c.decode(String.self, forKey: .capability); provider = try c.decode(String.self, forKey: .provider)
        required = try c.decode(Bool.self, forKey: .required); title = try c.decode([String: String].self, forKey: .title); summary = try c.decode([String: String].self, forKey: .summary)
    }
}
public struct ExtensionAction: Codable, Equatable {
    public var id: String
    public var name: String
    public var title: [String: String]?
    public var icon: ExtensionIcon?
    public var isEnabled: Bool
    public var configuration: ExtensionActionConfiguration
    public var slot: ExtensionActionSlot?
    public init(id: String, name: String, icon: ExtensionIcon? = nil, isEnabled: Bool = true,
                configuration: ExtensionActionConfiguration, slot: ExtensionActionSlot? = nil) {
        self.id = id; self.name = name; self.title = nil; self.icon = icon
        self.isEnabled = isEnabled; self.configuration = configuration; self.slot = slot
    }
    public func localizedName(locale: String) -> String { ExtensionLocalization.resolve(title ?? [:], locale: locale, fallback: name) }
    private enum CodingKeys: String, CodingKey { case id, name, title, icon, isEnabled, configuration, slot }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["id", "name", "title", "icon", "isEnabled", "configuration", "slot"])
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name)
        icon = c.contains(.icon) ? try c.decode(ExtensionIcon.self, forKey: .icon) : nil
        isEnabled = try c.decode(Bool.self, forKey: .isEnabled); configuration = try c.decode(ExtensionActionConfiguration.self, forKey: .configuration)
        title = try c.decodeIfPresent([String: String].self, forKey: .title)
        slot = try c.decodeIfPresent(ExtensionActionSlot.self, forKey: .slot)
    }
}

/// Host-selected language only; no preferences, resources or IO.
public enum ExtensionLocalization {
    public static func resolve(_ values: [String: String], locale: String, fallback: String = "") -> String {
        let tag = locale.replacingOccurrences(of: "_", with: "-")
        if let exact = values[tag] { return exact }
        let parts = tag.split(separator: "-").map(String.init)
        if parts.first?.lowercased() == "zh" {
            let traditional = parts.contains("Hant") || (!parts.contains("Hans") && parts.contains(where: { ["TW", "HK", "MO"].contains($0.uppercased()) }))
            if let value = values[traditional ? "zh-Hant" : "zh-Hans"] { return value }
        }
        var remaining = parts
        while !remaining.isEmpty {
            if let value = values[remaining.joined(separator: "-")] { return value }
            remaining.removeLast()
        }
        return values["en"] ?? fallback
    }
}

func diagnostic(_ code: String, _ path: String, _ message: String) -> ExtensionDiagnostic { .init(code: code, path: path, message: message) }
