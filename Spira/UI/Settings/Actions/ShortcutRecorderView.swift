import AppKit
import SwiftUI
import SpiraExtensionKit

struct ShortcutRecorderView: View {
    @Binding var shortcut: ShortcutSpec
    @State private var state = ShortcutRecordingState()
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                ShortcutKeyCapture(shortcut: shortcut, recording: state.recording, begin: { state.begin() },
                    cancel: { state.cancel() }, capture: { value in
                        if state.capture(value) { shortcut = value }
                    }).frame(minWidth: 180, minHeight: 32)
                if state.recording {
                    Button(L10n.Common.cancel) { state.cancel() }
                } else if !shortcut.display.isEmpty {
                    Button(L10n.Settings.shortcutClear) {
                        state.cancel(); shortcut = .init(keyCode: 0, modifiers: [], display: "")
                    }
                }
            }
            if state.invalid { Text(L10n.Settings.shortcutInvalid).font(.caption).foregroundStyle(SpiraColors.warningContent) }
        }.onDisappear { state.cancel() }
    }
}

struct ShortcutKeyCapture: NSViewRepresentable {
    let shortcut: ShortcutSpec
    let recording: Bool
    let begin: () -> Void
    let cancel: () -> Void
    let capture: (ShortcutSpec) -> Void
    func makeNSView(context: Context) -> RecorderView { RecorderView() }
    func updateNSView(_ view: RecorderView, context: Context) {
        view.recording = recording; view.begin = begin; view.cancel = cancel; view.capture = capture
        view.label.stringValue = recording ? String(localized: L10n.Settings.shortcutRecording)
            : shortcut.display.isEmpty ? String(localized: L10n.Settings.recordShortcut) : shortcut.display
        view.setAccessibilityLabel(view.label.stringValue)
        if recording { view.window?.makeFirstResponder(view) }
        else if view.window?.firstResponder === view { view.window?.makeFirstResponder(nil) }
    }
    static func dismantleNSView(_ view: RecorderView, coordinator: ()) {
        view.recording = false; view.begin = {}; view.cancel = {}; view.capture = { _ in }
        if view.window?.firstResponder === view { view.window?.makeFirstResponder(nil) }
    }
    final class RecorderView: NSView {
        let label = NSTextField(labelWithString: "")
        var recording = false
        var begin: () -> Void = {}
        var cancel: () -> Void = {}
        var capture: (ShortcutSpec) -> Void = { _ in }
        override var acceptsFirstResponder: Bool { true }
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true; layer?.cornerRadius = 7; layer?.borderWidth = 1
            refreshColors(); label.translatesAutoresizingMaskIntoConstraints = false; addSubview(label)
            NSLayoutConstraint.activate([label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
                label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
                label.centerYAnchor.constraint(equalTo: centerYAnchor)])
            setAccessibilityElement(true); setAccessibilityRole(.button)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refreshColors() }
        private func refreshColors() {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                layer?.borderColor = NSColor(SpiraColors.border).cgColor
                label.textColor = NSColor(SpiraColors.contentPrimary)
            }
        }
        override func mouseDown(with event: NSEvent) { begin(); window?.makeFirstResponder(self) }
        override func accessibilityPerformPress() -> Bool { begin(); window?.makeFirstResponder(self); return true }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard recording else { return false }
            keyDown(with: event); return true
        }
        override func resignFirstResponder() -> Bool { if recording { cancel() }; return super.resignFirstResponder() }
        override func keyDown(with event: NSEvent) {
            guard recording else {
                if [36, 49].contains(event.keyCode) { begin(); return }
                super.keyDown(with: event); return
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if event.keyCode == 53 && flags.intersection([.command, .option, .control, .shift]).isEmpty { cancel(); return }
            let choices: [(NSEvent.ModifierFlags, ShortcutModifier, String)] = [(.control, .control, "⌃"),
                (.option, .option, "⌥"), (.shift, .shift, "⇧"), (.command, .command, "⌘")]
            let selected = choices.filter { flags.contains($0.0) }
            let special: [UInt16: String] = [36: "↩", 48: "⇥", 49: "␣", 51: "⌫", 53: "⎋", 117: "⌦",
                123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟"]
            let key = special[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased() ?? ""
            guard !key.isEmpty else { return }
            capture(.init(keyCode: event.keyCode, modifiers: selected.map { $0.1 }, display: selected.map { $0.2 }.joined() + key))
        }
    }
}

#Preview("Shortcut · Record and clear") {
    @Previewable @State var shortcut = ShortcutSpec(keyCode: 48, modifiers: [.control], display: "⌃⇥")
    ShortcutRecorderView(shortcut: $shortcut).padding().frame(width: 420)
}
