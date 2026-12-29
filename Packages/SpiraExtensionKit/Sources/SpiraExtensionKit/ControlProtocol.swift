import Foundation

public enum ControlProtocol {
    public static let version = 11
    public static let cliVersion = 12
}

/// App control contract. Deliberately excluded from the standalone author SDK export.
public enum ControlValue: Codable, Equatable {
    case object([String: ControlValue]), array([ControlValue]), string(String), integer(Int64), number(Double), bool(Bool), null
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let x = try? c.decode(Bool.self) { self = .bool(x) }
        else if let x = try? c.decode(String.self) { self = .string(x) }
        else if let x = try? c.decode(Int64.self) { self = .integer(x) }
        else if let x = try? c.decode(Double.self), x.isFinite { self = .number(x) }
        else if let x = try? c.decode([String: ControlValue].self) { self = .object(x) }
        else { self = .array(try c.decode([ControlValue].self)) }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .object(let x): try c.encode(x)
        case .array(let x): try c.encode(x)
        case .string(let x): try c.encode(x)
        case .integer(let x): try c.encode(x)
        case .number(let x): try c.encode(x)
        case .bool(let x): try c.encode(x)
        case .null: try c.encodeNil()
        }
    }
    public subscript(_ key: String) -> ControlValue { object[key] ?? .null }
    public var object: [String: ControlValue] { if case .object(let x) = self { return x }; return [:] }
    public var array: [ControlValue] { if case .array(let x) = self { return x }; return [] }
    public var string: String? { if case .string(let x) = self { return x }; return nil }
    public var bool: Bool? { if case .bool(let x) = self { return x }; return nil }
    public var number: Double? { switch self { case .number(let x): return x; case .integer(let x): return Double(x); default: return nil } }
    public static func value<T: Encodable>(_ x: T) throws -> Self { try JSONDecoder().decode(Self.self, from: JSONEncoder().encode(x)) }
    public func decode<T: Decodable>(_ type: T.Type, path: String = "") throws -> T {
        do { return try JSONDecoder().decode(type, from: JSONEncoder().encode(self)) }
        catch { throw ControlFailure.decoding(error, prefix: path) ?? error }
    }
    public func require(_ key: String) throws -> String {
        guard let s = self[key].string, !s.isEmpty else { throw ControlFailure("control.required", path: key, message: "Supply a nonempty string.") }; return s
    }
    public func fields(_ allowed: Set<String>, required: Set<String> = [], path: String = "") throws {
        guard case .object(let values) = self else { throw ControlFailure("control.invalid_fields", path: path, message: "Expected a JSON object.") }
        let missing = required.subtracting(values.keys).sorted().first
        let unknown = Set(values.keys).subtracting(allowed).sorted().first
        if let field = missing ?? unknown {
            throw ControlFailure("control.invalid_fields", path: [path, field].filter { !$0.isEmpty }.joined(separator: "."),
                message: missing != nil ? "Supply the required field." : "Remove the unknown field. Allowed: " + allowed.sorted().joined(separator: ", "))
        }
    }
}
public struct ControlFailure: Error, Codable, LocalizedError {
    public let code: String
    public let path: String
    public let message: String
    public init(_ code: String, path: String = "", message: String) { self.code = code; self.path = path; self.message = message }
    /// Safe repair details: never echo input values or Foundation's debug description.
    public static func decoding(_ error: Error, prefix: String = "") -> ControlFailure? {
        let context: DecodingError.Context, code: String, message: String
        var missing: String?
        switch error {
        case DecodingError.keyNotFound(let key, let value):
            context = value; missing = key.stringValue; code = "control.missing_field"; message = "Supply the required field."
        case DecodingError.typeMismatch(_, let value):
            context = value; code = "control.invalid_type"; message = "Value has the wrong JSON type."
        case DecodingError.valueNotFound(_, let value):
            context = value; code = "control.missing_value"; message = "Supply a non-null value."
        case DecodingError.dataCorrupted(let value):
            context = value; code = "control.invalid_value"; message = "Value does not match the declared format."
        default: return nil
        }
        var parts = context.codingPath.map(\.stringValue)
        if let missing { parts.append(missing) }
        if !prefix.isEmpty { parts.insert(prefix, at: 0) }
        return .init(code, path: parts.joined(separator: "."), message: message)
    }
    public var errorDescription: String? { message }
}
public struct ControlRequest: Codable {
    public var controlProtocolVersion = ControlProtocol.version
    public var id: String
    public var command: String
    public var arguments: ControlValue
    public init(id: String = UUID().uuidString, command: String, arguments: ControlValue = .object([:])) {
        self.id = id; self.command = command; self.arguments = arguments
    }
    public init(from decoder: Decoder) throws {
        try checkFields(decoder, ["controlProtocolVersion", "id", "command", "arguments"])
        let value = try ControlValue(from: decoder)
        guard value["controlProtocolVersion"].number == Double(ControlProtocol.version) else { throw ControlFailure("control.unsupported_protocol", message: "Control protocol \(ControlProtocol.version) is required.") }
        self.init(id: try value.require("id"), command: try value.require("command"), arguments: value["arguments"])
    }
}
public struct ControlResponse: Codable {
    public var cliProtocolVersion = ControlProtocol.cliVersion
    public var controlProtocolVersion = ControlProtocol.version
    public let requestID: String
    public let command: String
    public let ok: Bool
    public let status: String
    public let revision: String?
    public let host: ControlValue
    public let data: ControlValue
    public let diagnostics: [ControlFailure]
    public let commitState: String
    public init(request: ControlRequest, data: ControlValue = .object([:]), revision: String? = nil,
                host: ControlValue = .object([:]), failure: ControlFailure? = nil, commitState: String = "not-started") {
        requestID = request.id; command = request.command; ok = failure == nil
        status = failure == nil ? "completed" : "failed"; self.revision = revision
        self.host = host; self.data = data; diagnostics = failure.map { [$0] } ?? []; self.commitState = commitState
    }
}

public enum ControlOperationRegistry {
    /// name → allowed payload fields. Identity/type are common to every operation.
    public static let fields: [String: Set<String>] = [
        "profile.create": ["bundleIdentifier"], "profile.enable": ["profile"], "profile.disable": ["profile"], "profile.remove": ["profile", "existing"],
        "package.import": ["package", "offerID"], "package.update": ["package", "offerID"], "package.remove": ["packageID"],
        "gesture.apply": ["source", "gestureID", "destination", "placement", "existing"],
        "configuration.apply": ["source", "configurationID", "parts", "destination"],
        "gesture.enable": ["profile", "edge"], "gesture.disable": ["profile", "edge"], "gesture.inherit": ["profile", "edge"],
        "gesture.customize": ["profile", "edge"], "gesture.replace": ["profile", "edge", "interaction", "existing"],
        "gesture.structure": ["profile", "edge", "interaction"],
        "gesture.tune": ["profile", "edge", "parameters", "presentation"],
        "operation.set": ["profile", "edge", "slot", "action", "source", "operationID", "actionID", "presetID", "existing"],
        "operation.remove": ["profile", "edge", "slot", "existing"],
        "gesture.assign": ["profile", "edge", "slot", "action", "source", "operationID", "actionID", "presetID", "existing"],
        "preset.apply": ["profile", "edge", "slot", "presetID", "existing"],
        "dial.set": ["profile", "operations", "existing"], "dial.insert": ["profile", "action", "source", "operationID", "actionID", "presetID", "before"],
        "dial.remove": ["profile", "itemID"], "dial.reorder": ["profile", "itemIDs"],
        "dial.enable": ["profile"], "dial.disable": ["profile"], "dial.reset": ["profile"], "dial.haptic": ["profile", "enabled"],
        "preset.save": ["name", "action", "actionID"], "preset.rename": ["presetID", "name"], "preset.remove": ["presetID", "existing"]
    ]
    public static func required(_ name: String) -> Set<String> {
        var keys: Set<String> = ["id", "type"]
        if name.hasPrefix("profile."), name != "profile.create" { keys.insert("profile") }
        if (name.hasPrefix("gesture.") && name != "gesture.apply") || name.hasPrefix("dial.") || name.hasPrefix("operation.") || name == "preset.apply" { keys.insert("profile") }
        if name.hasPrefix("gesture.") { if name != "gesture.assign" && name != "gesture.apply" { keys.insert("edge") } }
        switch name {
        case "profile.create": keys.insert("bundleIdentifier")
        case "profile.remove": keys.insert("existing")
        case "package.import", "package.update": break
        case "package.remove": keys.insert("packageID")
        case "gesture.apply": keys.formUnion(["source", "gestureID", "destination", "placement", "existing"])
        case "configuration.apply": keys.formUnion(["source", "configurationID", "parts", "destination"])
        case "gesture.replace": keys.formUnion(["interaction", "existing"])
        case "gesture.structure": keys.insert("interaction")
        case "operation.set", "operation.remove", "gesture.assign", "preset.apply": keys.insert("slot")
        case "dial.set": keys.formUnion(["operations", "existing"])
        case "dial.remove": keys.insert("itemID")
        case "dial.reorder": keys.insert("itemIDs")
        case "dial.haptic": keys.insert("enabled")
        case "preset.save": keys.insert("name")
        case "preset.rename": keys.formUnion(["presetID", "name"])
        case "preset.remove": keys.formUnion(["presetID", "existing"])
        default: break
        }
        if name == "operation.remove" { keys.insert("existing") }
        if name == "preset.apply" { keys.insert("presetID") }
        return keys
    }
    private static let text: ControlValue = .object(["type": .string("string"), "minLength": .number(1)])
    private static func object(_ properties: [String: ControlValue], required: [String] = []) -> ControlValue {
        .object(["type": .string("object"), "properties": .object(properties),
                 "required": .array(required.map(ControlValue.string)), "additionalProperties": .bool(false)])
    }
    private static func choice(_ values: [String]) -> ControlValue { .object(["type": .string("string"), "enum": .array(values.map(ControlValue.string))]) }
    private static func variants(_ values: [ControlValue]) -> ControlValue { .object(["type": .string("object"), "oneOf": .array(values)]) }
    private static func tagged(_ kind: String, _ properties: [String: ControlValue] = [:], required: [String] = []) -> ControlValue {
        object(properties.merging(["kind": .object(["const": .string(kind)])]) { _, new in new }, required: ["kind"] + required)
    }
    private static func schemaValue(_ value: [String: Any]) -> ControlValue {
        try! JSONDecoder().decode(ControlValue.self, from: JSONSerialization.data(withJSONObject: value))
    }
    private static func authorReference(_ fragment: String) -> ControlValue {
        .object(["type": .string("object"), "$ref": .string("https://spira.app/schemas/" + fragment),
                 "description": .string("Resolve from the offline schemas returned by spira extension schema --json.")])
    }
    private static var actionSelector: ControlValue {
        var shape = object(["action": fieldSchema("action"), "source": fieldSchema("source"), "operationID": text, "actionID": text, "presetID": text]).object
        shape["oneOf"] = .array(["action", "source", "actionID", "presetID"].map { key in
            .object(["required": .array([key].map(ControlValue.string))])
        })
        shape["dependentRequired"] = .object(["source": .array([.string("operationID")])])
        return .object(shape)
    }
    public static func fieldSchema(_ key: String) -> ControlValue {
        switch key {
        case "depth", "length": return .object(["type": .string("number")])
        case "profile": return variants([object(["id": text], required: ["id"]), object(["local": text], required: ["local"])])
        case "source": return variants([object(["local": text], required: ["local"]),
            object(["packageID": text, "packageVersion": text, "contentHash": text], required: ["packageID", "packageVersion", "contentHash"])])
        case "destination": return variants([tagged("global"), tagged("application", ["bundleIdentifier": text], required: ["bundleIdentifier"])])
        case "placement": return variants([tagged("dial"), tagged("edge", ["edge": choice(["top", "bottom", "left", "right"])], required: ["edge"])])
        case "slot": return variants([
            tagged("dial", ["id": text]), tagged("continuous"), tagged("tap", ["id": text]), tagged("template", ["id": text], required: ["id"]),
            tagged("stage", ["index": .object(["type": .string("integer"), "minimum": .number(0), "maximum": .number(64)]), "negative": .object(["type": .string("boolean")])], required: ["index", "negative"]),
            tagged("shuttle", ["role": choice(["reverse", "stop", "forward"])], required: ["role"])])
        case "parts": return .object(["type": .string("object"), "minProperties": .number(1), "additionalProperties": choice(["keep", "replace"])])
        case "action":
            // The shared descriptors also include native-only shell/AppleScript fields.
            let configurations = ActionRegistry.descriptors.map { schemaValue($0.configurationSchema) }
            return object(["name": text, "title": .object(["type": .string("object"), "additionalProperties": .object(["type": .string("string")])]),
                "configuration": variants(configurations + [object(["type": choice(ActionKind.allCases.map(\.rawValue)), "needsLocalSetup": .object(["const": .bool(true)])], required: ["type", "needsLocalSetup"])]),
                "isEnabled": .object(["type": .string("boolean")])], required: ["name", "configuration"])
        case "package": return authorReference("extension-package.schema.json")
        case "parameters": return .object(["type": .string("object"), "anyOf": .array(["staged", "continuous"].map { schemaValue(GestureParameterRegistry.schema(mode: $0)) })])
        case "trigger": return schemaValue(GestureTriggerConfiguration.schema)
        case "valueMapping": return schemaValue(ExtensionValueMapping.schema)
        case "target": return variants([object(["global": .object(["const": .bool(true)])], required: ["global"]),
            object(["bundleIdentifier": text, "displayName": text], required: ["bundleIdentifier"])])
        case "interaction":
            let stage = object(["negativeActionID": text, "positiveActionID": text], required: ["negativeActionID", "positiveActionID"])
            let continuous = object(["actionID": text, "valueMapping": fieldSchema("valueMapping"),
                "valueMappingPolicy": schemaValue(ExtensionValueMappingPolicy.schema),
                "valueMappingPresets": .object(["type": .string("array"), "items": schemaValue(ExtensionValueMappingPreset.schema)])])
            let shuttle = object(["reverseActionID": text, "stopActionID": text, "forwardActionID": text], required: ["reverseActionID", "stopActionID", "forwardActionID"])
            func recipe(_ mode: String, _ presentation: [String], _ key: String, _ payload: ControlValue) -> ControlValue {
                object(["mode": .object(["const": .string(mode)]), "presentation": choice(presentation), key: payload], required: ["mode", "presentation", key])
            }
            return variants([recipe("staged", ["regions", "rail"], "stages", .object(["type": .string("array"), "items": stage])),
                recipe("continuous", ["rail"], "control", continuous), recipe("shuttle", ["regions", "rail"], "control", shuttle),
                recipe("rotary", ["ring"], "actionIDs", .object(["type": .string("array"), "items": text]))])
        case "enabled": return .object(["type": .string("boolean")])
        case "operations": return .object(["type": .string("array"), "maxItems": .number(5), "items": actionSelector])
        case "itemIDs": return .object(["type": .string("array"), "maxItems": .number(5), "uniqueItems": .bool(true), "items": text])
        case "edge": return choice(["top", "bottom", "left", "right"])
        case "presentation": return choice(["regions", "rail", "ring"])
        default: return text
        }
    }
    public static func validate(_ value: ControlValue) throws {
        let type = try value.require("type")
        guard let fields = fields[type] else { throw ControlFailure("control.unsupported_operation", path: type, message: "Unknown configuration operation.") }
        try value.fields(fields.union(["id", "type"]), required: required(type))
        for (key, item) in value.object {
            let valid: Bool
            switch fieldSchema(key)["type"].string {
            case "object": if case .object = item { valid = true } else { valid = false }
            case "array": if case .array = item { valid = true } else { valid = false }
            case "boolean": valid = item.bool != nil
            case "number": valid = item.number?.isFinite == true
            default: valid = item.string?.isEmpty == false
            }
            guard valid else { throw ControlFailure("control.invalid_type", path: key, message: "Value does not match the declared operation schema.") }
        }
        if type == "gesture.tune", Set(value.object.keys).isDisjoint(with: ["parameters", "presentation"]) {
            throw ControlFailure("control.empty_edit", message: "Supply at least one tuning field.")
        }
    }
    public static var schema: ControlValue {
        .object(["$schema": .string("https://json-schema.org/draft/2020-12/schema"), "oneOf": .array(fields.keys.sorted().map { name in
            var properties = Dictionary(uniqueKeysWithValues: fields[name]!.union(["id", "type"]).map { ($0, fieldSchema($0)) })
            properties["type"] = .object(["const": .string(name)])
            if ["profile.remove", "operation.remove", "preset.remove"].contains(name) { properties["existing"] = .object(["const": .string("remove")]) }
            if ["gesture.replace", "gesture.apply", "dial.set"].contains(name) { properties["existing"] = .object(["const": .string("replace")]) }
            var shape: [String: ControlValue] = ["type": .string("object"), "properties": .object(properties), "required": .array(required(name).sorted().map(ControlValue.string)), "additionalProperties": .bool(false)]
            if ["package.import", "package.update"].contains(name) { shape["oneOf"] = .array(["package", "offerID"].map { .object(["required": .array([.string($0)])]) }) }
            if ["operation.set", "gesture.assign", "dial.insert", "preset.save"].contains(name) { shape["oneOf"] = .array(["action", "source", "actionID", "presetID"].filter { fields[name]!.contains($0) }.map { key in
                .object(["required": .array([key].map(ControlValue.string))]) }) }
            if fields[name]!.contains("slot") {
                shape["allOf"] = .array([.object([
                    "if": .object(["properties": .object(["slot": .object(["properties": .object(["kind": choice(["continuous", "stage", "tap", "template", "shuttle"])])])])]),
                    "then": .object(["required": .array([.string("edge")])])])])
            }
            if fields[name]!.contains("operationID") { shape["dependentRequired"] = .object(["source": .array([.string("operationID")])]) }
            return .object(shape)
        })])
    }
    public static var discovery: ControlValue {
        .array(fields.keys.sorted { left, right in
            if (left == "gesture.assign") != (right == "gesture.assign") { return right == "gesture.assign" }
            return left < right
        }.map { name in .object([
            "name": .string(name), "invocation": .string("batchOperation"), "via": .string("config plan"),
            "scope": .string("configuration.write"), "effect": .string("configuration"),
            "fields": .array(fields[name]!.sorted().map(ControlValue.string)),
            "requiredFields": .array(required(name).sorted().map(ControlValue.string)),
            "recommended": .bool(name != "gesture.assign"), "preferredOperation": .string(name == "gesture.assign" ? "operation.set" : name)]) })
    }
}

public enum ControlCommandRegistry {
    public static func preferredName(_ name: String) -> String { name == "config.read" ? "profile.list" : name == "gesture.assign" ? "operation.set" : name }
    /// Planning, restore/recover and undo only retain candidates; they do not persist.
    public static func writes(_ name: String) -> Bool { ["config.apply", "preference.set", "preference.reset", "catalog.visibility"].contains(name) }

    public static let pageFields: Set<String> = ["limit", "cursor"]
    public static let fields: [String: Set<String>] = {
        var d: [String: Set<String>] = [
            "app.status": [], "app.capabilities": [], "app.resolve": ["query"],
            "gesture.summary": pageFields.union(["target"]), "gesture.show": ["target", "edge"],
            "gesture.prepare": ["target", "edge", "operation", "expectedRevision", "execution"],
            "request.status": ["requestID"],
            "config.schema": [], "config.plan": ["input"], "config.apply": ["planID", "expectedRevision"], "config.discard": ["planID"], "config.undo": ["requestID", "expectedRevision"],
            "config.restore": ["input", "expectedRevision"], "config.recover": ["input", "expectedRevision", "diskRevision"],
            "config.export": ["purpose"], "config.read": pageFields,
            "profile.list": pageFields, "profile.describe": ["profileID"],
            "catalog.list": pageFields.union(["kind", "packageID", "gestureType", "placement", "destination"]), "catalog.describe": ["id", "kind", "packageID"],
            "package.available": pageFields, "package.list": pageFields, "package.describe": ["id"],
            "gesture.parameters": ["mode"], "gesture.list": pageFields.union(["profileID"]), "gesture.describe": pageFields.union(["profileID", "edge"]),
            "dial.describe": ["profileID"],
            "operation.describe": pageFields.union(["profileID", "edge"]),
            "preset.list": pageFields, "preset.describe": pageFields.union(["id"]),
            "preference.list": [], "preference.get": ["key"], "preference.describe": ["key"],
            "preference.set": ["key", "value", "expectedRevision"], "preference.reset": ["key", "expectedRevision"],
            "catalog.visibility": ["source", "gestureID", "visible", "expectedRevision"], "backup.list": pageFields, "backup.describe": ["id"], "diagnostic.check": []
        ]
        for (name, fields) in ControlOperationRegistry.fields { if d[name] == nil { d[name] = fields.union(["input", "expectedRevision"]) } }
        return d
    }()
    public static var discovery: ControlValue {
        .array(fields.keys.sorted().map { name in .object(["name": .string(name), "fields": .array(fields[name]!.sorted().map(ControlValue.string)),
            "invocation": .string("controlProtocol"), "recommended": .bool(preferredName(name) == name), "preferredCommand": .string(preferredName(name)),
            "transactionOperation": .bool(ControlOperationRegistry.fields[name] != nil), "controlProtocolVersion": .number(Double(ControlProtocol.version))]) })
    }
}
