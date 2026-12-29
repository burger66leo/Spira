import Foundation

/// Serial, passive subscriber. Never returns an input route or applies recognizer effects.
final class TrackpadTouchObservation {
    private var token: UUID?
    private var configuration: TrackpadObservationConfiguration?
    private var session: TrackpadObservationSession?
    private var sink: ((TrackpadObservationSnapshot) -> Void)?
    private var lastDelivery = -Double.infinity
    private let gestureConfiguration: () -> GestureConfiguration
    init(gestureConfiguration: @escaping () -> GestureConfiguration = { .standard }) {
        self.gestureConfiguration = gestureConfiguration
    }

    func start(_ token: UUID, configuration: TrackpadObservationConfiguration, sink: @escaping (TrackpadObservationSnapshot) -> Void) {
        self.token = token
        self.configuration = configuration
        session = TrackpadObservationSession(configuration: configuration, gestureConfiguration: gestureConfiguration)
        self.sink = sink
        lastDelivery = -.infinity
        var value = TrackpadObservationSnapshot()
        value.phase = .waiting; value.profileID = configuration.profileID
        sink(value)
    }
    func update(_ token: UUID, configuration: TrackpadObservationConfiguration) {
        guard self.token == token else { return }
        self.configuration = configuration
        session?.updateConfiguration(configuration)
    }
    func stop(_ token: UUID) {
        guard self.token == token else { return }
        stopAll()
    }
    func resetInputSession() {
        guard token != nil, let configuration else { return }
        session = TrackpadObservationSession(configuration: configuration, gestureConfiguration: gestureConfiguration)
        lastDelivery = -.infinity
        var value = TrackpadObservationSnapshot()
        value.phase = .waiting; value.profileID = configuration.profileID
        sink?(value)
    }
    func stopAll() { token = nil; session = nil; configuration = nil; sink = nil }
    func process(_ frame: TouchFrame) {
        guard let session else { return }
        let value = session.process(frame)
        // Other devices cannot move or remove the current device's contact markers.
        guard value.deviceID == frame.deviceID else { return }
        if value.fingers.isEmpty || frame.isTimeout || frame.fingers.contains(where: { $0.state == 5 }) ||
            frame.time < lastDelivery || frame.time - lastDelivery >= 1.0 / 30 {
            lastDelivery = frame.time
            sink?(value)
        }
    }
}
