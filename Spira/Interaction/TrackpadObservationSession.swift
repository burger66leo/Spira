import Foundation

/// Consumes production recognizers' values, never applies their platform effects.
final class TrackpadObservationSession {
    private(set) var configuration: TrackpadObservationConfiguration
    private var pendingConfiguration: TrackpadObservationConfiguration?
    private var engine: InteractionEngine
    private let gestureConfiguration: () -> GestureConfiguration
    private var deviceID: UInt?
    private var lastSnapshot = TrackpadObservationSnapshot()
    init(configuration: TrackpadObservationConfiguration, gestureConfiguration: @escaping () -> GestureConfiguration = { .standard }) {
        self.configuration = configuration
        self.gestureConfiguration = gestureConfiguration
        engine = InteractionEngine(configuration: gestureConfiguration)
    }

    func updateConfiguration(_ value: TrackpadObservationConfiguration) { pendingConfiguration = value }

    func process(_ frame: TouchFrame) -> TrackpadObservationSnapshot {
        if let deviceID, deviceID != frame.deviceID { return lastSnapshot }
        if frame.hasLiveContacts, deviceID == nil {
            if let pendingConfiguration {
                configuration = pendingConfiguration; self.pendingConfiguration = nil
                engine = InteractionEngine(configuration: gestureConfiguration)
            }
            deviceID = frame.deviceID
        }
        _ = engine.process(frame,
            interceptionReady: true,
            profile: { .init(context: .init(profileID: configuration.profileID, bundleIdentifier: nil), gestures: configuration.gestures, dial: configuration.dial) })
        var value = engine.observationSnapshot
        value = snapshot(frame, base: value)
        if !frame.hasLiveContacts { deviceID = nil }
        lastSnapshot = value
        return value
    }
    private func snapshot(_ frame: TouchFrame, base: TrackpadObservationSnapshot) -> TrackpadObservationSnapshot {
        var value = base
        value.hasLiveContact = frame.hasLiveContacts && !frame.isTimeout
        value.fingers = frame.fingers.filter { $0.state != 5 }
        value.time = frame.time; value.deviceID = frame.deviceID
        value.profileID = configuration.profileID
        return value
    }
}
