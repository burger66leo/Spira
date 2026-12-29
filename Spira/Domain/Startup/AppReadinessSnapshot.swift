import Foundation

struct AppReadinessSnapshot: Codable, Equatable {
    var accessibility = false
    var inputMonitoring = false
    var hardwareAvailable = true
    var deviceConnected = false
    var eventTapRunning = false
    var inputSession: UInt64 = 0
    var touchSequence: UInt64 = 0
    var hasReceivedFrame = false
    var actionsSuppressed = false
    var configurationAvailable = true

    var permissionsGranted: Bool { accessibility && inputMonitoring }
    var isReady: Bool { permissionsGranted && hardwareAvailable && deviceConnected && eventTapRunning && configurationAvailable }
}

enum OnboardingPlan {
    static let currentVersion = 1
    enum Kind: String, Codable { case firstRun, repair, review }
    enum Step: String, Codable, CaseIterable { case welcome, permissions, verification }
    static func launchKind(completedVersion: Int?) -> Kind? {
        // Preserve existing recorded versions; new installs record only verified completion.
        completedVersion == nil ? .firstRun : nil
    }
}

/// Private native intents; owner and mirror share commands, never authority.
enum ReadinessCommand: Codable, Equatable {
    case refresh, openSettings, showRecovery, dismissRecovery
    case finish
    case advance, back, showPermissions, reconnect, relaunch, quit
    case requestAccessibility, requestInputMonitoring
}
