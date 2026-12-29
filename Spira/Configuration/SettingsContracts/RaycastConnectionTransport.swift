import Foundation

enum RaycastConnectionStatus: Equatable { case unavailable, installed, missing }
enum RaycastConnectionTestResult: Equatable { case requested, unavailable, invalid, failed, suppressed }

/// Settings receives explicit operations; Canvas cannot launch an external application.
struct RaycastConnectionTransport {
    var available: Bool
    var status: () -> RaycastConnectionStatus
    var test: (String) -> RaycastConnectionTestResult
    var openInstall: () -> Void
    static let unavailable = Self(available: false, status: { .unavailable }, test: { _ in .suppressed }, openInstall: {})
}
