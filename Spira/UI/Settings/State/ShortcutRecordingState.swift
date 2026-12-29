import Foundation
import SpiraExtensionKit

/// Recording is local first-responder input. It never installs global monitors or sends keys.
struct ShortcutRecordingState {
    private(set) var recording = false
    private(set) var invalid = false
    mutating func begin() { recording = true; invalid = false }
    mutating func cancel() { recording = false; invalid = false }
    mutating func capture(_ shortcut: ShortcutSpec) -> Bool {
        guard recording else { return false }
        guard ExtensionActionConfiguration.keyboardShortcut(shortcut).diagnostics().isEmpty else {
            invalid = true; return false
        }
        cancel(); return true
    }
}
