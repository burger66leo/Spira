import Foundation

/// Launch options supported by Raycast. JSON strings remain intact for lossless editing.
public struct RaycastLaunchOptions: Codable, Equatable {
    public var launchType: String?
    public var argumentsJSON: String?
    public var contextJSON: String?
    public var fallbackText: String?
    public init(launchType: String? = nil, argumentsJSON: String? = nil, contextJSON: String? = nil, fallbackText: String? = nil) {
        self.launchType = launchType; self.argumentsJSON = argumentsJSON; self.contextJSON = contextJSON; self.fallbackText = fallbackText
    }
    fileprivate func validate() throws {
        if let launchType, !["userInitiated", "background"].contains(launchType) {
            throw diagnostic("invalid_launch_type", "launchType", "Use userInitiated or background.")
        }
        for (key, value) in [("arguments", argumentsJSON), ("context", contextJSON)] {
            if let value {
                guard let data = value.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data), object is [String: Any] else {
                    throw diagnostic("invalid_\(key)_json", key, "Supply a JSON object.")
                }
            }
        }
    }
}

/// A declarative command link, with no dependency on Raycast installation or execution.
public struct RaycastDeeplink: Equatable {
    public static let schemaPattern = "^raycast://extensions/(?:[A-Za-z0-9._-]|%[0-9A-Fa-f]{2})+/(?:[A-Za-z0-9._-]|%[0-9A-Fa-f]{2})+/(?:[A-Za-z0-9._-]|%[0-9A-Fa-f]{2})+(?:\\?(?:[^\\s#%]|%[0-9A-Fa-f]{2})*)?$(?![\\s\\S])"

    public let original: String
    public let owner: String
    public let extensionName: String
    public let commandName: String
    private let base: String
    private let queryItems: [String]
    private let options: RaycastLaunchOptions
    private static let knownKeys: Set<String> = ["launchType", "arguments", "context", "fallbackText"]

    public init(_ value: String) throws {
        guard !value.contains(where: { $0.isWhitespace || $0.isNewline || $0.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) }) else {
            throw diagnostic("invalid_deeplink", "deeplink", "Command links cannot contain whitespace or control characters.")
        }
        // Foundation may repair a bare '%' when parsing. Check the author's exact bytes first.
        let bytes = Array(value.utf8)
        for index in bytes.indices where bytes[index] == 37 {
            guard index + 2 < bytes.count, Self.isHex(bytes[index + 1]), Self.isHex(bytes[index + 2]) else {
                throw diagnostic("invalid_percent_encoding", "deeplink", "Percent escapes require two hexadecimal digits.")
            }
        }
        guard value.hasPrefix("raycast://extensions/"), let url = URLComponents(string: value),
              url.scheme == "raycast", url.host == "extensions", url.user == nil, url.password == nil,
              url.port == nil, url.fragment == nil else {
            throw diagnostic("invalid_deeplink", "deeplink", "Use raycast://extensions/owner/extension/command without credentials, port or fragment.")
        }
        let path = url.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false)
        guard path.count == 4, path[0].isEmpty else {
            throw diagnostic("invalid_deeplink", "deeplink", "A command link requires exactly owner, extension and command path segments.")
        }
        var identifiers: [String] = []
        for part in path.dropFirst() {
            guard let identifier = String(part).removingPercentEncoding,
                  ExtensionPackageValidator.validLocalID(identifier), identifier != ".", identifier != ".." else {
                throw diagnostic("invalid_deeplink", "deeplink", "Command path segments must be nonempty stable identifiers.")
            }
            identifiers.append(identifier)
        }
        let pieces = value.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        base = String(pieces[0])
        queryItems = pieces.count == 2 && !pieces[1].isEmpty ? pieces[1].split(separator: "&", omittingEmptySubsequences: false).map(String.init) : []
        var fields: [String: String] = [:]
        for item in queryItems {
            let (key, content) = try Self.decodeItem(item)
            if Self.knownKeys.contains(key) {
                guard fields[key] == nil else { throw diagnostic("duplicate_query_option", key, "Known launch options may appear only once.") }
                guard let content else { throw diagnostic("invalid_query_option", key, "Known launch options require a value.") }
                fields[key] = content
            }
        }
        let parsed = RaycastLaunchOptions(launchType: fields["launchType"], argumentsJSON: fields["arguments"], contextJSON: fields["context"], fallbackText: fields["fallbackText"])
        try parsed.validate()
        original = value; owner = identifiers[0]; extensionName = identifiers[1]; commandName = identifiers[2]; options = parsed
    }

    public var launchOptions: RaycastLaunchOptions { get throws { options } }

    /// Replaces only known options. Unknown query items retain their bytes, order and multiplicity.
    public func replacingOptions(_ options: RaycastLaunchOptions) throws -> String {
        try options.validate()
        if options == self.options { return original }
        var items = try queryItems.filter { !Self.knownKeys.contains(try Self.decodeItem($0).0) }
        for (key, value) in [("launchType", options.launchType), ("arguments", options.argumentsJSON), ("context", options.contextJSON), ("fallbackText", options.fallbackText)] {
            if let value { items.append(key + "=" + Self.encode(value)) }
        }
        return base + (items.isEmpty ? "" : "?" + items.joined(separator: "&"))
    }
    private static func decodeItem(_ item: String) throws -> (String, String?) {
        let pair = item.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        guard let key = String(pair[0]).removingPercentEncoding else {
            throw diagnostic("invalid_percent_encoding", "deeplink", "Query keys must use valid UTF-8 percent encoding.")
        }
        if pair.count == 1 { return (key, nil) }
        guard let value = String(pair[1]).removingPercentEncoding else {
            throw diagnostic("invalid_percent_encoding", "deeplink", "Query values must use valid UTF-8 percent encoding.")
        }
        return (key, value)
    }
    private static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~"))!
    }
    private static func isHex(_ byte: UInt8) -> Bool { (48...57).contains(byte) || (65...70).contains(byte) || (97...102).contains(byte) }
}
