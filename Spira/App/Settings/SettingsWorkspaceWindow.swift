import AppKit

/// The accessory helper has no guaranteed foreground menu. Keep window commands
/// local to its responder chain, with views (including the shortcut recorder) first.
@MainActor final class SettingsWorkspaceWindow: NSWindow {
    var quitApplication: () -> Void = {}

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard event.type == .keyDown, modifiers == .command else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "w": performClose(nil)
        case "q": quitApplication()
        default: return false
        }
        return true
    }
}
