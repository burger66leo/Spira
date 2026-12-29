import Foundation
import os

/// Opt-in, bounded evidence collector. Never changes admission or waits for an observer.
final class TriggerLatency {
    enum Phase: String, Codable {
        case callback, copied, callbackQueued, callbackStarted, interactionQueued, interactionStarted
        case observationDone, engineBegin, engineEnd, contextBegin, contextEnd
        case resolutionBegin, resolutionEnd, routeBegin, routeEnd, recognitionBegin, recognitionEnd, ready
        case decision, mainQueued, mainStarted, dismissBegin, dismissEnd, eligibility, providerBegin
        case workerQueued, workerStarted
        case submitted, result, suppressed, cancelled, noAction
        case presentationQueued, presentationApplied
        case scalarQueued, scalarReplaced, scalarStarted, captureBegin, captureEnd, updateBegin, updateEnd
        case readBegin, readEnd, writeBegin, writeEnd
        case commit, rollback, finished, targetReceived, stateObserved
    }
    struct Event: Codable {
        let trace: InputTrace
        let phase: Phase
        let time: Double
        let contact: UUID?
        let route: String?
        let outcome: String?
    }
    struct Snapshot: Codable {
        let schemaVersion: Int
        let runID: UUID
        let clock: String
        let processID: Int32
        let os: String
        let capacity: Int
        let dropped: Int
        let events: [Event]
    }
    static let shared: TriggerLatency = {
        let path = ProcessInfo.processInfo.environment["SPIRA_LATENCY_DIR"]
        let capacity = min(2_000_000, max(1024, Int(ProcessInfo.processInfo.environment["SPIRA_LATENCY_CAPACITY"] ?? "131072") ?? 131072))
        let recorder = TriggerLatency(enabled: path?.hasPrefix("/") == true, capacity: capacity, signposts: ProcessInfo.processInfo.environment["SPIRA_LATENCY_SIGNPOSTS"] == "1")
        if let path, recorder.enabled { recorder.startExport(parent: URL(fileURLWithPath: path)) }
        return recorder
    }()
    let enabled: Bool
    let runID = UUID()
    private let lock = NSLock()
    private var sequence: UInt64 = 0
    private var events: [Event] = []
    private var chunks: [[Event]] = []
    private var recorded = 0
    private var dropped = 0
    private let capacity: Int
    private let clock: () -> Double
    private let signposts: Bool
    private let log = OSLog(subsystem: "tw.com.prizm.spira", category: "TriggerLatency")
    private var timer: DispatchSourceTimer?
    private var exportURL: URL?
    private(set) var exportError: String?

    init(enabled: Bool, capacity: Int = 131072, clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }, signposts: Bool = false) {
        precondition(capacity > 0)
        self.enabled = enabled; self.capacity = capacity; self.clock = clock; self.signposts = signposts
        if enabled { events.reserveCapacity(256); chunks.reserveCapacity(capacity / 256 + 1) }
    }
    func begin() -> InputTrace? {
        guard enabled else { return nil }
        lock.lock(); sequence &+= 1; let id = sequence; lock.unlock()
        let trace = InputTrace(id: id, start: clock())
        mark(trace, .callback, at: trace.start)
        return trace
    }
    func mark(_ trace: InputTrace?, _ phase: Phase, contact: UUID? = nil, route: String? = nil, outcome: String? = nil, at: Double? = nil) {
        guard enabled, let trace else { return }
        let event = Event(trace: trace, phase: phase, time: at ?? clock(), contact: contact, route: route, outcome: outcome)
        lock.lock()
        if recorded < capacity {
            if events.count == 256 { chunks.append(events); events = []; events.reserveCapacity(256) }
            events.append(event); recorded += 1
        } else { dropped += 1 }
        lock.unlock()
        if signposts { os_signpost(.event, log: log, name: "TriggerLatency", "%{public}llu %{public}@", trace.id, phase.rawValue as NSString) }
    }
    func snapshot() -> Snapshot {
        lock.lock()
        let completed = chunks, tail = events, drops = dropped
        lock.unlock()
        return Snapshot(schemaVersion: 1, runID: runID, clock: "systemUptime-seconds; same-machine awake epoch", processID: getpid(),
                        os: ProcessInfo.processInfo.operatingSystemVersionString, capacity: capacity, dropped: drops, events: completed.flatMap { $0 } + tail)
    }
    func export(to url: URL) throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(snapshot()).write(to: url, options: .atomic)
    }
    private func startExport(parent: URL) {
        // Background IO only. One run never overwrites another run's evidence.
        let queue = DispatchQueue(label: "tw.com.prizm.spira.latency-export", qos: .utility)
        let destination = parent.appendingPathComponent(runID.uuidString, isDirectory: true)
        exportURL = destination.appendingPathComponent("trace.json")
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 2)
        timer.setEventHandler { [weak self] in
            guard let self, let url = self.exportURL else { return }
            do {
                try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                try self.export(to: url)
            } catch { self.exportError = String(describing: error) }
        }
        self.timer = timer; timer.resume()
    }
    deinit { timer?.cancel() }
}

/// Maps injected device observations without introducing host dependencies into Core.
extension TriggerLatency {
    func device(_ trace: InputTrace?, _ event: ContinuousActionSession.DeviceEvent) {
        let phase: Phase
        switch event {
        case .readBegin: phase = .readBegin
        case .readEnd: phase = .readEnd
        case .writeBegin: phase = .writeBegin
        case .writeEnd: phase = .writeEnd
        }
        mark(trace, phase)
    }
}

extension TriggerLatency {
    func engine(_ trace: InputTrace?, _ event: InteractionEngine.TracePhase) {
        let phase: Phase
        switch event {
        case .resolutionBegin: phase = .resolutionBegin
        case .resolutionEnd: phase = .resolutionEnd
        case .routeBegin: phase = .routeBegin
        case .routeEnd: phase = .routeEnd
        case .recognitionBegin: phase = .recognitionBegin
        case .recognitionEnd: phase = .recognitionEnd
        }
        mark(trace, phase)
    }
}
