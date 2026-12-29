import AppKit

@MainActor final class SettingsHelperLauncher {
    private let helperApplication: URL
    private let additionalArguments: [String]
    private var application: NSRunningApplication?
    private var launching = false
    private var shutdownTask: Task<Void, Never>?
    private var directory: URL?
    private var owner: SettingsServiceOwner?
    private var generation = 0
    private var terminationObserver: NSObjectProtocol?
    private var terminationTimer: Timer?
    init(helperApplication: URL? = nil, additionalArguments: [String] = []) {
        self.helperApplication = helperApplication ?? Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/SpiraSettings.app")
        self.additionalArguments = additionalArguments
    }
    func requestAuthorImport(_ path: String) { owner?.requestAuthorImport(path) }
    var isRunning: Bool { launching || application?.isTerminated == false }
    var processIdentifier: pid_t? { application?.isTerminated == false ? application?.processIdentifier : nil }
    var endpointDirectory: URL? { directory }

    func show(makeOwner: () -> SettingsServiceOwner) throws {
        guard shutdownTask == nil else { throw SettingsConnectionError.unavailable }
        if isRunning {
            owner?.show(); application?.activate(options: [.activateIgnoringOtherApps]); return
        }
        releaseExitedHelper()
        guard FileManager.default.fileExists(atPath: helperApplication.path) else { throw SettingsConnectionError.unavailable }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ss-" + String(UUID().uuidString.prefix(16)), isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        self.directory = directory
        let owner = makeOwner(); self.owner = owner
        do {
            let endpoint = directory.appendingPathComponent("endpoint")
            try owner.start(endpoint: endpoint)
            generation += 1; let current = generation
            let config = NSWorkspace.OpenConfiguration()
            if let root = PreferenceStore.acceptanceRoot { config.environment = ["SPIRA_ACCEPTANCE_ROOT": root.path] }
            config.activates = true; config.createsNewApplicationInstance = true; config.addsToRecentItems = false
            config.arguments = ["--settings-endpoint", endpoint.path, "--settings-owner-pid", String(getpid())] + additionalArguments
            launching = true
            NSWorkspace.shared.openApplication(at: helperApplication, configuration: config) { [weak self] app, error in
                Task { @MainActor in
                    guard let self, self.generation == current else {
                        if let app { await SettingsHelperTermination.waitForExit(.live(app)) }; return
                    }
                    self.launching = false
                    guard let app, error == nil else { self.releaseExitedHelper(); return }
                    self.application = app; owner.permittedPID = app.processIdentifier
                    self.terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                        object: nil, queue: .main) { [weak self] note in
                            guard let exited = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                                  exited.processIdentifier == app.processIdentifier else { return }
                            Task { @MainActor in if self?.generation == current { self?.releaseExitedHelper() } }
                        }
                    // LaunchServices termination notifications can be absent for accessory helpers.
                    self.terminationTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                        Task { @MainActor in
                            guard let self, self.generation == current, app.isTerminated else { return }
                            self.releaseExitedHelper()
                        }
                    }
                    if app.isTerminated { self.releaseExitedHelper(); return }
                }
            }
        } catch { releaseExitedHelper(); throw error }
    }
    private func releaseExitedHelper() {
        terminationTimer?.invalidate(); terminationTimer = nil
        application = nil; launching = false; owner?.stop(); owner = nil
        if let terminationObserver { NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver) }; terminationObserver = nil
        if let directory { try? FileManager.default.removeItem(at: directory) }; directory = nil
    }
    /// Caller cancellation cannot abandon a helper that this launcher owns.
    func stop() async {
        if let shutdownTask { await shutdownTask.value; return }
        let task = Task { @MainActor in
            let deadline = ProcessInfo.processInfo.systemUptime + 5
            while launching && ProcessInfo.processInfo.systemUptime < deadline {
                try? await Task.sleep(for: .milliseconds(25))
            }
            generation += 1
            if let application { await SettingsHelperTermination.waitForExit(.live(application)) }
            releaseExitedHelper()
        }
        shutdownTask = task
        await task.value
        // Keep admission closed after shutdown; late launch replies use the same exit policy.
    }
}
