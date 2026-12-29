import Foundation
import SpiraExtensionKit

/// One Settings session captures one target; tests never fall back to another foreground app.
@MainActor final class ShortcutTestService {
    let targetName: String?
    private let permitted: () -> Bool
    private let suppressed: () -> Bool
    private let activate: () async -> Bool
    private let send: (ShortcutSpec) async -> ShortcutTestResult
    private var busy = false
    init(targetName: String? = nil, suppressed: @escaping () -> Bool = { false }, permitted: @escaping () -> Bool = { false },
         activate: @escaping () async -> Bool = { false },
         send: @escaping (ShortcutSpec) async -> ShortcutTestResult = { _ in .unavailable }) {
        self.suppressed = suppressed
        self.targetName = targetName; self.permitted = permitted; self.activate = activate; self.send = send
    }
    func test(_ shortcut: ShortcutSpec, valid: () -> Bool = { true }) async -> ShortcutTestResult {
        guard !busy, valid() else { return .unavailable }
        guard ExtensionActionConfiguration.keyboardShortcut(shortcut).diagnostics().isEmpty else { return .invalid }
        if suppressed() { return .suppressed }
        guard targetName != nil, permitted() else { return .unavailable }
        busy = true; defer { busy = false }
        guard await activate(), !Task.isCancelled, permitted() else { return .unavailable }
        guard valid() else { return .unavailable }
        if suppressed() { return .suppressed }
        return await send(shortcut)
    }
    var transport: ShortcutTestTransport { .init(targetName: targetName, test: { [weak self] in await self?.test($0) ?? .unavailable }) }
}
