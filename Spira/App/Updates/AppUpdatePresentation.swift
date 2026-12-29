import Combine
import Foundation
import SwiftUI

/// Mirrored updater state and commands. This type cannot start an updater.
@MainActor class AppUpdatePresentation: NSObject, ObservableObject {
    var remoteAction: ((SettingsUpdateCommand) -> Void)?
    private var applyingRemote = false
    @Published var installedVersion = "—"
    @Published var canCheckForUpdates = false
    @Published var isConfigured = false
    @Published var automaticallyChecksForUpdates = false { didSet { if !applyingRemote { automaticChanged() } } }
    @Published var includesBetaUpdates = false { didSet { if !applyingRemote { betaChanged() } } }
    func automaticChanged() { remoteAction?(.automatic(automaticallyChecksForUpdates)) }
    func betaChanged() { remoteAction?(.beta(includesBetaUpdates)) }
    func checkForUpdates() { remoteAction?(.check) }
    func receivePresentation(_ snapshot: SettingsUpdateSnapshot) {
        applyingRemote = true; defer { applyingRemote = false }
        installedVersion = snapshot.version; isConfigured = snapshot.configured; canCheckForUpdates = snapshot.canCheck
        automaticallyChecksForUpdates = snapshot.automatic; includesBetaUpdates = snapshot.beta
    }
}

struct SpiraUpdateCommands: Commands {
    @ObservedObject var updates: AppUpdatePresentation
    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(L10n.System.checkForUpdates) { updates.checkForUpdates() }
                .disabled(!updates.canCheckForUpdates)
        }
    }
}
