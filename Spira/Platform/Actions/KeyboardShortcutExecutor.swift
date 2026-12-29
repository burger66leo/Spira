import AppKit
import SpiraExtensionKit

/// App shortcuts use targeted delivery; standard screenshot shortcuts need the system event stream.
enum KeyboardShortcutExecutor {
    static func request(_ shortcut: ShortcutSpec, targetPID: pid_t?, trace: InputTrace? = nil,
                        foreground: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier },
                        permitted: () -> Bool = { AXIsProcessTrusted() },
                        post: (CGEvent, pid_t) -> Void = { $0.postToPid($1) },
                        postSystem: (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }) -> ActionResult {
        guard ExtensionActionConfiguration.keyboardShortcut(shortcut).diagnostics().isEmpty else {
            return .unavailable(String(localized: L10n.Settings.shortcutInvalid))
        }
        guard let pid = targetPID, pid > 0, foreground() == pid else {
            return .unavailable(String(localized: L10n.System.targetChanged))
        }
        guard permitted() else { return .unavailable(String(localized: L10n.Settings.shortcutTestFailed)) }
        let flags = shortcut.modifiers.reduce(CGEventFlags()) { value, modifier in
            switch modifier {
            case .command: value.union(.maskCommand)
            case .option: value.union(.maskAlternate)
            case .control: value.union(.maskControl)
            case .shift: value.union(.maskShift)
            }
        }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: shortcut.keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: shortcut.keyCode, keyDown: false) else {
            return .failed(String(localized: L10n.System.keyboardFailed))
        }
        down.flags = flags; up.flags = flags
        guard foreground() == pid, permitted() else { return .unavailable(String(localized: L10n.System.targetChanged)) }
        // Correlation is only attached during an explicitly enabled diagnostic run.
        if let trace {
            down.setIntegerValueField(.eventSourceUserData, value: Int64(bitPattern: trace.id))
            up.setIntegerValueField(.eventSourceUserData, value: Int64(bitPattern: trace.id))
        }
        if isSystemScreenshot(shortcut) {
            // PID delivery bypasses the system hotkey handler. Keep the same foreground
            // and permission checks, but let macOS handle its screenshot bindings.
            postSystem(down); postSystem(up)
        } else {
            post(down, pid); post(up, pid)
        }
        TriggerLatency.shared.mark(trace, .submitted)
        return .requested
    }

    private static func isSystemScreenshot(_ shortcut: ShortcutSpec) -> Bool {
        let modifiers = Set(shortcut.modifiers)
        // Physical 3/4/5; Control selects the clipboard variants of 3/4.
        return [20, 21, 23].contains(shortcut.keyCode) &&
            (modifiers == [.command, .shift] ||
             (shortcut.keyCode != 23 && modifiers == [.command, .shift, .control]))
    }
}
