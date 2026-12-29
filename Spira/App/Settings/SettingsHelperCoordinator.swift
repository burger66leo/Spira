import AppKit
import SwiftUI

#if SETTINGS_HELPER
@main struct SpiraSettingsApp: App {
    @NSApplicationDelegateAdaptor(SettingsHelperCoordinator.self) private var coordinator
    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                SpiraUpdateCommands(updates: coordinator.updates)
                CommandGroup(replacing: .appSettings) {
                    Button(L10n.System.openSpira) { coordinator.show() }.keyboardShortcut(",", modifiers: .command)
                }
                CommandGroup(replacing: .appTermination) {
                    Button(L10n.Settings.quitSpira) { coordinator.quitMain() }.keyboardShortcut("q", modifiers: .command)
                }
            }
    }
}
#endif

@MainActor final class SettingsHelperCoordinator: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let updates = AppUpdatePresentation()
    private var session: SettingsHelperSession?
    private var window: NSWindow?
    private var feature: SettingsFeatureModel?
    private var startup: Task<Void, Never>?
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !RuntimeEnvironment.isPreviewHost else { return }
        startup = Task { @MainActor [weak self] in await self?.connectAndShow() }
    }
    private func connectAndShow() async {
        do {
            let args = ProcessInfo.processInfo.arguments
            guard let index = args.firstIndex(of: "--settings-endpoint"), args.indices.contains(index + 1) else { throw SettingsConnectionError.unavailable }
            let url = URL(fileURLWithPath: args[index + 1])
            guard url.path.hasPrefix("/"), let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                  attributes[.type] as? FileAttributeType == .typeSocket else { throw SettingsConnectionError.unavailable }
            guard let ownerIndex = args.firstIndex(of: "--settings-owner-pid"), args.indices.contains(ownerIndex + 1),
                  let ownerPID = Int32(args[ownerIndex + 1]), ownerPID > 0 else { throw SettingsConnectionError.unavailable }
            let session = try await SettingsHelperSession(endpoint: url, ownerPID: ownerPID, updates: updates)
            guard !Task.isCancelled else { session.close(); return }
            self.session = session
            session.openWindow = { [weak self] in self?.show() }
            session.authorImportAvailable = { [weak self] in self?.reviewAuthorImports() }
            if let snapshot = session.snapshot { updates.receivePresentation(snapshot.updates) }
            show()
            // SwiftUI completes its activation policy after applicationDidFinishLaunching.
            DispatchQueue.main.async { [weak self] in self?.show() }
#if SETTINGS_VALIDATION
            if let window, let feature { SettingsHelperValidation.run(session: session, feature: feature, window: window) }
#endif
        } catch {
            guard !Task.isCancelled else { return }
            let alert = NSAlert(); alert.messageText = String(localized: L10n.Settings.settingsConnectionLost)
            alert.runModal(); SettingsLiveComposition.requestTermination()
        }
    }
    func show() {
        guard let session else { return }
        if window == nil {
            let icons = SettingsAppIconProvider()
            let feature = SettingsFeatureModel(dependencies: SettingsLiveComposition.helperDependencies(session: session, icons: icons))
            Task { await feature.requestNavigation(.page(.gestures)) }
            self.feature = feature
            session.refreshModels = { [weak self, weak feature] in feature?.refresh(); self?.reviewAuthorImports() }
            let window = SettingsWorkspaceWindow(contentRect: .init(origin: .zero, size: SpiraWorkspaceMetrics.defaultContentSize),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.title = "Spira"; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true; window.contentMinSize = SpiraWorkspaceMetrics.minimumContentSize
            window.isReleasedWhenClosed = false; window.delegate = self
            window.quitApplication = { [weak self] in self?.quitMain() }
            window.collectionBehavior = [.moveToActiveSpace]
            window.center()
#if SETTINGS_VALIDATION
            // Keep the automated render checkpoint visible while other desktop apps run.
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces]
#endif
            window.contentView = NSHostingView(rootView: SettingsHelperRoot(session: session, model: feature, icons: icons))
            self.window = window
        }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        if NSApp.activationPolicy() != .accessory { NSApp.setActivationPolicy(.accessory) }
        NSApp.unhide(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        reviewAuthorImports()
    }
    private func reviewAuthorImports() {
        guard let session, session.readiness.route == .workspace, let feature else { return }
        let paths = session.authorImportPaths
        session.authorImportPaths.removeAll()
        Task { @MainActor in
            for path in paths {
                do { try await feature.reviewAuthorPackage(SettingsLiveComposition.loadAuthorPackage(URL(fileURLWithPath: path))) }
                catch {
                    let alert = NSAlert(); alert.messageText = String(localized: L10n.System.importAuthorPackage)
                    alert.informativeText = error.localizedDescription; alert.runModal()
                }
            }
        }
    }
    func applicationDidBecomeActive(_ notification: Notification) { show() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { show(); return true }
    func quitMain() { session?.send(.init(.readiness(.quit))) }
    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === window else { return }
        window?.contentView = nil; window = nil; feature = nil
        session?.close(); session = nil
        SettingsLiveComposition.requestTermination()
    }
    private var terminationTask: Task<Void, Never>?
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !RuntimeEnvironment.isPreviewHost else { return .terminateNow }
        if terminationTask == nil {
            terminationTask = Task { @MainActor in
                await SettingsLiveComposition.shutdown()
                sender.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }
    func applicationWillTerminate(_ notification: Notification) {
        startup?.cancel(); startup = nil
        session?.close(); session = nil
#if SETTINGS_VALIDATION
        SettingsHelperValidation.cleanup()
#endif
    }
}

private struct SettingsHelperRoot: View {
    let session: SettingsHelperSession
    let model: SettingsFeatureModel
    @State var icons: SettingsAppIconProvider
    @State private var commandLineTools = SettingsLiveComposition.commandLineTools()
    private var appearance: Binding<AppAppearanceMode> { session.enumBinding(.appearance, as: AppAppearanceMode.self) }
    private var language: Binding<AppLanguageMode> { session.enumBinding(.language, as: AppLanguageMode.self) }
    private var contacts: Binding<Bool> { session.booleanBinding(.showFingerTouches) }
    var body: some View {
        VStack(spacing: 0) {
            if let error = session.error { Text(verbatim: error).font(.callout).padding(12).foregroundStyle(SpiraColors.warningContent) }
            SpiraEntryView(readiness: session.readiness) {
                SettingsPresentationView(model: model) {
                    GeneralSettingsPresentation(permissions: session.permissions,
                        updateVersion: session.updates.installedVersion, updatesAvailable: session.updates.isConfigured,
                        canCheckForUpdates: session.updates.canCheckForUpdates, checkForUpdates: session.updates.checkForUpdates,
                        automaticallyChecksForUpdates: Binding(get: { session.updates.automaticallyChecksForUpdates }, set: { session.updates.automaticallyChecksForUpdates = $0 }),
                        commandLineTools: commandLineTools,
                        loginItemStatus: session.disconnected ? .unavailable : session.snapshot?.loginItem ?? .unavailable,
                        changeLoginItem: { try await session.command(.init(.loginItem($0))) },
                        threeFingerDragRelease: session.booleanBinding(.threeFingerDragRelease),
                        showsMenuBar: session.booleanBinding(.showMenuBar),
                        showsDock: session.booleanBinding(.showDock),
                        appearanceMode: appearance, languageMode: language, showFingerTouches: contacts)
                }
            }
        }
        .frame(minWidth: SpiraWorkspaceMetrics.minimumContentSize.width, minHeight: SpiraWorkspaceMetrics.minimumContentSize.height)
        .background(SpiraColors.canvas).tint(SpiraColors.accentContent).foregroundStyle(SpiraColors.contentPrimary)
        .preferredColorScheme(appearance.wrappedValue.colorScheme).environment(\.locale, language.wrappedValue.locale)
        .environment(\.settingsAppIcons, icons.source)
        .environment(\.appearanceApplicationImages, .init(resolve: icons.source.resolve))
        .environment(\.trackpadDisplayOptions, .init(showContacts: contacts.wrappedValue))
        .environment(\.dialPreferences, DialPreferences(
            handedness: session.textBinding(.dialHandedness),
            rotationSensitivity: session.numberBinding(.rotationSensitivity),
            freezePointer: session.booleanBinding(.freezePointer),
            ringAppearance: session.textBinding(.ringAppearance),
            backgroundBlurRadius: session.numberBinding(.backgroundBlur)))
        .onChange(of: session.readiness.route) { previous, current in
            if previous == .onboarding && current == .workspace {
                Task { await model.requestNavigation(.page(.gestures)) }
            }
        }
        .onAppear {
            icons.prepare(configuration: session.configuration); model.refresh()
        }
        .onChange(of: session.snapshot?.preferences) { model.refresh() }
        .onChange(of: session.configuration) { icons.prepare(configuration: session.configuration); model.receiveExternalConfiguration(session.configuration, loadError: session.snapshot?.loadError) }
    }
}
