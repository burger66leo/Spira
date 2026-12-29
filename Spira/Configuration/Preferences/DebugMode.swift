import Foundation

/// Development-only action suppression, independent of persisted user preferences.
enum DebugMode {
    static let isEnabled: Bool = {
#if DEBUG
        return ProcessInfo.processInfo.environment["SPIRA_SUPPRESS_ACTIONS"] == "1"
#else
        return false
#endif
    }()
}
