import AppKit
import ServiceManagement
import SwiftUI
import SpiraControlClient
import SpiraExtensionKit

@MainActor private enum SpiraTermination {
    static func request() {
        // terminateLater runs an AppKit modal loop. Enter it from a run-loop callback,
        // after the current MainActor/GCD job has returned, so async cleanup can run.
        NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0, inModes: [.common])
    }
}

@MainActor final class AppCoordinator: NSObject, NSApplicationDelegate {
    let permissions = Permissions()
    let updates = AppUpdateService()
    private lazy var interaction = InteractionController()
    var trackpadObservationTransport: TrackpadObservationTransport { interaction.touchTransport() }
    private lazy var readiness = AppReadinessCoordinator(dependencies: readinessDependencies)
    private var menuBar: SpiraMenuBarController?
    private let settingsHelper = SettingsHelperLauncher()
    private var pollTimer: Timer?
    private var controlListener: ControlSocketListener?
    private lazy var controlService = ConfigurationControlService(store: .shared)
    private func startConfigurationControl() {
        guard !terminationPrepared, !RuntimeEnvironment.isPreviewHost else { return }
        guard controlListener == nil else { return }
        controlService.runtime = { [weak self] in
            guard let self else { return .object(["availability": .string("unknown")]) }
            return (try? .value(self.runtimeSnapshot)) ?? .object(["availability": .string("unknown")])
        }
        controlService.changed = { [weak self] in
            guard let self else { return }
            self.visibilityPreferencesChanged(Notification(name: UserDefaults.didChangeNotification))
            self.readiness.refresh()
        }
        do {
            let service = controlService
            controlListener = try ControlSocketListener(appPath: Bundle.main.bundlePath, asynchronousHandler: { request, complete in
                let task = Task { @MainActor in
                    guard !Task.isCancelled else { return }
                    let response = await service.handleWithDiscovery(request)
                    guard !Task.isCancelled else { return }
                    complete(response)
                }
                return { task.cancel() }
            })
        } catch { NSLog("Spira configuration control could not start") }
    }
    private var startupTask: Task<Void, Never>?
    private var launched = false
    private var pendingAuthorImports: [URL] = []
    private var pendingOpen = false

    private var readinessDependencies: ReadinessDependencies {
        .init(readStatus: { [weak self] in self?.runtimeSnapshot ?? .init() },
            refreshRuntime: { [weak self] in self?.refreshRuntime() },
            requestAccessibility: { [weak self] in self?.permissions.requestAccessibility() },
            requestInputMonitoring: { [weak self] in self?.permissions.requestInputMonitoring() },
            reconnect: { [weak self] in self?.reconnectInput() },
            relaunch: { [weak self] in try self?.relaunch() },
            quit: { SpiraTermination.request() },
            completedVersion: { PreferenceStore().onboardingVersion },
            hasStartedSetup: { PreferenceStore().bool(.onboardingStarted) },
            markSetupStarted: { try? PreferenceStore().write(.boolean(true), for: .onboardingStarted) },
            markCompleted: { try? PreferenceStore().write(.number(Double($0)), for: .onboardingVersion) },
            setActionsEnabled: { [weak self] in self?.interaction.setActionsEnabled($0) },
            onboarding: .init(touchTransport: trackpadObservationTransport,
            verificationConfiguration: {
                let config = ConfigurationStore.shared.snapshot()
                return .init(profileID: config.defaultProfile.id, gestures: config.resolvedGestures(for: nil),
                    dial: config.resolvedDial(for: nil))
            }))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !RuntimeEnvironment.isPreviewHost else { return }
        _ = PreferenceStore.acceptanceRoot
        startupTask = Task { @MainActor [weak self] in
            guard let self else { return }
            guard await SpiraInstanceHandoff.claimInputOwnership(), !Task.isCancelled else {
                if !Task.isCancelled { SpiraTermination.request() }
                return
            }
            await self.finishLaunching()
        }
    }
    private func finishLaunching() async {
        AppLanguageComposition.apply(AppLanguagePreferences.load())
        let configuration = ConfigurationStore.shared
        if PreferenceStore.acceptanceRoot == nil,
           RuntimeEnvironment.isLiveAppLaunch(environment: ProcessInfo.processInfo.environment) {
            do {
                try SettingsPreferenceContract.applyLoginItemDefault(
                    preferences: PreferenceStore(), createdConfiguration: configuration.createdInitialConfiguration,
                    status: SettingsLoginItemStatus(mainAppStatus: SMAppService.mainApp.status),
                    register: { try SMAppService.mainApp.register() })
            } catch {
                NSLog("Spira could not enable launch at login: %@", error.localizedDescription)
            }
        }
        startConfigurationControl()
        applyDockVisibility()
        applyMenuBarVisibility()
        NotificationCenter.default.addObserver(self, selector: #selector(visibilityPreferencesChanged),
            name: UserDefaults.didChangeNotification, object: PreferenceStore.liveDefaults)
        permissions.refresh()
        updates.start()
        TrackpadManager.shared.onReadinessChanged = { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.launched else { return }
                self.readiness.receiveInputFacts()
            }
        }
        InputLiveComposition.scrollSuppressor.onNativeScrollEnd = { [weak self] time in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.launched, !self.terminationPrepared,
                      self.permissions.accessibility, self.permissions.inputMonitoring else { return }
                TrackpadManager.shared.recoverAfterNativeActivity(at: time)
            }
        }
        interaction.start()
        launched = true
        // The tap attaches on its own thread. Give that real startup work time to settle,
        // rather than treating a healthy returning user's first frame as a repair failure.
        if runtimeSnapshot.permissionsGranted {
            for _ in 0..<25 {
                if InputLiveComposition.scrollSuppressor.isRunning || !TrackpadManager.shared.deviceConnected { break }
                guard !Task.isCancelled else { return }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
        }
        guard !Task.isCancelled else { return }
        readiness.prepare()
        if pendingOpen { showSettings() }
        for url in pendingAuthorImports { settingsHelper.requestAuthorImport(url.path) }
        pendingAuthorImports.removeAll(); pendingOpen = false
        if readiness.route == .onboarding || !readiness.status.permissionsGranted || !readiness.status.configurationAvailable { showSettings() }
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--show-settings") { showSettings() }
#endif
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.readiness.refresh()
                self?.menuBar?.refreshPresentation()
            }
        }
    }
    @objc private func visibilityPreferencesChanged(_ notification: Notification) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            AppLanguageComposition.apply(AppLanguagePreferences.load())
            self.applyDockVisibility()
            self.applyMenuBarVisibility()
            self.interaction.refreshInputPreferences()
        }
    }

    private func applyDockVisibility() {
        let policy: NSApplication.ActivationPolicy = PreferenceStore().bool(.showDock) ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }

    private func applyMenuBarVisibility() {
        if PreferenceStore().bool(.showMenuBar) {
            if menuBar == nil { createMenuBarItem() }
            menuBar?.refreshPresentation()
        } else if let menuBar {
            menuBar.remove()
            self.menuBar = nil
        }
    }

    private func createMenuBarItem() {
        menuBar = SpiraMenuBarController(
            state: { [weak self] in
                guard let self else { return .preparing }
                return self.readiness.menuStatus
            },
            refresh: { [weak self] in self?.readiness.refresh() },
            openSpira: { [weak self] in self?.showSettings() })
    }

    private var runtimeSnapshot: AppReadinessSnapshot {
        let input = TrackpadManager.shared.runtimeSnapshot
        return .init(accessibility: permissions.accessibility, inputMonitoring: permissions.inputMonitoring,
            hardwareAvailable: input.hardwareAvailable, deviceConnected: input.deviceConnected,
            eventTapRunning: InputLiveComposition.scrollSuppressor.isRunning, inputSession: input.readiness.session,
            touchSequence: input.readiness.touchSequence, hasReceivedFrame: input.readiness.hasReceivedFrame,
            actionsSuppressed: ActionLiveComposition.policy == .suppress,
            configurationAvailable: ConfigurationStore.shared.loadError == nil)
    }
    private func refreshRuntime() {
        guard !terminationPrepared else { return }
        let previouslyGranted = runtimeSnapshot.permissionsGranted
        permissions.refresh()
        if runtimeSnapshot.permissionsGranted {
            if !previouslyGranted { TrackpadManager.shared.start() }
            if !InputLiveComposition.scrollSuppressor.isRunning { InputLiveComposition.scrollSuppressor.start() }
        }
    }
    private func reconnectInput() { guard !terminationPrepared else { return }; TrackpadManager.shared.start() }
    func applicationDidBecomeActive(_ notification: Notification) {
        guard !RuntimeEnvironment.isPreviewHost, launched else { return }
        readiness.refresh()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openMainWindow(); return true
    }
    func openMainWindow() { pendingOpen = true; showSettings() }
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !RuntimeEnvironment.isPreviewHost, urls.count == 1, let url = urls.first,
              let request = URLComponents(url: url, resolvingAgainstBaseURL: false),
              request.scheme == "spira-author", request.user == nil, request.password == nil,
              request.port == nil, request.path.isEmpty, request.fragment == nil else { return }
        if request.host == "open", request.queryItems == nil { openMainWindow(); return }
        guard request.host == "review", let items = request.queryItems, items.count == 1,
              items[0].name == "path", let path = items[0].value, path.hasPrefix("/"),
              !path.contains("\0"), URL(fileURLWithPath: path).pathExtension.lowercased() == "json" else { return }
        let file = URL(fileURLWithPath: path)
        if launched {
            showSettings(); settingsHelper.requestAuthorImport(file.path)
        } else if pendingAuthorImports.count < 8 {
            pendingOpen = true; pendingAuthorImports.append(file)
        }
    }
    @objc private func showSettings() {
        guard !RuntimeEnvironment.isPreviewHost, launched else { return }
        readiness.checkPermissionsWhenOpeningSettings()
        do {
            try settingsHelper.show {
                SettingsServiceOwner(store: .shared, readiness: readiness, updates: updates,
                    transport: { [weak self] in self?.trackpadObservationTransport ?? .unavailable },
                    preferencesChanged: { [weak self] in
                        AppLanguageComposition.apply(AppLanguagePreferences.load())
                        self?.applyDockVisibility(); self?.applyMenuBarVisibility(); self?.interaction.refreshInputPreferences(); self?.readiness.refresh()
                    }, shortcutTesting: .live(),
                    loginItem: PreferenceStore.acceptanceRoot == nil ? .mainApp : nil)
            }
        } catch {
            let alert = NSAlert(); alert.messageText = String(localized: L10n.Settings.settingsConnectionLost)
            alert.runModal()
        }
    }
    private var relaunchWatcher: Process?
    private func relaunch() throws {
        guard relaunchWatcher?.isRunning != true else { return }
        // A button invokes this explicitly; normal permission refresh never restarts the app.
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", SettingsHelperTermination.relaunchScript,
                            "spira-relaunch", Bundle.main.bundleURL.path, String(ProcessInfo.processInfo.processIdentifier),
                            "100", "0.1", "/usr/bin/open"]
        try helper.run()
        relaunchWatcher = helper
        SpiraTermination.request()
    }
    private var terminationTask: Task<Void, Never>?
    private var terminationPrepared = false
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !RuntimeEnvironment.isPreviewHost else { return .terminateNow }
        if terminationTask == nil {
            prepareTermination()
            terminationTask = Task { @MainActor in
                await settingsHelper.stop()
                await ActionLiveComposition.processRunner.shutdown()
                sender.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }
    func applicationWillTerminate(_ notification: Notification) { prepareTermination() }
    private func prepareTermination() {
        guard !terminationPrepared else { return }; terminationPrepared = true
        menuBar?.remove(); menuBar = nil
        controlService.stop(); controlListener?.stop(); controlListener = nil
        guard !RuntimeEnvironment.isPreviewHost else { return }
        NotificationCenter.default.removeObserver(self, name: UserDefaults.didChangeNotification, object: PreferenceStore.liveDefaults)
        launched = false; startupTask?.cancel(); startupTask = nil
        pollTimer?.invalidate(); pollTimer = nil
        TrackpadManager.shared.onSessionChanged = nil
        InputLiveComposition.scrollSuppressor.onNativeScrollEnd = nil
        TrackpadManager.shared.onSessionWillChange = nil
        TrackpadManager.shared.onReadinessChanged = nil
        interaction.stop()
    }
}

/// Native menu presentation only. Readiness and input lifetime stay with the App owner.
@MainActor private final class SpiraMenuBarController: NSObject, NSMenuDelegate {
    typealias State = AppReadinessCoordinator.MenuStatus
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let state: () -> State
    private let refresh: () -> Void
    private let openSpira: () -> Void

    init(state: @escaping () -> State, refresh: @escaping () -> Void,
         openSpira: @escaping () -> Void) {
        self.state = state; self.refresh = refresh
        self.openSpira = openSpira
        super.init()
        menu.autoenablesItems = false; menu.delegate = self
        item.button?.target = self
        item.button?.action = #selector(handleClick)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        refreshPresentation(); rebuildMenu()
    }
    func remove() { menu.cancelTracking(); menu.delegate = nil; NSStatusBar.system.removeStatusItem(item) }
    func menuNeedsUpdate(_ menu: NSMenu) { refresh(); refreshPresentation(); rebuildMenu() }
    func refreshPresentation() {
        let value = state()
        let title = String(localized: value.title)
        item.button?.image = NSImage(systemSymbolName: "circle.hexagongrid",
            accessibilityDescription: title)
        item.button?.image?.isTemplate = true
        item.button?.toolTip = title
    }
    private func rebuildMenu() {
        SpiraStatusMenu.populate(menu, target: self, open: #selector(openMainWindow),
            about: #selector(about), quit: #selector(quit))
    }
    @objc private func handleClick() {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            guard let button = item.button else { return }
            button.highlight(true)
            defer { button.highlight(false) }
            let bottom = button.isFlipped ? button.bounds.maxY : button.bounds.minY
            menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: bottom), in: button)
        } else {
            openSpira()
        }
    }
    @objc private func openMainWindow() { openSpira() }
    @objc private func about() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }
    @objc private func quit() { SpiraTermination.request() }
}
