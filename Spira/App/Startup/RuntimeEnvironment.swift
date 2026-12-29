import Foundation

/// Live launch composition reads the process; selectors accept explicit values.
extension RuntimeEnvironment {
    static var isPreviewHost: Bool { isPreviewHost(environment: ProcessInfo.processInfo.environment) }
}
