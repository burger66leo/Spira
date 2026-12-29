import SpiraExtensionKit
import XCTest
import Observation
import SwiftUI
import AppKit

final class LocalizationTests: XCTestCase {
    @MainActor func testPackageTitlesAreSharedAcrossBuiltInAndImportedSourcesAndRenameDetaches() throws {
        let package = AppPackageResources.finder
        let bundled = try XCTUnwrap((try NativeContentCatalog(configuration: .withSampleAppDials, sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion)).packages.first { $0.id == "app.spira.finder" })
        let imported = try NativeContentPackage.imported(package, locale: "en")
        let original = try XCTUnwrap(bundled.operations.first?.action)
        XCTAssertEqual(original.title, imported.operations.first?.action.title)
        XCTAssertNil(original.builtInName)
        let previousLanguage = LocalizationContext.language.languageIdentifier
        defer { LocalizationContext.language.languageIdentifier = previousLanguage }
        for language in SpiraLanguagePolicy.supportedIdentifiers {
            LocalizationContext.language.languageIdentifier = language
            XCTAssertEqual(original.displayName, original.title?[language])
            XCTAssertEqual(imported.operations.first?.action.displayName, original.displayName)
            XCTAssertEqual(SpiraNameText(original).value, original.displayName)
        }
        XCTAssertEqual(ExtensionLocalization.resolve(try XCTUnwrap(original.title), locale: "zh-Hant"), "返回")
        LocalizationContext.language.languageIdentifier = "fr"
        var explicitEnglish = original
        explicitEnglish.setUserName(original.name)
        XCTAssertNil(explicitEnglish.title)
        XCTAssertEqual(explicitEnglish.displayName, "Back")
        XCTAssertEqual(original.displayName, "Retour")
        var renamed = original
        renamed.name = "My navigation"
        XCTAssertNil(renamed.title)
        XCTAssertEqual(renamed.displayName, "My navigation")
        XCTAssertEqual(try JSONDecoder().decode(SpiraAction.self, from: JSONEncoder().encode(original)), original)
        let config = SpiraConfiguration.withSampleAppDials
        let restored = try ConfigurationRecovery.candidate(ConfigurationSnapshot.encodeForStorage(config))
        XCTAssertEqual(restored, config)
    }

    func testLanguagePreferenceLoadsAllModesAndRecoversInvalidValues() throws {
        let name = "SpiraTests.Language.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(AppLanguagePreferences.load(preferences: .init(defaults: defaults)), .automatic)
        for mode in AppLanguageMode.allCases {
            try PreferenceStore(defaults: defaults).write(.text(mode.rawValue), for: .language)
            let reopened = try XCTUnwrap(UserDefaults(suiteName: name))
            XCTAssertEqual(AppLanguagePreferences.load(preferences: .init(defaults: reopened)), mode)
        }
        defaults.set("unsupported", forKey: AppPreference.language.key)
        XCTAssertEqual(AppLanguagePreferences.load(preferences: .init(defaults: defaults)), .automatic)
        XCTAssertEqual(defaults.string(forKey: AppPreference.language.key), "unsupported", "Read normalization must not rewrite storage")
        XCTAssertThrowsError(try PreferenceStore(defaults: defaults).write(.text("fr-FR"), for: .language))
    }

    @MainActor func testLanguageSwitchUpdatesResourcesAndPreservesConfiguration() throws {
        let previous = LocalizationContext.language.languageIdentifier
        defer { LocalizationContext.language.languageIdentifier = previous }
        let configuration = SpiraConfiguration.demo
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let before = try encoder.encode(configuration)
        for (mode, save, title) in [
            (AppLanguageMode.english, "Save", "Language"),
            (.japanese, "保存", "言語"),
            (.french, "Enregistrer", "Langue"),
            (.italian, "Salva", "Lingua"),
            (.german, "Sichern", "Sprache"),
            (.spanish, "Guardar", "Idioma"),
            (.simplifiedChinese, "保存", "语言"),
            (.traditionalChinese, "儲存", "語言")
        ] {
            AppLanguageComposition.apply(mode)
            XCTAssertEqual(LocalizationContext.locale.identifier, mode.rawValue)
            XCTAssertEqual(String(localized: L10n.Common.save), save)
            XCTAssertEqual(String(localized: L10n.Settings.language), title)
            // Independent overlays, AppKit and formatters share this injected context.
            XCTAssertEqual(L10n.System.openSpira.locale, mode.locale)
            XCTAssertEqual(String(localized: L10n.System.openSpira), resolve(L10n.System.openSpira, mode.rawValue))
            _ = configuration.actions.map(\.displayName)
            XCTAssertEqual(try encoder.encode(configuration), before)
        }
        AppLanguageComposition.apply(.automatic)
        XCTAssertNil(LocalizationContext.language.languageIdentifier)
        XCTAssertEqual(LocalizationContext.locale, LocalizationContext.systemLocale)
    }

    @MainActor func testLanguageOptionsUseNativeNamesInEveryInterfaceLanguage() {
        let previous = LocalizationContext.language.languageIdentifier
        defer { LocalizationContext.language.languageIdentifier = previous }
        let names: [(AppLanguageMode, String)] = [
            (.traditionalChinese, "繁體中文"), (.simplifiedChinese, "简体中文"),
            (.japanese, "日本語"), (.english, "English"), (.french, "Français"),
            (.italian, "Italiano"), (.german, "Deutsch"), (.spanish, "Español")
        ]
        for interface in AppLanguageMode.allCases {
            AppLanguageComposition.apply(interface)
            for (option, name) in names {
                XCTAssertEqual(String(localized: option.title), name, interface.rawValue + ":" + option.rawValue)
                // SwiftUI can resolve Text using the surrounding interface locale.
                XCTAssertEqual(resolve(option.title, interface.locale.identifier), name,
                               "Interface locale override: " + interface.rawValue + ":" + option.rawValue)
            }
            XCTAssertEqual(String(localized: AppLanguageMode.automatic.title), String(localized: L10n.Settings.languageAutomatic))
            XCTAssertEqual(AppLanguageMode.automatic.title.locale, LocalizationContext.locale)
        }
    }

    @MainActor func testResourceReadsObserveLanguageChanges() {
        let previous = LocalizationContext.language.languageIdentifier
        defer { LocalizationContext.language.languageIdentifier = previous }
        AppLanguageComposition.apply(.english)
        let changed = expectation(description: "Resource consumers refresh after language selection")
        withObservationTracking {
            _ = L10n.Common.save
        } onChange: {
            changed.fulfill()
        }
        AppLanguageComposition.apply(.traditionalChinese)
        wait(for: [changed], timeout: 1)
    }

    func testProductPolicyResolvesOrderedPreferencesAndRegions() {
        XCTAssertEqual(SpiraLanguagePolicy.supportedIdentifiers, ["zh-Hant", "zh-Hans", "ja", "en", "fr", "it", "de", "es"])
        XCTAssertEqual(AppLanguageMode.automatic.rawValue, "automatic")
        for (requested, expected) in [
            ("zh-TW", "zh-Hant"), ("zh-HK", "zh-Hant"), ("zh-MO", "zh-Hant"),
            ("zh-CN", "zh-Hans"), ("zh-SG", "zh-Hans"), ("zh", "zh-Hans"),
            ("zh-Hant-CN", "zh-Hant"), ("zh-Hans-HK", "zh-Hans"),
            ("ja-JP", "ja"), ("fr-CA", "fr"), ("it-IT", "it"),
            ("de-CH", "de"), ("es-MX", "es"), ("es-419", "es"), ("en-GB", "en"), ("fr_CA", "fr")
        ] {
            XCTAssertEqual(SpiraLanguagePolicy.resolve(nil, preferredLanguages: ["ko-KR", requested, "en"]), expected, requested)
            XCTAssertEqual(SpiraLanguagePolicy.resolve(requested, preferredLanguages: ["en"]), expected, requested)
        }
        for unsupported in ["", "ko-KR", "auto", "automatic", "---", "fr-?", "fr-notalocale", "zh-Latn", "ja-Latn", "fr-Cyrl"] {
            XCTAssertEqual(SpiraLanguagePolicy.resolve(unsupported, preferredLanguages: ["ja"]), "en", unsupported)
        }
        XCTAssertEqual(SpiraLanguagePolicy.resolve(nil, preferredLanguages: []), "en")
        XCTAssertEqual(SpiraLanguagePolicy.resolve(nil, preferredLanguages: ["ko", "ru"]), "en")
        XCTAssertEqual(SpiraLanguagePolicy.resolve("de", preferredLanguages: ["fr"]), "de")
    }

    @MainActor func testBundledMetadataRefreshesAfterSwitchWithoutRewritingUserNames() throws {
        let previous = LocalizationContext.language.languageIdentifier
        defer { LocalizationContext.language.languageIdentifier = previous }
        for mode in AppLanguageMode.allCases where mode != .automatic {
            AppLanguageComposition.apply(mode)
            let template = try XCTUnwrap((try! GestureSourceAdapter.definitions(from: AppPackageResources.windows, locale: mode.rawValue)).first { $0.reference.gestureID == "split" })
            XCTAssertEqual(template.displayTitle, String(localized: L10n.Settings.templateWindowSplit))
            let source = try XCTUnwrap(AppPackageResources.windows.content().gestures.first { $0.definition.id == "split" })
            XCTAssertEqual(template.displayTitle, source.definition.title[mode.rawValue])
            XCTAssertEqual(GestureSourceAdapter.localized(["fr": "Français", "en": "English"], locale: "fr-CA"), "Français")
            XCTAssertEqual(GestureSourceAdapter.localized(["en": "English"], locale: mode.rawValue), "English")
        }
    }

    @MainActor func testLongPermissionCopyReflowsInProductionRowsForEveryLanguage() {
        let previous = LocalizationContext.language.languageIdentifier
        defer { LocalizationContext.language.languageIdentifier = previous }
        for mode in AppLanguageMode.allCases where mode != .automatic {
            AppLanguageComposition.apply(mode)
            func height(_ width: CGFloat) -> CGFloat {
                let host = NSHostingView(rootView: SpiraSettingsRow(L10n.Onboarding.permissions,
                    subtitle: L10n.Onboarding.permissionMissingHelp, systemImage: "lock.shield") { EmptyView() }
                    .environment(\.locale, mode.locale).frame(width: width).fixedSize(horizontal: false, vertical: true))
                host.layoutSubtreeIfNeeded()
                return host.fittingSize.height
            }
            let narrow = height(300), wide = height(640)
            XCTAssertTrue(narrow.isFinite && wide.isFinite, mode.rawValue)
            XCTAssertGreaterThan(narrow, wide, "Long permission copy must reflow at narrow widths: " + mode.rawValue)
            XCTAssertGreaterThanOrEqual(wide, 36, "Wide rows retain the minimum control height: " + mode.rawValue)
        }
    }

    @MainActor func testNumberFormattingUsesSelectedLanguage() {
        let previous = LocalizationContext.language.languageIdentifier
        defer { LocalizationContext.language.languageIdentifier = previous }
        for mode in AppLanguageMode.allCases where mode != .automatic {
            AppLanguageComposition.apply(mode)
            let formatted = 1.5.formatted(.number.grouping(.never).locale(LocalizationContext.locale))
            XCTAssertEqual(formatted, [.french, .italian, .german, .spanish].contains(mode) ? "1,5" : "1.5", mode.rawValue)
        }
    }

    @MainActor func testPreviouslyCreatedResourcesKeepTheirLanguageSnapshot() {
        let previous = LocalizationContext.language.languageIdentifier
        defer { LocalizationContext.language.languageIdentifier = previous }
        AppLanguageComposition.apply(.english)
        let pendingResource = L10n.Common.save
        AppLanguageComposition.apply(.french)
        XCTAssertEqual(String(localized: pendingResource), "Save")
        XCTAssertEqual(String(localized: L10n.Common.save), "Enregistrer")
    }

    private func resolve(_ resource: LocalizedStringResource, _ language: String) -> String {
        var resource = resource
        resource.locale = Locale(identifier: language)
        return String(localized: resource)
    }

    func testActualTestBundleTranslations() {
        XCTAssertEqual(resolve(L10n.Common.save, "en"), "Save")
        XCTAssertEqual(resolve(L10n.Common.save, "zh-Hans"), "保存")
        XCTAssertEqual(resolve(L10n.Common.save, "zh-Hant"), "儲存")
        XCTAssertEqual(resolve(L10n.Enums.leftThird, "zh-Hant"), "左側三分之一")
        XCTAssertEqual(resolve(L10n.System.settingsWindow, "zh-Hans"), "Spira 设置")
    }

    func testVisibilitySwitchTranslations() {
        for (language, titles) in [
            ("en", ["Show icon in menu bar", "Show icon in Dock"]),
            ("zh-Hans", ["在菜单栏显示图标", "在 Dock 显示图标"]),
            ("zh-Hant", ["在選單列顯示圖示", "在 Dock 顯示圖示"])
        ] {
            XCTAssertEqual([L10n.Settings.showInMenuBar, L10n.Settings.showInDock].map {
                resolve($0, language)
            }, titles)
        }
    }

    func testLanguageFallbackAndChineseRegionMatching() {
        XCTAssertEqual(resolve(L10n.Common.save, "fr-FR"), "Enregistrer")
        let supported = SpiraLanguagePolicy.supportedIdentifiers
        XCTAssertEqual(Bundle.preferredLocalizations(from: supported, forPreferences: ["zh-CN"]).first, "zh-Hans")
        XCTAssertEqual(Bundle.preferredLocalizations(from: supported, forPreferences: ["zh-TW"]).first, "zh-Hant")
    }

    func testUnknownProvenanceAndRetiredGestureTagsAreRejected() throws {
        let action = SpiraConfiguration.demo.actions[0]
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(action)) as? [String: Any])
        json["builtInName"] = "future.name"
        XCTAssertThrowsError(try JSONDecoder().decode(SpiraAction.self, from: JSONSerialization.data(withJSONObject: json)))
        var gestureJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(SpiraConfiguration.demo.defaultProfile.gestureBindings[0])) as? [String: Any])
        gestureJSON["builtInName"] = "future.gesture"
        XCTAssertThrowsError(try JSONDecoder().decode(GestureBinding.self, from: JSONSerialization.data(withJSONObject: gestureJSON)))
    }

    func testPluralAndTypedArguments() {
        XCTAssertEqual(resolve(L10n.Settings.zoneCount(1), "en"), "1 zone")
        XCTAssertEqual(resolve(L10n.System.gestureOverlap("Top", "Left", "Safari"), "zh-Hans"),
                       "配置「Safari」中的手势「Top」与「Left」重叠。")
        XCTAssertEqual(resolve(L10n.System.unsupportedVersion(99), "zh-Hant"), "不支援的 Spira 設定版本：99。")
    }

    func testNewDefaultsCarryProvenanceAndRoundTrip() throws {
        let config = SpiraConfiguration.demo
        XCTAssertTrue(config.actions.allSatisfy { $0.builtInName != nil || $0.title != nil })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let before = try encoder.encode(config)
        for action in config.actions {
            for language in SpiraLanguagePolicy.supportedIdentifiers {
                if let title = action.title { XCTAssertFalse(ExtensionLocalization.resolve(title, locale: language).isEmpty) }
                else { _ = resolve(try XCTUnwrap(action.nameResource), language) }
            }
        }
        XCTAssertEqual(try encoder.encode(config), before, "Display must not alter stored data")
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: before), config)
    }

    func testUntaggedNamesAreNeverInferredFromIDOrText() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(SpiraConfiguration.demo)) as? [String: Any])
        var profiles = try XCTUnwrap(json["profiles"] as? [[String: Any]])
        func untag(_ actions: Any?) -> [[String: Any]] {
            (actions as? [[String: Any]] ?? []).map { original in var action = original; action.removeValue(forKey: "builtInName"); return action }
        }
        func stripNames(_ value: Any) -> Any {
            if let array = value as? [Any] { return array.map(stripNames) }
            guard var object = value as? [String: Any] else { return value }
            object.removeValue(forKey: "builtInName"); object.removeValue(forKey: "title")
            return object.mapValues(stripNames)
        }
        profiles = stripNames(profiles) as! [[String: Any]]
        json["profiles"] = profiles
        let legacy = try JSONDecoder().decode(SpiraConfiguration.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertTrue(legacy.actions.allSatisfy { $0.nameResource == nil })
        XCTAssertEqual(legacy.actions.first?.displayName, "Open Finder")
    }

    func testRenameClearsProvenanceAndBackupPreservesIt() throws {
        var config = SpiraConfiguration.demo
        config.fixtureAction(0) { $0.name = "我的 Finder" }
        XCTAssertNil(config.actions[0].builtInName)
        XCTAssertEqual(config.actions[0].displayName, "我的 Finder")
        let data = try ConfigurationSnapshot.encodeForStorage(config)
        let document = try ConfigurationRecovery.candidate(data)
        XCTAssertEqual(document.actions[0].name, "我的 Finder")
        XCTAssertNil(document.actions[0].builtInName)
        XCTAssertEqual(document.actions[1].builtInName, config.actions[1].builtInName)
    }

    func testMissingBundleCannotLookLocalized() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("bundle")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let missing = LocalizedStringResource("common.save", table: "Common", locale: Locale(identifier: "zh-Hant"), bundle: .atURL(root))
        XCTAssertEqual(String(localized: missing), "common.save")
    }
}
