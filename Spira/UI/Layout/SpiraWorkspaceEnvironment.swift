import SwiftUI

private struct SpiraWorkspaceMetricsKey: EnvironmentKey {
    static let defaultValue = SpiraWorkspaceMetrics(size: SpiraWorkspaceMetrics.defaultContentSize)
}
extension EnvironmentValues {
    var spiraWorkspaceMetrics: SpiraWorkspaceMetrics {
        get { self[SpiraWorkspaceMetricsKey.self] }
        set { self[SpiraWorkspaceMetricsKey.self] = newValue }
    }
}
