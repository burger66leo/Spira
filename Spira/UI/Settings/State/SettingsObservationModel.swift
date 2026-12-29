import Observation

/// Owns the passive touch subscription for one Settings workspace lifetime.
@MainActor @Observable final class SettingsObservationModel {
    let touches = TrackpadTouchDisplayModel()
    let dependencies: SettingsObservationDependencies
    init(dependencies: SettingsObservationDependencies) { self.dependencies = dependencies }
    func start(configuration: SpiraConfiguration, profile: AppProfile) { configure(configuration: configuration, profile: profile) }
    func configure(configuration: SpiraConfiguration, profile: AppProfile) {
        touches.configure(configuration: configuration.observationConfiguration(for: profile), transport: dependencies.touchTransport)
    }
    func profileChanged(configuration: SpiraConfiguration, profile: AppProfile) { configure(configuration: configuration, profile: profile) }
    func stop() { touches.stop() }
}
