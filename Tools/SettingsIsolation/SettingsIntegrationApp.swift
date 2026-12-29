import AppKit

/// Signed fixture owner for the production Settings helper and authenticated socket.
@main enum SettingsIntegrationApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = SettingsIntegrationDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor final class SettingsIntegrationDelegate: NSObject, NSApplicationDelegate {
    private var integration: SettingsIntegrationHost?
    private var terminationTask: Task<Void, Never>?
    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "--evidence"), args.indices.contains(index + 1),
              args[index + 1].hasPrefix("/") else { exit(1) }
        let root = URL(fileURLWithPath: args[index + 1], isDirectory: true)
        do {
            let integration = try SettingsIntegrationHost(root: root)
            self.integration = integration
            try integration.start()
        } catch {
            try? JSONSerialization.data(withJSONObject: ["message": String(describing: error)], options: [.sortedKeys])
                .write(to: root.appendingPathComponent("failure.json"), options: .atomic)
            exit(1)
        }
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let integration else { return .terminateNow }
        if terminationTask == nil {
            terminationTask = Task { @MainActor in
                await integration.stop()
                sender.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }
}
