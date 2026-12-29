import Foundation

// Read-only probe: no app launch, permissions, hardware or user settings.
@main struct BundleProbe {
    static func main() throws {
        let bundleURL = URL(fileURLWithPath: CommandLine.arguments[1])
        guard let bundle = Bundle(url: bundleURL) else { fatalError("Not a bundle: \(bundleURL)") }
        let expected = ["en": "Save", "zh-Hans": "保存", "zh-Hant": "儲存", "ja": "保存", "fr": "Enregistrer", "it": "Salva", "de": "Sichern", "es": "Guardar"]
        for (language, value) in expected {
            guard bundle.path(forResource: language, ofType: "lproj") != nil else { fatalError("Missing locale \(language)") }
            let resource = LocalizedStringResource("common.save", table: "Common", locale: Locale(identifier: language), bundle: .atURL(bundleURL))
            guard String(localized: resource) == value else { fatalError("Translation lookup failed: \(language): \(String(localized: resource))") }
            let singular = ["en": "zone", "fr": "zone", "it": "zona", "de": "Zone", "es": "zona"]
            let other = ["en": "zones", "fr": "zones", "it": "zone", "de": "Zonen", "es": "zonas", "ja": "ゾーン", "zh-Hans": "个分区", "zh-Hant": "個分區"]
            for count in [0, 1, 2, 3, 1_000_000] {
                let plural = LocalizedStringResource("settings.zoneCount",
                    defaultValue: "\(count) zones", table: "Settings", locale: Locale(identifier: language), bundle: .atURL(bundleURL))
                let isSingular = count == 1 || (language == "fr" && count == 0)
                let suffix = (isSingular ? singular[language] : nil) ?? other[language]!
                let expectedValue = count.formatted(.number.locale(Locale(identifier: language))) + " " + suffix
                guard String(localized: plural) == expectedValue else { fatalError("Plural lookup failed: \(language): \(String(localized: plural)) != \(expectedValue)") }
            }
        }
        let catalogsURL = URL(fileURLWithPath: CommandLine.arguments[2])
        let catalogs = try FileManager.default.contentsOfDirectory(at: catalogsURL, includingPropertiesForKeys: nil).filter { $0.pathExtension == "xcstrings" }
        var checks = 0
        for catalogURL in catalogs {
            let data = try Data(contentsOf: catalogURL)
            let catalog = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            let strings = catalog["strings"] as! [String: [String: Any]]
            let table = catalogURL.deletingPathExtension().lastPathComponent
            for (key, entry) in strings {
                let translations = entry["localizations"] as! [String: [String: Any]]
                for (locale, value) in translations {
                    guard let unit = value["stringUnit"] as? [String: String] else { continue } // Plural behavior is exercised above.
                    let localeURL = URL(fileURLWithPath: bundle.path(forResource: locale, ofType: "lproj")!)
                    guard let localizedBundle = Bundle(url: localeURL) else { fatalError("Invalid locale bundle") }
                    let actual = localizedBundle.localizedString(forKey: key, value: nil, table: table)
                    guard actual == unit["value"] else { fatalError("Catalog/runtime mismatch: \(table):\(key):\(locale): \(actual)") }
                    checks += 1
                }
            }
        }
        print("Verified \(checks) compiled translations")
        print("Eight-language runtime lookup passed: \(bundleURL.lastPathComponent)")
    }
}
