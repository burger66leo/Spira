import Foundation
import SpiraExtensionKit

extension BuiltInName {
    var resource: LocalizedStringResource {
        switch self {
        case .actionKeyboardShortcut: L10n.Enums.keyboardShortcut
        case .actionLaunchApplication: L10n.Enums.launchApplication
        case .actionOpenURL: L10n.Enums.openURL
        case .actionLocalCommand: L10n.Enums.localCommand
        case .actionShellCommand: L10n.Enums.shellCommand
        case .actionAppleScript: L10n.Enums.appleScript
        case .actionMacOSShortcut: L10n.Enums.macOSShortcut
        case .actionRaycastCommand: L10n.Enums.raycastCommand
        case .actionWindowLayout: L10n.Settings.customWindowLayout

        case .splitClip: L10n.Enums.splitClip
        case .rippleDelete: L10n.Enums.rippleDelete
        case .rippleTrimStart: L10n.Enums.rippleTrimStart
        case .rippleTrimEnd: L10n.Enums.rippleTrimEnd
        case .addMarker: L10n.Enums.addMarker
        case .openFinder: L10n.Enums.openFinder
        case .openChatGPT: L10n.Enums.openChatGPT
        case .screenshot: L10n.Enums.screenshot
        case .leftThird: L10n.Enums.leftThird
        case .leftHalf: L10n.Enums.leftHalf
        case .leftTwoThirds: L10n.Enums.leftTwoThirds
        case .rightThird: L10n.Enums.rightThird
        case .rightHalf: L10n.Enums.rightHalf
        case .rightTwoThirds: L10n.Enums.rightTwoThirds
        case .topHalf: L10n.Enums.topHalf
        case .topTwoThirds: L10n.Enums.topTwoThirds
        case .bottomHalf: L10n.Enums.bottomHalf
        case .bottomTwoThirds: L10n.Enums.bottomTwoThirds
        case .fillScreen: L10n.Enums.fillScreen
        case .restore: L10n.Enums.restore
        case .enterFullScreen: L10n.Enums.enterFullScreen
        case .exitFullScreen: L10n.Enums.exitFullScreen
        case .topLeftQuarter: L10n.Enums.topLeftQuarter
        case .topRightQuarter: L10n.Enums.topRightQuarter
        case .bottomLeftQuarter: L10n.Enums.bottomLeftQuarter
        case .bottomRightQuarter: L10n.Enums.bottomRightQuarter
        case .centerThird: L10n.Enums.centerThird
        case .centerHalf: L10n.Enums.centerHalf
        case .centerWindow: L10n.Enums.centerWindow
        case .volume: L10n.Enums.volume
        case .brightness: L10n.Enums.brightness
        case .previousPage: L10n.Enums.previousPage
        case .nextPage: L10n.Enums.nextPage
        case .previousTab: L10n.Enums.previousTab
        case .nextTab: L10n.Enums.nextTab
        case .zoomOut: L10n.Enums.zoomOut
        case .zoomIn: L10n.Enums.zoomIn
        case .shuttleReverse: L10n.Enums.shuttleReverse
        case .shuttleStop: L10n.Enums.shuttleStop
        case .shuttleForward: L10n.Enums.shuttleForward
        case .newTab: L10n.Enums.newTab
        case .closeTab: L10n.Enums.closeTab
        case .newWindow: L10n.Enums.newWindow
        case .quickLook: L10n.Enums.quickLook
        case .openTerminal: L10n.Enums.openTerminal
        case .openTerminalHere: L10n.Enums.openTerminalHere
        case .copyPath: L10n.Enums.copyPath
        case .enclosingFolder: L10n.Enums.enclosingFolder
        }
    }
}

extension SpiraAction {
    /// A data/resource split lets SwiftUI preserve resources while AppKit accepts final values.
    var nameResource: LocalizedStringResource? {
        guard title == nil, let builtInName, name == builtInName.canonicalName else { return nil }
        return builtInName.resource
    }
    var displayName: String {
        if let title { return ExtensionLocalization.resolve(title, locale: LocalizationContext.locale.identifier, fallback: name) }
        if let resource = nameResource { return String(localized: resource) }
        return name.isEmpty ? String(localized: L10n.Settings.unnamedAction) : name
    }
}

extension GestureStartRegion {
    var title: LocalizedStringResource {
        switch self {
        case .top: L10n.Enums.top
        case .bottom: L10n.Enums.bottom
        case .left: L10n.Enums.left
        case .right: L10n.Enums.right
        case .center: L10n.Enums.center
        }
    }
}

extension GestureBinding {
    var displayName: String { String(localized: startRegion.title) }
}

extension AppProfile {
    /// Default profile is a program-owned scope label, rather than an editable app name.
    var displayName: String {
        bundleIdentifier ?? String(localized: L10n.Settings.globalProfile)
    }
}

extension AppLanguageMode {
    var locale: Locale {
        Locale(identifier: SpiraLanguagePolicy.resolve(languageIdentifier, preferredLanguages: Locale.preferredLanguages))
    }
    /// Explicit language names are invariant endonyms in every catalog locale.
    /// Automatic remains localized to the current interface.
    var title: LocalizedStringResource {
        switch self {
        case .japanese: L10n.Settings.languageJapanese
        case .french: L10n.Settings.languageFrench
        case .italian: L10n.Settings.languageItalian
        case .german: L10n.Settings.languageGerman
        case .spanish: L10n.Settings.languageSpanish
        case .automatic: L10n.Settings.languageAutomatic
        case .english: L10n.Settings.languageEnglish
        case .simplifiedChinese: L10n.Settings.languageSimplifiedChinese
        case .traditionalChinese: L10n.Settings.languageTraditionalChinese
        }
    }
}

extension AppAppearanceMode {
    var title: LocalizedStringResource {
        switch self {
        case .automatic: L10n.Settings.appearanceAutomatic
        case .light: L10n.Settings.appearanceLight
        case .dark: L10n.Settings.appearanceDark
        }
    }
}

extension ProfileGestureMode {
    var title: LocalizedStringResource {
        switch self {
        case .inherit: L10n.Settings.inheritGlobal
        case .custom: L10n.Settings.custom
        case .disabled: L10n.Common.disabled
        }
    }
}

extension ActionReference {
    func displayTitle(applicationName: (String) -> String? = { _ in nil }) -> String {
        let profile = bundleIdentifier.map { applicationName($0) ?? $0 } ?? String(localized: L10n.Settings.globalProfile)
        switch location {
        case .gesture(let region): return String(localized: L10n.System.gestureUsage(profile, String(localized: region.title)))
        case .dial: return String(localized: L10n.System.dialUsage(profile))
        }
    }
}

extension PackageConfigurationDefinition {
    func localized(_ values: [String: String], locale: String) -> String {
        let key = SpiraLanguagePolicy.resolve(locale, preferredLanguages: [])
        return values[locale] ?? values[key] ?? values[SpiraLanguagePolicy.fallbackIdentifier] ?? id
    }
}
