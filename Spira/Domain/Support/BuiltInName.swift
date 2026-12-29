import Foundation

/// Explicit provenance for newly created defaults. Untagged names are user data. Unknown provenance tags are rejected.
/// Wire values are stable and are never translated. Only the current document contract is accepted.
enum BuiltInName: String, Codable, CaseIterable {
    case openFinder, openChatGPT, screenshot
    case leftThird, leftHalf, leftTwoThirds, rightThird, rightHalf, rightTwoThirds, fillScreen, restore
    case topHalf, topTwoThirds, bottomHalf, bottomTwoThirds
    case topLeftQuarter, topRightQuarter, bottomLeftQuarter, bottomRightQuarter, centerThird, centerHalf, centerWindow
    case enterFullScreen, exitFullScreen
    case volume, brightness
    case shuttleReverse, shuttleStop, shuttleForward
    case splitClip, rippleDelete, rippleTrimStart, rippleTrimEnd, addMarker
    case previousPage, nextPage, previousTab, nextTab, zoomOut, zoomIn
    case newTab, closeTab, newWindow, quickLook, openTerminal
    case openTerminalHere, copyPath, enclosingFolder

    case actionLocalCommand, actionKeyboardShortcut, actionLaunchApplication, actionOpenURL, actionShellCommand, actionAppleScript, actionMacOSShortcut, actionRaycastCommand, actionWindowLayout

    var canonicalName: String {
        switch self {
        case .actionKeyboardShortcut: "Keyboard Shortcut"
        case .actionLaunchApplication: "Launch Application"
        case .actionOpenURL: "Open URL"
        case .actionLocalCommand: "Local Command"
        case .actionShellCommand: "Shell Command"
        case .actionAppleScript: "AppleScript"
        case .actionMacOSShortcut: "macOS Shortcut"
        case .actionRaycastCommand: "Raycast Command"
        case .actionWindowLayout: "Custom window layout"

        case .splitClip: "Split"
        case .rippleDelete: "Ripple Delete"
        case .rippleTrimStart: "Trim Start to Playhead"
        case .rippleTrimEnd: "Trim End to Playhead"
        case .addMarker: "Add Marker"
        case .openFinder: "Open Finder"
        case .openChatGPT: "Open ChatGPT"
        case .screenshot: "Screenshot"
        case .leftThird: "Left Third"
        case .leftHalf: "Left Half"
        case .leftTwoThirds: "Left Two Thirds"
        case .rightThird: "Right Third"
        case .rightHalf: "Right Half"
        case .rightTwoThirds: "Right Two Thirds"
        case .topHalf: "Top Half"
        case .topTwoThirds: "Top Two Thirds"
        case .bottomHalf: "Bottom Half"
        case .bottomTwoThirds: "Bottom Two Thirds"
        case .fillScreen: "Fill Screen"
        case .restore: "Restore"
        case .enterFullScreen: "Enter Full Screen"
        case .exitFullScreen: "Exit Full Screen"
        case .topLeftQuarter: "Top Left Quarter"
        case .topRightQuarter: "Top Right Quarter"
        case .bottomLeftQuarter: "Bottom Left Quarter"
        case .bottomRightQuarter: "Bottom Right Quarter"
        case .centerThird: "Center Third"
        case .centerHalf: "Center Half"
        case .centerWindow: "Center, Keep Size"
        case .volume: "Volume"
        case .brightness: "Brightness"
        case .previousPage: "Back"
        case .nextPage: "Forward"
        case .previousTab: "Previous tab"
        case .nextTab: "Next tab"
        case .zoomOut: "Zoom out"
        case .zoomIn: "Zoom in"
        case .shuttleReverse: "Shuttle reverse"
        case .shuttleStop: "Shuttle stop"
        case .shuttleForward: "Shuttle forward"
        case .newTab: "New Tab"
        case .closeTab: "Close Tab"
        case .newWindow: "New Window"
        case .quickLook: "Quick Look"
        case .openTerminal: "Open Terminal"
        case .openTerminalHere: "Open Terminal Here"
        case .copyPath: "Copy Path"
        case .enclosingFolder: "Enclosing Folder"
        }
    }
}
