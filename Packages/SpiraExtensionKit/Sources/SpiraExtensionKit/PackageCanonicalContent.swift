import Foundation

extension ExtensionPackage {
    /// Stable content identity excludes only workspace file locators, never resolved content.
    public func canonicalContentData() throws -> Data {
        let issues = ExtensionPackageValidator.validate(self)
        guard issues.isEmpty else { throw ExtensionPackageError(diagnostics: issues) }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        var root = try JSONSerialization.jsonObject(with: encoder.encode(self)) as! [String: Any]
        var metadata = root["manifest"] as! [String: Any]; metadata.removeValue(forKey: "gestures")
        root["manifest"] = metadata
        return try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
    }
}
