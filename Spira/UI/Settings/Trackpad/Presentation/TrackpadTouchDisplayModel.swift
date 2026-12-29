import Foundation
import Observation

@Observable @MainActor final class TrackpadTouchDisplayModel {
    private(set) var isObserving = false
    private(set) var snapshot = TrackpadObservationSnapshot()
    @ObservationIgnored private var transport = TrackpadObservationTransport.unavailable
    @ObservationIgnored private var liveToken: UUID?
    @ObservationIgnored private var generation = 0

    @ObservationIgnored private var configuration: TrackpadObservationConfiguration?
    @ObservationIgnored private var visible = false

    func configure(configuration: TrackpadObservationConfiguration, transport: TrackpadObservationTransport) {
        if self.configuration?.profileID != configuration.profileID, isObserving { stop() }
        self.configuration = configuration
        self.transport = transport
        if isObserving { update(configuration: configuration) }
        else if visible { startObserving() }
    }
    func setVisible(_ visible: Bool) {
        self.visible = visible
        if visible { startObserving() } else { stop() }
    }
    private func startObserving() {
        guard !isObserving, transport.available, let configuration else { return }
        begin(configuration: configuration, transport: transport)
    }
    private func begin(configuration: TrackpadObservationConfiguration, transport: TrackpadObservationTransport) {
        stop()
        guard transport.available else { return }
        generation += 1
        let current = generation
        self.transport = transport; isObserving = true
        snapshot.phase = .waiting; snapshot.profileID = configuration.profileID
        liveToken = transport.observe(configuration) { [weak self] value in
            Task { @MainActor [weak self] in
                guard let self, self.generation == current, self.isObserving else { return }
                self.snapshot = value
            }
        }
        if liveToken == nil { stop() }
    }
    func update(configuration: TrackpadObservationConfiguration) {
        if let liveToken { transport.update(liveToken, configuration) }
    }
    func stop() {
        generation += 1
        if let liveToken { transport.stop(liveToken) }
        liveToken = nil; isObserving = false; snapshot = .init()
    }
}
