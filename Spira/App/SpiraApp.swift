#if !SETTINGS_HELPER
import SwiftUI

@main struct SpiraApp: App {
    @NSApplicationDelegateAdaptor(AppCoordinator.self) private var coordinator
    var body: some Scene {
        // Settings commands route to the owner-managed helper; this process hosts no workspace.
        Settings {
            EmptyView()
        }
        .commands {
            SpiraUpdateCommands(updates: coordinator.updates)
            CommandGroup(replacing: .appSettings) {
                Button(L10n.System.openSpira) { coordinator.openMainWindow() }
                    .keyboardShortcut(",", modifiers: .command)
                    .disabled(RuntimeEnvironment.isPreviewHost)
            }
        }
    }
}

#endif
