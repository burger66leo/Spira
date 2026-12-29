import Foundation

/// App supplies the live source; Canvas defaults to an unavailable live transport.
struct TrackpadObservationTransport {
    var available = false
    var stop: (UUID) -> Void = { _ in }
    var update: (UUID, TrackpadObservationConfiguration) -> Void = { _, _ in }
    /// Passive copy of the hardware stream; leaves normal recognition and effects untouched.
    var observe: (TrackpadObservationConfiguration, @escaping (TrackpadObservationSnapshot) -> Void) -> UUID? = { _, _ in nil }
    static let unavailable = TrackpadObservationTransport()
}
