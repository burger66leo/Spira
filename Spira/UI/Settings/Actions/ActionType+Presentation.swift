import Foundation
import SpiraExtensionKit

extension ActionType {
    var label: LocalizedStringResource {
        switch self {
        case .keyboardShortcut: L10n.Enums.keyboardShortcut
        case .launchApplication: L10n.Enums.launchApplication
        case .openURL: L10n.Enums.openURL
        case .localCommand: L10n.Enums.localCommand
        case .shellCommand: L10n.Enums.shellCommand
        case .appleScript: L10n.Enums.appleScript
        case .macOSShortcut: L10n.Enums.macOSShortcut
        case .raycastCommand: L10n.Enums.raycastCommand
        case .windowLayout: L10n.Settings.customWindowLayout
        case .windowCommand: L10n.Enums.windowCommand
        case .volume: L10n.Enums.volumeControl
        case .brightness: L10n.Enums.brightnessControl
        }
    }
}


extension ExtensionWindowCommand {
    var titleResource: LocalizedStringResource {
        switch self {
        case .leftThird: L10n.Enums.leftThird
        case .leftHalf: L10n.Enums.leftHalf
        case .leftTwoThirds: L10n.Enums.leftTwoThirds
        case .rightThird: L10n.Enums.rightThird
        case .rightHalf: L10n.Enums.rightHalf
        case .rightTwoThirds: L10n.Enums.rightTwoThirds
        case .topHalf: L10n.Enums.topHalf
        case .bottomHalf: L10n.Enums.bottomHalf
        case .topLeftQuarter: L10n.Enums.topLeftQuarter
        case .topRightQuarter: L10n.Enums.topRightQuarter
        case .bottomLeftQuarter: L10n.Enums.bottomLeftQuarter
        case .bottomRightQuarter: L10n.Enums.bottomRightQuarter
        case .centerThird: L10n.Enums.centerThird
        case .centerHalf: L10n.Enums.centerHalf
        case .center: L10n.Enums.centerWindow
        case .fillScreen: L10n.Enums.fillScreen
        case .restore: L10n.Enums.restore
        case .enterFullScreen: L10n.Enums.enterFullScreen
        case .exitFullScreen: L10n.Enums.exitFullScreen
        }
    }
}

extension ShortcutTestResult {
    var message: LocalizedStringResource {
        switch self {
        case .sent: L10n.Settings.shortcutSent
        case .invalid: L10n.Settings.shortcutInvalid
        case .unavailable, .failed: L10n.Settings.shortcutTestFailed
        case .suppressed: L10n.Settings.shortcutTestSuppressed
        }
    }
}
