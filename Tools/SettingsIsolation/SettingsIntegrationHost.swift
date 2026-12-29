import AppKit
import SpiraExtensionKit
import SpiraControlClient

/// Signed Release integration host. Fixtures replace input, defaults and output roots.
@MainActor final class SettingsIntegrationHost {
    private let root: URL
    private let source: SettingsIntegrationTouches
    private let store: ConfigurationStore
    private let readiness: AppReadinessCoordinator
    private let preferences: UserDefaults
    private let preferenceDomain: String
    private let launcher: SettingsHelperLauncher
    private var control: ConfigurationControlService?
    private var controlListener: ControlSocketListener?
    private var timer: Timer?
    private var ring: CommandRingController?
    private var ringDeadline: Date?


    init(root: URL) throws {
        self.root = root
        store = ConfigurationStore(fileURL: root.appendingPathComponent("config.json"))
        guard store.loadError == nil else { throw SettingsConnectionError.unavailable }
        source = SettingsIntegrationTouches()
        preferenceDomain = "SpiraSettingsIntegration." + UUID().uuidString
        preferences = UserDefaults(suiteName: preferenceDomain)!
        readiness = AppReadinessCoordinator(dependencies: .init(readStatus: {
            .init(accessibility: true, inputMonitoring: true, deviceConnected: true, eventTapRunning: true,
                inputSession: 1, touchSequence: 1, hasReceivedFrame: true)
        }, completedVersion: { 1 }))
        readiness.prepare()
        launcher = SettingsHelperLauncher(helperApplication: Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/SpiraSettingsValidation.app"),
            additionalArguments: ["--integration-evidence", root.path])
    }
    func start() throws {
        // The copied App CLI authenticates this exact fixture executable through its temporary bundle.
        let cliApp = root.appendingPathComponent("cli/Spira.app")
        let owner = cliApp.appendingPathComponent("Contents/MacOS/Spira")
        guard let executable = ControlSocket.executable(getpid()),
              owner.resolvingSymlinksInPath().path == URL(fileURLWithPath: executable).resolvingSymlinksInPath().path else {
            throw SettingsConnectionError.unavailable
        }
        let service = ConfigurationControlService(store: store, defaults: preferences)
        control = service
        controlListener = try ControlSocketListener(appPath: cliApp.path, asynchronousHandler: { request, complete in
            let task = Task { @MainActor in
                guard !Task.isCancelled else { return }
                let response: ControlResponse
                if request.command == "app.resolve" {
                    response = (try? service.resolveApplication(request, identities: [
                        .init(name: "Fixture Editor", bundleIdentifier: "org.example.TuningEditor"),
                        .init(name: "Fixture Resolve", bundleIdentifier: "com.blackmagic-design.DaVinciResolve")]))
                        ?? service.handle(request)
                } else { response = service.handle(request) }
                guard !Task.isCancelled else { return }
                complete(response)
            }
            return { task.cancel() }
        })
        try write("host-ready", ["pid": ProcessInfo.processInfo.processIdentifier, "preferenceDomain": preferenceDomain,
            "environment": "signed-release-settings-integration-fixtures",
            "controlEndpoint": ControlSocket.endpoint(appPath: cliApp.path).path,
            "hostIdentity": try JSONSerialization.jsonObject(with: JSONEncoder().encode(InstalledBuildIdentity.current()))])
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }
    private func tick() {
        do {
            if let deadline = ringDeadline, Date() > deadline { throw SettingsConnectionError.unavailable }
            if FileManager.default.fileExists(atPath: root.appendingPathComponent("ring-dismissal-probe").path) {
                try FileManager.default.removeItem(at: root.appendingPathComponent("ring-dismissal-probe"))
                try probeRingDismissal()
            }
            if FileManager.default.fileExists(atPath: root.appendingPathComponent("open").path) {
                try FileManager.default.removeItem(at: root.appendingPathComponent("open"))
                try launcher.show {
                    SettingsServiceOwner(store: store, readiness: readiness, updates: AppUpdateService(),
                        transport: { [source] in source.transport }, preferencesChanged: {},
                        defaults: preferences,
                        helperIdentifier: "tw.com.prizm.spira.settings-validation")
                }
            }
            try write("host-status", ["helperPID": launcher.processIdentifier.map(Int.init) ?? 0,
                "subscriptions": source.count, "endpointDirectory": launcher.endpointDirectory?.path ?? ""])
            if FileManager.default.fileExists(atPath: root.appendingPathComponent("stop-owner").path) {
                timer?.invalidate(); timer = nil
                Task { @MainActor in await stop(); SettingsLiveComposition.requestTermination() }
            }
        } catch {
            try? write("failure", ["message": String(describing: error)])
            timer?.invalidate(); timer = nil
            Task { @MainActor in await stop(); exit(1) }
        }
    }
    /// Run only after the runner's Settings memory samples; use the real delayed hide callback.
    private func probeRingDismissal() throws {
        guard ring == nil else { throw SettingsConnectionError.unavailable }
        let svg = try ExtensionSVGIcon(source: "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><path d='M2 2H22V22H2Z'/></svg>")
        let model = CommandRingModel()
        let controller = CommandRingController(model: model, preferences: PreferenceStore(defaults: preferences))
        ring = controller; ringDeadline = Date().addingTimeInterval(5)
        func presentation(_ id: String) -> RingPresentation {
            var value = RingPresentation()
            value.items = [RingItem(action: .init(id: id, name: id, appearance: .init(icon: .svg(svg)), configuration: .volume))]
            value.selectedIndex = 0
            return value
        }
        let pointer = NSScreen.main.map { CGPoint(x: $0.visibleFrame.midX, y: $0.visibleFrame.midY) } ?? .zero
        controller.show(presentation("old"), pointer: pointer)
        controller.hide { [weak self] in
            guard let self else { return }
            let preserved = controller.isShowing && model.presentation.items.map(\.id) == ["new"]
                && model.dismissal == nil && model.geometry.value(for: .svg(svg)) != nil
            controller.hide { [weak self] in
                guard let self else { return }
                let released = !controller.isShowing && model.presentation.items.isEmpty && model.geometry.paths.isEmpty
                do {
                    try self.write("ring-dismissal", ["oldCallbackObserved": true, "newSessionPreserved": preserved,
                        "newDismissalCompleted": true, "newSessionReleased": released])
                } catch { try? self.write("failure", ["message": String(describing: error)]) }
                self.ringDeadline = nil; self.ring = nil
            }
        }
        controller.show(presentation("new"), pointer: pointer)
    }
    private func write(_ name: String, _ fields: [String: Any]) throws {
        try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
            .write(to: root.appendingPathComponent(name + ".json"), options: .atomic)
    }
    func stop() async {
        controlListener?.stop(); controlListener = nil; control?.stop(); control = nil
        timer?.invalidate(); timer = nil; ring?.hide(); ring = nil; ringDeadline = nil; await launcher.stop(); source.stop()
        preferences.removePersistentDomain(forName: preferenceDomain)
    }
}

@MainActor private final class SettingsIntegrationTouches {
    private var subscriptions: [UUID: (TrackpadObservationConfiguration, (TrackpadObservationSnapshot) -> Void)] = [:]
    private var timer: Timer?
    var count: Int { subscriptions.count }
    var transport: TrackpadObservationTransport {
        .init(available: true, stop: { [weak self] id in
            self?.subscriptions.removeValue(forKey: id)
            if self?.subscriptions.isEmpty == true { self?.timer?.invalidate(); self?.timer = nil }
        }, update: { [weak self] id, config in
            if let old = self?.subscriptions[id] { self?.subscriptions[id] = (config, old.1) }
        }, observe: { [weak self] config, callback in
            guard let self else { return nil }
            let id = UUID(); subscriptions[id] = (config, callback)
            if timer == nil {
                timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.sample() }
                }
            }
            return id
        })
    }
    private func sample() {
        let time = ProcessInfo.processInfo.systemUptime
        let finger = Finger(id: 1, x: 0.5 + sin(time) * 0.1, y: 0.5)
        for (config, callback) in subscriptions.values {
            let snapshot = TrackpadObservationSnapshot(phase: .recognizing, fingers: [finger],
                binding: config.gestures.first?.binding, current: .init(x: finger.x, y: finger.y), time: time, profileID: config.profileID)
            callback(snapshot)
        }
    }
    func stop() { timer?.invalidate(); timer = nil; subscriptions.removeAll() }
}
