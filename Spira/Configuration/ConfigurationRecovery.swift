import Foundation

/// Validated decoding for review; owns no disk location or writes.
enum ConfigurationRecovery {
    static func isRawCandidate(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "json" && !url.lastPathComponent.lowercased().hasSuffix(".metadata.json")
    }
    static func candidate(_ data: Data) throws -> SpiraConfiguration {
        try ConfigurationDocumentLimit.validate(data)
        let decoder = JSONDecoder()
        let candidate: SpiraConfiguration
        do {
            candidate = try decoder.decode(SpiraConfiguration.self, from: data)
        } catch ConfigurationError.unsupportedVersion(9) {
            candidate = try decoder.decode(SpiraConfiguration.self, from: upgradingEdgeSizes(in: data))
        }
        try ConfigurationValidator.validate(candidate)
        return candidate
    }

    /// Version 9 resolved every stored edge from its override or the document-wide size.
    /// Transfer those values into the new document without creating any App overrides.
    private static func upgradingEdgeSizes(in data: Data) throws -> Data {
        guard var document = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let defaults = document.removeValue(forKey: "edgeTriggerSize"),
              var profiles = document["profiles"] as? [[String: Any]] else {
            throw ConfigurationOperationError.invalidFormat
        }
        let decoder = JSONDecoder()
        let size = try decoder.decode(EdgeTriggerSize.self, from: JSONSerialization.data(withJSONObject: defaults, options: .fragmentsAllowed))
        guard size.isValid else { throw ConfigurationOperationError.invalidFormat }
        for index in profiles.indices {
            guard var edges = profiles[index]["edges"] as? [String: [String: Any]] else {
                throw ConfigurationOperationError.invalidFormat
            }
            for (edge, var override) in edges {
                guard let rawSettings = override["settings"], !(rawSettings is NSNull) else { continue }
                guard var settings = rawSettings as? [String: Any],
                      settings["triggerSize"] == nil,
                      let rect = settings.removeValue(forKey: "startRect") else {
                    throw ConfigurationOperationError.invalidFormat
                }
                let previousRect = try decoder.decode(NormalizedRect.self, from: JSONSerialization.data(withJSONObject: rect, options: .fragmentsAllowed))
                guard previousRect.x >= 0, previousRect.y >= 0,
                      previousRect.width > 0, previousRect.height > 0,
                      previousRect.x + previousRect.width <= 1, previousRect.y + previousRect.height <= 1 else {
                    throw ConfigurationOperationError.invalidFormat
                }
                let previousSize = settings.removeValue(forKey: "triggerSizeOverride")
                settings["triggerSize"] = previousSize.flatMap { $0 is NSNull ? nil : $0 } ?? defaults
                override["settings"] = settings
                edges[edge] = override
            }
            profiles[index]["edges"] = edges
        }
        document["schemaVersion"] = SpiraConfiguration.currentSchemaVersion
        document["profiles"] = profiles
        let upgraded = try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys, .withoutEscapingSlashes])
        try ConfigurationDocumentLimit.validate(upgraded)
        return upgraded
    }
}
