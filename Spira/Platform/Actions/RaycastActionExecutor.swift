import AppKit
import SpiraExtensionKit

enum RaycastActionExecutor {
    @MainActor
    static func execute(_ value: String,
                        installed: () -> Bool = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.raycast.macos") != nil },
                        open: (URL) -> Bool = { NSWorkspace.shared.open($0) }) -> ActionResult {
        guard (try? RaycastDeeplink(value)) != nil, let url = URL(string: value) else {
            return .failed(String(localized: L10n.System.invalidRaycast))
        }
        guard installed() else {
            return .unavailable(String(localized: L10n.System.raycastNotInstalled))
        }
        return open(url) ? .requested : .failed(String(localized: L10n.System.raycastFailed))
    }

    @MainActor
    static func settingsTransport(permitted: @escaping () -> Bool) -> RaycastConnectionTransport {
        .init(available: true, status: {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.raycast.macos") == nil ? .missing : .installed
        }, test: { value in
            guard permitted() else { return .suppressed }
            guard (try? RaycastDeeplink(value)) != nil else { return .invalid }
            switch execute(value) {
            case .requested, .success: return .requested
            case .eligibility, .unavailable: return .unavailable
            case .failed, .providerDiagnostic: return .failed
            case .suppressed: return .suppressed
            }
        }, openInstall: {
            if let url = URL(string: "https://www.raycast.com/") { NSWorkspace.shared.open(url) }
        })
    }
}
