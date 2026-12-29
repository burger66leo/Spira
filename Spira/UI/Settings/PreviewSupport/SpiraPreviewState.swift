#if DEBUG
import Foundation

/// Fresh scenario data, never shared across Canvas instances.
struct SpiraPreviewState {
    var size = SpiraWorkspaceMetrics.defaultContentSize
    var configuration = SpiraConfiguration.demo
    var selectedProfileID = AppProfile.defaultID
    var section = SettingsFeatureModel.Section.gestures
    var selectedGestureID: String? = nil
    var languageMode = AppLanguageMode.automatic
    var readinessStatus = AppReadinessSnapshot(accessibility: true, inputMonitoring: true,
        deviceConnected: true, eventTapRunning: true)
}

final class SpiraPreviewMemory {
    var configuration: SpiraConfiguration
    var hiddenGestureTemplates: Set<String> = []
    init(_ configuration: SpiraConfiguration) { self.configuration = configuration }
    var dependencies: SettingsDependencies {
        return SettingsDependencies(macOSShortcuts: MacOSShortcutCanvasFixture.catalog, applications: ApplicationActionCanvasFixture.catalog,
            load: { self.configuration }, configurationAccess: .memory(load: { self.configuration }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                guard self.configuration == previous else { throw ConfigurationStorageError.conflict }
            try ConfigurationValidator.validate(next)
            self.configuration = next
            }), chooseApplication: { nil },
            loadHiddenGestureTemplates: { self.hiddenGestureTemplates },
            saveHiddenGestureTemplates: { self.hiddenGestureTemplates = $0 })
    }
}
#endif
