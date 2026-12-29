import AppKit
import SwiftUI
import SpiraExtensionKit
import SpiraExtensionIO

// Only explicit standalone --open hosts install this delegate. Canvas and captures
// keep their own lifecycle, and the production App does not compile this tool.
private final class SettingsPreviewApplicationDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

private final class SettingsCaptureWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

// Read-only snapshots of the production presentation tree with inert fixtures.
func capture(_ view: some View, name: String, size: CGSize, directory: URL, expectedState: [String: Any] = [:], presentedAlert: Bool = false) throws {
    let scheme: ColorScheme? = CommandLine.arguments.contains("--light") ? .light
        : (CommandLine.arguments.contains("--dark") ? .dark : nil)
    let host = NSHostingView(rootView: view.environment(\.locale, LocalizationContext.locale)
        .id(name).frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(SpiraColors.surface).preferredColorScheme(scheme))
    host.frame = NSRect(origin: .zero, size: size)
    let window = SettingsCaptureWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    window.isReleasedWhenClosed = false
    let native = presentedAlert || CommandLine.arguments.contains("--native")
    if native, let screen = NSScreen.main {
        NSApplication.shared.setActivationPolicy(.accessory)
        window.setFrameOrigin(CGPoint(x: screen.frame.midX - size.width / 2,
                                      y: screen.frame.midY - size.height / 2))
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.level = .floating
        window.hasShadow = false
        if presentedAlert || CommandLine.arguments.contains("--onboarding-only") || CommandLine.arguments.contains("--execution-only") {
            window.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
        } else {
            window.orderFrontRegardless()
        }
    }
    defer {
        if let sheet = window.attachedSheet { window.endSheet(sheet, returnCode: .cancel) }
        window.contentView = nil; window.close()
    }
    host.layoutSubtreeIfNeeded()
    window.displayIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    host.layoutSubtreeIfNeeded()
    window.displayIfNeeded()

    if native {
        let path = directory.appendingPathComponent(name + ".png").path
        let captureWindow: NSWindow
        if presentedAlert {
            guard let sheet = window.attachedSheet else { throw CocoaError(.coderInvalidValue) }
            captureWindow = sheet
        } else { captureWindow = window }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-l", String(captureWindow.windowNumber), path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0, FileManager.default.fileExists(atPath: path) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try recordCaptureEvidence(name: name, directory: directory, locale: LocalizationContext.locale.identifier,
            renderer: "nativeWindow", checks: ["hostLayoutSettled", "nativeFrameProduced"] + (presentedAlert ? ["nativeAlertPresented"] : []) + (expectedState.isEmpty ? [] : ["fixtureStateMatched"]), expectedState: expectedState)
        return
    }
    guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileWriteUnknown) }
    host.cacheDisplay(in: host.bounds, to: bitmap)
    guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: directory.appendingPathComponent(name + ".png"))
    try recordCaptureEvidence(name: name, directory: directory, locale: LocalizationContext.locale.identifier,
        renderer: "hostingBitmap", checks: ["hostLayoutSettled", "bitmapProduced"] + (expectedState.isEmpty ? [] : ["fixtureStateMatched"]), expectedState: expectedState)
}

#if !EDGE_PREVIEW
private func resolveCaptureContent() throws -> (SpiraConfiguration, [GestureSourceDefinition], PackageConfigurationDefinition) {
    var configuration = SpiraConfiguration.demo
    configuration.sourceEntries.append(.init(package: AppPackageResources.resolve, acquisition: .appResource))
    let catalog = try NativeContentCatalog(configuration: configuration, sources: .app,
        locale: LocalizationContext.locale.identifier, hostVersion: AuthoringCompatibility.minimumHostVersion)
    let kit = catalog.configurations.first { $0.packageID == "app.spira.resolve" }!
    return (configuration, catalog.gestures, kit)
}
/// Inert display fixture: the pure planner validates one exact candidate; save closures always reject.
private func capturePresetReview(_ context: GestureKitApplicationContext) throws -> GestureKitApplicationReview {
    let candidate = try PackageConfigurationPlanner.applying(context.definition, choices: context.choices,
        to: context.previous, definitions: context.definitions)
    let prepared = try ConfigurationPlanner.prepared(candidate, previous: context.previous)
    return .init(contextID: context.id, choices: context.choices, candidate: candidate,
        review: .init(handle: UUID(), prepared: prepared))
}
/// Owned, inert process: exercise a real SwiftUI sheet and AppKit's deferred quit loop.
@MainActor private final class PermissionSheetTerminationProbe: NSObject, NSApplicationDelegate {
    let directory: URL
    private var window: NSWindow?
    private var accepted = false
    private var replied = false
    private let name = "permission-sheet-termination-zh-Hant"

    init(directory: URL) { self.directory = directory }

    func start() {
        Task { @MainActor in
            do {
                LocalizationContext.language.languageIdentifier = AppLanguageMode.traditionalChinese.languageIdentifier
                let model = OnboardingFeatureModel(dependencies: .init(), send: { _ in })
                model.receivePresentation(OnboardingCanvasPreview.snapshot(step: .permissions, repair: true))
                let content = Color.clear.frame(width: 800, height: 600)
                    .sheet(isPresented: .constant(true)) {
                        SpiraPermissionRecoveryView(model: model, onDone: {})
                    }
                    .environment(\.locale, LocalizationContext.locale).preferredColorScheme(.light)
                let host = NSHostingView(rootView: content)
                let parent = SettingsCaptureWindow(contentRect: .init(x: 0, y: 0, width: 800, height: 600),
                    styleMask: [.titled, .closable], backing: .buffered, defer: false)
                parent.isReleasedWhenClosed = false; parent.contentView = host
                window = parent
                parent.center(); parent.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
                let deadline = Date().addingTimeInterval(5)
                while parent.attachedSheet == nil, Date() < deadline {
                    try await Task.sleep(for: .milliseconds(50))
                }
                guard let sheet = parent.attachedSheet, !sheet.preventsApplicationTerminationWhenModal else {
                    throw CocoaError(.coderInvalidValue)
                }
                try await Task.sleep(for: .milliseconds(500))
                let screenshot = Process()
                screenshot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                screenshot.arguments = ["-x", "-l", String(sheet.windowNumber), directory.appendingPathComponent(name + ".png").path]
                try screenshot.run(); screenshot.waitUntilExit()
                guard screenshot.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { exit(1) }
                // Match the production entry into terminateLater outside a MainActor job.
                NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0, inModes: [.common])
            } catch {
                FileHandle.standardError.write(Data("Sheet termination probe failed: \(error)\n".utf8))
                exit(1)
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let sheet = window?.attachedSheet, !sheet.preventsApplicationTerminationWhenModal else { exit(1) }
        accepted = true
        Task { @MainActor in
            await Task.yield()
            replied = true
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard accepted, replied else { exit(1) }
        do {
            try recordCaptureEvidence(name: name, directory: directory, locale: "zh-Hant", renderer: "nativeWindow",
                checks: ["nativeSheetPresented", "terminationDelegateReached", "deferredTerminationReply", "applicationWillTerminateReached"],
                expectedState: ["fixture": "permissionRecoverySheetTermination", "realSystemRestart": false])
            finishCaptureEvidence()
        } catch { exit(1) }
    }
}
#endif

#if !EDGE_PREVIEW
/// Run under NSApplication's real event loop so SwiftUI/RealityKit tasks can complete.
@MainActor private func captureExecution(_ view: some View, name: String, size: CGSize, directory: URL, waitForSurface: Bool = true, expectedState: [String: Any] = [:], attachedSheet: Bool = false, switchPage: (() async -> Void)? = nil, verifyState: () throws -> Void = {}) async throws {
    let settingsReview = CommandLine.arguments.contains("--settings-only")
    let capturesChildWindows = settingsReview || switchPage != nil || CommandLine.arguments.contains("--app-profile-list-only")
    let native = capturesChildWindows || CommandLine.arguments.contains("--native") || CommandLine.arguments.contains("--all") || CommandLine.arguments.contains("--applications-only") || CommandLine.arguments.contains("--macos-shortcuts-only") || CommandLine.arguments.contains("--dial-configuration-only")
    let scheme: ColorScheme = CommandLine.arguments.contains("--dark") ? .dark : .light
    let host = NSHostingView(rootView: view.environment(\.locale, LocalizationContext.locale)
        .frame(width: size.width, height: size.height).preferredColorScheme(scheme).environment(\.trackpadPreviewRendering, true))
    host.frame = NSRect(origin: .zero, size: size)
    let window = SettingsCaptureWindow(contentRect: host.frame,
        styleMask: settingsReview ? [.titled, .fullSizeContentView] : [.borderless], backing: .buffered, defer: false)
    window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true
    window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
    window.contentView = host; window.isReleasedWhenClosed = false
    defer {
        if let sheet = window.attachedSheet { window.endSheet(sheet, returnCode: .cancel) }
        window.contentView = nil; window.close()
    }
    if native, let screen = NSScreen.main {
        window.setFrameOrigin(CGPoint(x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2))
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.level = .floating; window.hasShadow = false
        window.makeKeyAndOrderFront(nil); window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }
    func surfaces(in view: NSView) -> [TrackpadHostView] {
        (view as? TrackpadHostView).map { [$0] } ?? view.subviews.flatMap { surfaces(in: $0) }
    }
    let needsSurface = waitForSurface && !name.hasPrefix("debug-settings") && !name.hasPrefix("running-settings")
    let deadline = Date().addingTimeInterval(20)
    var loaded = !needsSurface
    repeat {
        try await Task.sleep(nanoseconds: 100_000_000)
        host.layoutSubtreeIfNeeded(); window.displayIfNeeded()
        let renderHosts = surfaces(in: host)
        loaded = !needsSurface || (!renderHosts.isEmpty && renderHosts.allSatisfy { $0.hasLoadedSurface })
    } while !loaded && Date() < deadline
    guard loaded else {
        let hosts = surfaces(in: host)
        print("Surface readiness timeout for \(name): hosts=\(hosts.count)")
        for (index, surface) in hosts.enumerated() {
            print("Surface \(index): \(surface.renderingDiagnostics)")
        }
        throw CocoaError(.coderInvalidValue)
    }
    try await Task.sleep(nanoseconds: 500_000_000)
    host.layoutSubtreeIfNeeded(); window.displayIfNeeded()
    if name.hasPrefix("dial-render-nativePanel") {
        guard let panel = window.childWindows?.first(where: { $0 is GestureOverlayPanel && $0.isVisible }),
              let content = panel.contentView, !content.bounds.isEmpty else {
            print("Native Dial comparison has no visible child panel.")
            throw CocoaError(.coderInvalidValue)
        }
        print("Native Dial parent=\(window.frame), panel=\(panel.frame), content=\(content.bounds)")
        guard window.frame.contains(panel.frame) else {
            print("Native Dial panel is outside the comparison capture.")
            throw CocoaError(.coderInvalidValue)
        }
    }
    if settingsReview {
        // Fail rather than label sheet content alone as an attached native sheet.
        guard (window.attachedSheet != nil) == attachedSheet else { throw CocoaError(.coderInvalidValue) }
        if let sheet = window.attachedSheet {
            guard sheet.isVisible, window.frame.contains(sheet.frame) else { throw CocoaError(.coderInvalidValue) }
        }
    }
    func writeFrame(_ name: String, includesSurface: Bool, expectedState: [String: Any]) throws {
        let path = directory.appendingPathComponent(name + ".png")
        if native {
            let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            if capturesChildWindows {
                // Screen capture includes attached sheets, popovers and floating child panels.
                let frame = window.frame
                let screenTop = NSScreen.screens[0].frame.maxY
                process.arguments = ["-x", "-R", "\(Int(frame.minX)),\(Int(screenTop - frame.maxY)),\(Int(frame.width)),\(Int(frame.height))", path.path]
            } else {
                process.arguments = ["-x", "-l", String(window.windowNumber), path.path]
            }
            try process.run(); process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        } else {
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileWriteUnknown) }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: path)
        }
        try recordCaptureEvidence(name: name, directory: directory, locale: LocalizationContext.locale.identifier,
            renderer: native ? "nativeWindow" : "hostingBitmap",
            checks: (includesSurface ? ["hostLayoutSettled", "trackpadSurfaceLoaded", "frameProduced"] : ["hostLayoutSettled", "frameProduced"]) + (settingsReview ? [attachedSheet ? "nativeSheetAttached" : "nativeSettingsPagePresented"] : []) + (expectedState.isEmpty ? [] : ["fixtureStateMatched"]), expectedState: expectedState)
    }
    try verifyState()
    if let switchPage {
        guard let panel = window.childWindows?.first(where: { $0 is GestureOverlayPanel && $0.isVisible }) else {
            throw CocoaError(.coderInvalidValue, userInfo: [NSDebugDescriptionErrorKey: "Dial panel did not open"])
        }
        try writeFrame(name, includesSurface: needsSurface, expectedState: ["nativeDialPanelVisible": true])
        await switchPage()
        // Give SwiftUI one layout update, without waiting for the former collapse animation.
        try await Task.sleep(for: .milliseconds(32))
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        guard !panel.isVisible, panel.parent == nil else {
            throw CocoaError(.coderInvalidValue, userInfo: [NSDebugDescriptionErrorKey: "Dial panel survived the page switch"])
        }
        try writeFrame("dial-tab-switch-after-zh-Hant", includesSurface: false, expectedState: ["nativeDialPanelVisible": false])
    } else {
        try writeFrame(name, includesSurface: needsSurface, expectedState: expectedState)
    }

}
#endif

// Edge captures compile a focused presentation graph, independent of Settings services.
if CommandLine.arguments.contains("--edge-only"),
   let edgeIndex = CommandLine.arguments.firstIndex(of: "--capture-dir"),
   CommandLine.arguments.indices.contains(edgeIndex + 1) {
    _ = NSApplication.shared
    let directory = URL(fileURLWithPath: CommandLine.arguments[edgeIndex + 1])
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try MainActor.assumeIsolated {
    for mode in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
        LocalizationContext.language.languageIdentifier = mode.languageIdentifier
        for vertical in [false, true] {
            for staged in [false, true] {
                    let state = GestureFeedbackFixture.track(vertical: vertical, staged: staged)
                    let name = "edge-" + (vertical ? "vertical-" : "horizontal-")
                        + (staged ? "stage-" : "scalar-") + "ready-" + mode.rawValue
                    try capture(GestureFeedbackView(state: state, backdropContext: .systemMaterial)
                        .frame(width: state.viewportSize.width, height: state.viewportSize.height)
                        .padding(36).background { GesturePreviewBackdrop() }, name: name,
                        size: CGSize(width: state.viewportSize.width + 72, height: state.viewportSize.height + 72),
                        directory: directory)
            }
        }
        let restore = GestureFeedbackFixture.track(vertical: true, staged: true)
        GestureFeedbackFixture.navigate(restore, position: 0, selectedStage: -1)
        restore.detail = String(localized: L10n.System.windowRestorePreview)
        try capture(GestureFeedbackView(state: restore, backdropContext: .systemMaterial)
            .frame(width: restore.viewportSize.width, height: restore.viewportSize.height)
            .padding(36).background { GesturePreviewBackdrop() }, name: "edge-restore-" + mode.rawValue,
            size: CGSize(width: restore.viewportSize.width + 72, height: restore.viewportSize.height + 72), directory: directory)
            let state = GestureFeedbackFixture.track()
            state.track?.isTap = true
            try capture(GestureFeedbackView(state: state, backdropContext: .systemMaterial)
                .frame(width: state.viewportSize.width, height: state.viewportSize.height)
                .padding(36).background { GesturePreviewBackdrop() },
                name: "edge-tap-" + "ready-" + mode.rawValue,
                size: CGSize(width: state.viewportSize.width + 72, height: state.viewportSize.height + 72), directory: directory)
    }
    try capture(ZStack {
        GesturePreviewBackdrop()
        WindowDestinationOutline().frame(width: 400, height: 300)
    }, name: "window-destination-outline", size: CGSize(width: 560, height: 400), directory: directory)
    print("Captured Edge, Stage and Tap feedback in three languages: \(directory.path)")
    }
    finishCaptureEvidence(); exit(0)
}

#if EDGE_PREVIEW
if CommandLine.arguments.contains("--open") {
    let app = NSApplication.shared
    let previewDelegate = SettingsPreviewApplicationDelegate()
    app.delegate = previewDelegate
    app.setActivationPolicy(.regular)
    let scheme: ColorScheme? = CommandLine.arguments.contains("--dark") ? .dark
        : (CommandLine.arguments.contains("--light") ? .light : nil)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
        styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    window.title = String(localized: L10n.System.settingsPreview)
    window.contentView = NSHostingView(rootView: GestureFeedbackPreviewScene(
        vertical: CommandLine.arguments.contains("--vertical"), staged: CommandLine.arguments.contains("--staged"))
        .preferredColorScheme(scheme))
    window.center()
    window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)
    withExtendedLifetime(previewDelegate) { app.run() }
}
#endif

#if !EDGE_PREVIEW
// Capture data is pure; no async editor mutation/navigation is required to prepare a view.
func gestureCaptureFixture(_ scenario: GestureDetailPreviewScenario, custom: Bool = false) ->
    (configuration: SpiraConfiguration, selectedGesture: GestureBinding?, templateDefinitions: [GestureSourceDefinition]) {
    let state = scenario.workspaceState(custom: custom)
    return (state.configuration, state.configuration.profiles.first { $0.id == state.selectedProfileID }?.gestureBindings.first { $0.id == state.selectedGestureID }, AppPackageResources.initialGestures)
}
if let index = CommandLine.arguments.firstIndex(of: "--capture-dir"), CommandLine.arguments.indices.contains(index + 1) {
    _ = NSApplication.shared
    let directory = URL(fileURLWithPath: CommandLine.arguments[index + 1])
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    if CommandLine.arguments.contains("--local-input-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                LocalizationContext.language.languageIdentifier = "zh-Hant"
                let icons = SettingsAppIconCanvasFixture.source
                let editorSize = CGSize(width:420,height:720), flowSize = CGSize(width:600,height:720)
                @MainActor func evidence(_ fixture:LocalInputCanvasFixture,_ phase:String) throws -> [String:Any] {
                    @MainActor func selected(_ configuration:SpiraConfiguration) throws -> [String:Any] {
                        let resolved = try ConfigurationResolver.resolve(configuration,mode:.inspect(target:fixture.destination.inspectionTarget))
                        if fixture.region == .center {
                            return ["ownership":resolved.dialOwnership.rawValue,"enabled":resolved.dial.isEnabled,
                                    "settings":try JSONSerialization.jsonObject(with:JSONEncoder().encode(resolved.dial.configuration))]
                        }
                        let selected = resolved.edges.first{$0.binding.startRegion==fixture.region}!
                        return ["ownership":selected.ownership.rawValue,"enabled":selected.configuredEnabled,
                                "settings":try JSONSerialization.jsonObject(with:JSONEncoder().encode(selected.binding))]
                    }
                    return ["fixture":fixture.scenario.rawValue,"phase":phase,"inMemoryOnly":true,
                     "reviewParity":fixture.scenario == .reset ? "parameterPatch":"directMatchesConfiguration",
                     "destination":fixture.destination.bundleIdentifier ?? "Global","region":fixture.region.rawValue,
                     "previous":try selected(fixture.previous),"candidate":try selected(fixture.candidate)]
                }
                for scenario in LocalInputCanvasFixture.Scenario.allCases {
                    let fixture = try LocalInputCanvasFixture(scenario)
                    for after in [false,true] {
                        try await captureExecution(try fixture.editor(after:after).environment(\.settingsAppIcons,icons),
                            name:"input-"+scenario.rawValue+"-editor-"+(after ? "after":"before"),size:editorSize,directory:directory,waitForSurface:false,
                            expectedState:try evidence(fixture,after ? "after":"before"))
                    }
                    if scenario == .reset { continue }
                    try await captureExecution(fixture.singleView.previewReview(fixture.templateReview).environment(\.settingsAppIcons,icons),
                        name:"input-"+scenario.rawValue+"-single",size:flowSize,directory:directory,waitForSurface:false,expectedState:try evidence(fixture,"single"))
                    try await captureExecution(fixture.kitView.previewReview(fixture.kitReview).environment(\.settingsAppIcons,icons),
                        name:"input-"+scenario.rawValue+"-configuration",size:flowSize,directory:directory,waitForSurface:false,expectedState:try evidence(fixture,"configuration"))
                }
                let fixture = try LocalInputCanvasFixture(.volume)
                try await captureExecution(fixture.singleView.previewPositions(fixture.destination),name:"input-back-positions",size:flowSize,directory:directory,waitForSurface:false,
                    expectedState:["phase":"backToPositions","inMemoryOnly":true,"writes":0])
                try await captureExecution(fixture.kitView.previewChoices(fixture.choices),name:"input-configuration-selection",size:flowSize,directory:directory,waitForSurface:false,
                    expectedState:["phase":"selection","inMemoryOnly":true,"writes":0])
                for busy in [false,true] {
                    let singleLifecycle = SettingsSubmissionLifecycle(), kitLifecycle = SettingsSubmissionLifecycle()
                    let single = fixture.singleView.previewReview(fixture.templateReview).previewSubmission(singleLifecycle)
                        .task {
                            if busy { await singleLifecycle.apply({ try? await Task.sleep(nanoseconds:30_000_000_000); return false }) }
                            else { singleLifecycle.rejectValidation() }
                        }
                    try await captureExecution(single,name:"input-single-"+(busy ? "busy":"error"),size:flowSize,directory:directory,waitForSurface:false,
                        expectedState:["isBusy":busy,"hasError":!busy,"realSubmissionLifecycle":true,"writes":0], verifyState: {
                            guard singleLifecycle.isSaving == busy, singleLifecycle.rejected == !busy else { throw CocoaError(.coderInvalidValue) }
                        })
                    singleLifecycle.leave()
                    let kit = fixture.kitView.previewReview(fixture.kitReview).previewSubmission(kitLifecycle)
                        .task {
                            if busy { await kitLifecycle.apply({ try? await Task.sleep(nanoseconds:30_000_000_000); return false }) }
                            else { kitLifecycle.rejectValidation() }
                        }
                    try await captureExecution(kit,name:"input-configuration-"+(busy ? "busy":"error"),size:flowSize,directory:directory,waitForSurface:false,
                        expectedState:["isBusy":busy,"hasError":!busy,"realSubmissionLifecycle":true,"writes":0], verifyState: {
                            guard kitLifecycle.isSaving == busy, kitLifecycle.rejected == !busy else { throw CocoaError(.coderInvalidValue) }
                        })
                    kitLifecycle.leave()
                }
                finishCaptureEvidence();exit(0)
            } catch { fputs("Local input Canvas capture failed: \(error)\n",stderr);exit(1) }
        }
        NSApp.run();exit(0)
    }
    if CommandLine.arguments.contains("--review-surface-comparison-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                LocalizationContext.language.languageIdentifier = AppLanguageMode.traditionalChinese.languageIdentifier
                let package = SettingsAuthorCanvasFixtures.windowPackage()
                let source = SettingsAuthorCanvasFixtures.sourceReview(package: package)
                let previous = try PackageSourceLifecycle.storing(package, in: .withSampleAppDials)
                let memory = SpiraPreviewMemory(previous)
                let model = SettingsFeatureModel(dependencies: memory.dependencies)
                guard let safari = previous.profiles.first(where: { $0.bundleIdentifier == "com.apple.Safari" }),
                      let unit = model.packageUnits.first(where: { $0.id == package.manifest.id }),
                      let kit = unit.configurations.first,
                      let edge = unit.application(for: kit).edges.first else { throw CocoaError(.coderInvalidValue) }

                model.beginTemplateUse(.template(edge.gesture))
                guard case .templateUse(let template) = model.presentedSheet else { throw CocoaError(.coderInvalidValue) }
                let preset = GestureKitApplicationContext(definition: unit.application(for: kit),
                    previous: previous, definitions: model.templateDefinitions, nativeSource: unit)
                let choices = PackageConfigurationChoices(edges: [edge.region], dial: false, destination: .application("com.apple.Safari"))
                guard let single = await model.reviewTemplateUse(template, destination: .init(profile: safari), region: edge.region),
                      let whole = await model.reviewAppPreset(preset, choices: choices),
                      memory.configuration == previous else { throw CocoaError(.coderInvalidValue) }

                let sourceSize = CGSize(width: 580, height: 640)
                try await captureExecution(AuthorSourceReviewView(review: source, error: nil, isSaving: false,
                    save: { false }, close: {}), name: "source-review", size: sourceSize, directory: directory, waitForSurface: false)
                try await captureExecution(AuthorSourceReviewView(review: source,
                    error: String(localized: L10n.Settings.rejectedChange), isSaving: false, save: { false }, close: {}),
                    name: "source-error", size: sourceSize, directory: directory, waitForSurface: false)

                let applySize = CGSize(width: 600, height: 720)
                let icons = SettingsAppIconCanvasFixture.source
                try await captureExecution(GestureUseView(context: template, error: nil,
                    prepare: { _, _ in nil }, save: { _ in false }, finished: { _ in }, close: {})
                    .previewReview(single).environment(\.settingsAppIcons, icons).environment(\.templateSourcePackages, model.packageUnits),
                    name: "template-review", size: applySize, directory: directory, waitForSurface: false)
                try await captureExecution(GestureKitUseView(context: preset, error: nil,
                    prepare: { _, _ in nil }, save: { _ in false }, finished: { _ in }, close: {})
                    .previewReview(whole).environment(\.settingsAppIcons, icons),
                    name: "kit-review", size: applySize, directory: directory, waitForSurface: false)

                finishCaptureEvidence(); exit(0)
            } catch { fputs("Review surface comparison failed: \(error)\n", stderr); exit(1) }
        }
        NSApp.run(); exit(0)
    }
    if CommandLine.arguments.contains("--placement-picker-comparison-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                LocalizationContext.language.languageIdentifier = AppLanguageMode.traditionalChinese.languageIdentifier
                let configuration = SpiraConfiguration.withSampleAppDials
                let memory = SpiraPreviewMemory(configuration)
                let model = SettingsFeatureModel(dependencies: memory.dependencies)
                guard let safari = configuration.profiles.first(where: { $0.bundleIdentifier == "com.apple.Safari" }),
                      let recipe = model.templateDefinitions.first(where: { $0.reference.gestureID == "split" }) else {
                    throw CocoaError(.coderInvalidValue)
                }
                model.beginTemplateUse(.template(recipe.reference))
                guard case .templateUse(let template) = model.presentedSheet else { throw CocoaError(.coderInvalidValue) }
                model.beginPackageOperationUse("app.spira.safari", operationID: "safari.newTab")
                guard case .operationUse(let operation) = model.presentedSheet else { throw CocoaError(.coderInvalidValue) }
                let templatePositions = template.targets(in: .init(profile: safari))
                let operationSlots = operation.selection.placements(in: configuration, profileID: safari.id)
                guard !template.targets(in: .global).isEmpty,
                      !templatePositions.isEmpty,
                      configuration.profiles.filter({ $0.id != safari.id }).allSatisfy({
                          operation.selection.placements(in: configuration, profileID: $0.id).isEmpty
                      }),
                      operationSlots.contains(where: { $0.slot == .dial(nil) }),
                      memory.configuration == configuration else { throw CocoaError(.coderInvalidValue) }

                let templateFlow = GestureUseView(context: template, error: nil,
                    prepare: { _, _ in nil }, save: { _ in false }, finished: { _ in }, close: {})
                let operationFlow = PackageOperationUseView(context: operation, error: nil, choose: { _ in }, close: {})
                let size = CGSize(width: 600, height: 720)
                let icons = SettingsAppIconCanvasFixture.source
                try await captureExecution(templateFlow.environment(\.settingsAppIcons, icons)
                    .environment(\.templateSourcePackages, model.packageUnits),
                    name: "template-apps", size: size, directory: directory, waitForSurface: false,
                    expectedState: ["globalAvailable": true, "safariAvailable": true])
                try await captureExecution(operationFlow.environment(\.settingsAppIcons, icons),
                    name: "operation-apps", size: size, directory: directory, waitForSurface: false,
                    expectedState: ["globalAvailable": false, "safariAvailable": true])
                try await captureExecution(templateFlow.previewPositions(.init(profile: safari)).environment(\.settingsAppIcons, icons)
                    .environment(\.templateSourcePackages, model.packageUnits),
                    name: "template-positions", size: size, directory: directory, waitForSurface: false,
                    expectedState: ["profile": "Safari", "positionCount": templatePositions.count])
                try await captureExecution(operationFlow.previewPositions(safari.id).environment(\.settingsAppIcons, icons),
                    name: "operation-positions", size: size, directory: directory, waitForSurface: false,
                    expectedState: ["profile": "Safari", "positionCount": operationSlots.count])
                finishCaptureEvidence(); exit(0)
            } catch { fputs("Placement picker comparison failed: \(error)\n", stderr); exit(1) }
        }
        NSApp.run(); exit(0)
    }
    if CommandLine.arguments.contains("--gesture-review-comparison-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                LocalizationContext.language.languageIdentifier = AppLanguageMode.traditionalChinese.languageIdentifier
                let package = SettingsAuthorCanvasFixtures.windowPackage()
                let previous = try PackageSourceLifecycle.storing(package, in: .withSampleAppDials)
                let memory = SpiraPreviewMemory(previous)
                let model = SettingsFeatureModel(dependencies: memory.dependencies)
                guard let profile = previous.profiles.first(where: { $0.bundleIdentifier == "com.apple.Safari" }),
                      let unit = model.packageUnits.first(where: { $0.id == package.manifest.id }),
                      let kit = unit.configurations.first,
                      let edge = unit.application(for: kit).edges.first else { throw CocoaError(.coderInvalidValue) }
                model.beginTemplateUse(.template(edge.gesture))
                guard case .templateUse(let template) = model.presentedSheet else { throw CocoaError(.coderInvalidValue) }
                let preset = GestureKitApplicationContext(definition: unit.application(for: kit),
                    previous: previous, definitions: model.templateDefinitions, nativeSource: unit)
                let choices = PackageConfigurationChoices(edges: [edge.region], dial: false, destination: .application("com.apple.Safari"))
                guard let single = await model.reviewTemplateUse(template, destination: .init(profile: profile), region: edge.region),
                      let whole = await model.reviewAppPreset(preset, choices: choices) else {
                    fputs("Could not prepare fixture reviews: \(model.message ?? "")\n", stderr)
                    throw CocoaError(.coderInvalidValue)
                }
                let before = try ConfigurationResolver.resolve(previous, mode: .inspect(target: .profile(profile.id)))
                let afterSingle = try ConfigurationResolver.resolve(single.candidate, mode: .inspect(target: .profile(profile.id)))
                let afterWhole = try ConfigurationResolver.resolve(whole.candidate, mode: .inspect(target: .profile(profile.id)))
                guard let inherited = before.edges.first(where: { $0.binding.startRegion == edge.region }),
                      let applied = afterSingle.edges.first(where: { $0.binding.startRegion == edge.region }),
                      let appliedKit = afterWhole.edges.first(where: { $0.binding.startRegion == edge.region }),
                      inherited.mode == .inherit, applied.mode == .custom, appliedKit.mode == .custom,
                      before.profileActive, afterSingle.profileActive, afterWhole.profileActive,
                      inherited.configuredEnabled, applied.configuredEnabled, appliedKit.configuredEnabled else {
                    throw CocoaError(.coderInvalidValue)
                }
                func labels(_ ids: [String], in configuration: SpiraConfiguration) -> [String?] {
                    ids.map { id in configuration.actions.first { $0.id == id }?.displayName }
                }
                guard applied.binding.axis == inherited.binding.axis, applied.binding.axis == appliedKit.binding.axis,
                      applied.binding.stageCount > 0, applied.binding.stageCount == inherited.binding.stageCount,
                      applied.binding.stageCount == appliedKit.binding.stageCount,
                      labels(inherited.binding.negativeActionIDs, in: previous) == labels(applied.binding.negativeActionIDs, in: single.candidate),
                      labels(inherited.binding.positiveActionIDs, in: previous) == labels(applied.binding.positiveActionIDs, in: single.candidate),
                      labels(applied.binding.negativeActionIDs, in: single.candidate) == labels(appliedKit.binding.negativeActionIDs, in: whole.candidate),
                      labels(applied.binding.positiveActionIDs, in: single.candidate) == labels(appliedKit.binding.positiveActionIDs, in: whole.candidate),
                      model.configuration == previous else { throw CocoaError(.coderInvalidValue) }
                let size = CGSize(width: 600, height: 720)
                for (name, configuration, state) in [
                    ("settings-inherited", previous, inherited), ("settings-custom", single.candidate, applied)
                ] {
                    let description = try GestureConfigurationDescription.make(profileID: profile.id, edge: edge.region, configuration: configuration)
                    try await captureExecution(GestureEditorView(read: { state.binding }, onUpdate: { _ in false },
                        actions: configuration.actions, selectedStage: .constant(nil), embedded: true,
                        definitions: model.templateDefinitions, commands: .preview, profileMode: state.mode,
                        sourceExplanation: description), name: name, size: size, directory: directory, waitForSurface: false,
                        expectedState: ["destination": "Safari", "mode": state.mode.rawValue, "enabled": true])
                }
                try await captureExecution(GestureUseView(context: template, error: nil, prepare: { _, _ in nil },
                    save: { _ in false }, finished: { _ in }, close: {}).previewReview(single)
                    .environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source),
                    name: "single-template-review", size: size, directory: directory, waitForSurface: false,
                    expectedState: ["destination": "Safari", "before": "inherit", "after": "custom", "enabled": true])
                try await captureExecution(GestureKitUseView(context: preset, error: nil, prepare: { _, _ in nil },
                    save: { _ in false }, finished: { _ in }, close: {}).previewReview(whole)
                    .environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source),
                    name: "whole-configuration-review", size: size, directory: directory, waitForSurface: false,
                    expectedState: ["destination": "Safari", "before": "inherit", "after": "custom", "enabled": true])
                finishCaptureEvidence(); exit(0)
            } catch { fputs("Gesture review comparison failed: \(error)\n", stderr); exit(1) }
        }
        NSApp.run(); exit(0)
    }
    if CommandLine.arguments.contains("--package-updates-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                let language = AppLanguageMode.traditionalChinese
                LocalizationContext.language.languageIdentifier = language.languageIdentifier
                let model = SettingsAuthorCanvasFixtures.packageUpdates()
                let offers = model.builtInPackageUpdates
                await model.reviewBuiltInPackageUpdates(offers)
                guard let sheet = model.presentedSheet, case .builtInPackageUpdates(let review) = sheet,
                      review.offers == offers, offers.count == 3, model.configuration == review.previous else {
                    throw CocoaError(.coderInvalidValue)
                }
                let versions = offers.compactMap { offer in
                    offer.installed.map { $0.manifest.version + " → " + offer.package.manifest.version }
                }
                try await captureExecution(SettingsSheetContent(model: model, sheet: sheet)
                    .foregroundStyle(SpiraColors.contentPrimary).tint(SpiraColors.accentContent),
                    name: "package-updates-" + language.rawValue, size: BuiltInPackageUpdateView.size,
                    directory: directory, waitForSurface: false,
                    expectedState: ["packageIDs": offers.map(\.id), "versions": versions, "inMemoryOnly": true])
                finishCaptureEvidence(); exit(0)
            } catch { fputs("Package updates capture failed: \(error)\n", stderr); exit(1) }
        }
        NSApp.run(); exit(0)
    }
    if CommandLine.arguments.contains("--codex-guide-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                let language = AppLanguageMode.traditionalChinese
                LocalizationContext.language.languageIdentifier = language.languageIdentifier
                let manifest = AppPackageResources.codex.manifest
                guard manifest.guide[language.rawValue] != nil else { throw CocoaError(.coderInvalidValue) }
                try await captureExecution(PackageGuideView(manifest: manifest, close: {}),
                    name: "codex-guide-" + language.rawValue, size: PackageGuideView.size,
                    directory: directory, waitForSurface: false,
                    expectedState: ["packageID": manifest.id, "guideLocale": language.rawValue])
                finishCaptureEvidence(); exit(0)
            } catch { fputs("Codex guide capture failed: \(error)\n", stderr); exit(1) }
        }
        NSApp.run(); exit(0)
    }
    if CommandLine.arguments.contains("--codex-package-only") || CommandLine.arguments.contains("--codex-dial-sheet-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                let language = AppLanguageMode.traditionalChinese
                LocalizationContext.language.languageIdentifier = language.languageIdentifier
                let sheetOnly = CommandLine.arguments.contains("--codex-dial-sheet-only")
                let model = SettingsAuthorCanvasFixtures.codexLibrary(installed: true, disabledDial: sheetOnly)
                let packageID = AppPackageResources.codex.manifest.id
                guard let package = model.packageUnits.first(where: { $0.id == packageID }),
                      let definition = package.gestures.first(where: \.isDial),
                      let context = StandaloneDialApplication(package: package, definition: definition, previous: model.configuration),
                      context.actions.count == 5 else { throw CocoaError(.coderInvalidValue) }
                let shortcuts = context.actions.compactMap { action -> String? in
                    guard case .keyboardShortcut(let shortcut) = action.configuration else { return nil }
                    return shortcut.display
                }
                guard shortcuts.count == context.actions.count else { throw CocoaError(.coderInvalidValue) }
                if sheetOnly {
                    model.beginTemplateUse(.template(definition.reference))
                    guard let sheet = model.presentedSheet, case .standaloneDialUse(let selection) = sheet,
                          selection == context, selection.replacesStoredDial, selection.effectiveDial?.isEnabled == false else {
                        throw CocoaError(.coderInvalidValue)
                    }
                    try await captureExecution(SettingsSheetContent(model: model, sheet: sheet)
                        .environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source)
                        .foregroundStyle(SpiraColors.contentPrimary).tint(SpiraColors.accentContent),
                        name: "codex-dial-sheet-" + language.rawValue, size: StandaloneDialUseView.size,
                        directory: directory, waitForSurface: false,
                        expectedState: ["packageID": packageID, "shortcuts": shortcuts, "requiresReplacement": true,
                                        "existingDialDisabled": true, "inMemoryOnly": true])
                } else {
                    try await captureExecution(SettingsPackageDetailView(model: model, unit: package)
                        .environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source),
                        name: "codex-package-" + language.rawValue, size: CGSize(width: 760, height: 680),
                        directory: directory, waitForSurface: false,
                        expectedState: ["packageID": packageID, "shortcuts": shortcuts, "inMemoryOnly": true])
                }
                finishCaptureEvidence(); exit(0)
            } catch { fputs("Codex package capture failed: \(error)\n", stderr); exit(1) }
        }
        NSApp.run(); exit(0)
    }
    if CommandLine.arguments.contains("--library-flow-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                var languages = AppLanguageMode.allCases.filter { $0 != .automatic }
                if let index = CommandLine.arguments.firstIndex(of: "--capture-language"), CommandLine.arguments.indices.contains(index + 1) {
                    languages = languages.filter { $0.rawValue == CommandLine.arguments[index + 1] }
                    guard !languages.isEmpty else { throw CocoaError(.coderInvalidValue) }
                }
                for language in languages {
                    LocalizationContext.language.languageIdentifier = language.languageIdentifier
                    let model = SettingsAuthorCanvasFixtures.localLibrary()
                    try await captureExecution(SettingsTemplateWorkspace(model: model), name: "library-" + language.rawValue,
                        size: CGSize(width: 700, height: 680), directory: directory, waitForSurface: false)
                    let package = SettingsAuthorCanvasFixtures.windowPackage()
                    try await captureExecution(AuthorSourceReviewView(review: SettingsAuthorCanvasFixtures.sourceReview(package: package),
                        error: nil, isSaving: false, save: { false }, close: {}), name: "source-" + language.rawValue,
                        size: CGSize(width: 580, height: 640), directory: directory, waitForSurface: false)
                    let previous = try PackageSourceLifecycle.storing(package, in: .demo)
                    let memory = SpiraPreviewMemory(previous)
                    let detailModel = SettingsFeatureModel(dependencies: memory.dependencies)
                    guard let unit = detailModel.packageUnits.first(where: { $0.id == package.manifest.id }), let kit = unit.configurations.first else {
                        throw CocoaError(.coderInvalidValue)
                    }
                    try await captureExecution(SettingsPackageDetailView(model: detailModel, unit: unit), name: "detail-" + language.rawValue,
                        size: CGSize(width: 700, height: 680), directory: directory, waitForSurface: false)
                    for destination in [ConfigurationDestination.global, .application("com.apple.Safari")] {
                        let context = GestureKitApplicationContext(definition: unit.application(for: kit), previous: previous, definitions: unit.gestures, nativeSource: unit)
                        let choices = PackageConfigurationChoices(edges: [.top], dial: true, destination: destination)
                        let candidate = try context.candidate(choices: choices)
                        let review = GestureKitApplicationReview(contextID: context.id, choices: choices, candidate: candidate,
                            review: .init(handle: UUID(), prepared: try ConfigurationPlanner.prepared(candidate, previous: previous)))
                        let flow = GestureKitUseView(context: context, error: nil, prepare: { _, _ in nil }, save: { _ in false }, finished: { _ in }, close: {})
                        let suffix = (destination == .global ? "global-" : "app-") + language.rawValue
                        try await captureExecution(flow.previewChoices(choices).environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source),
                            name: "selection-" + suffix, size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                        try await captureExecution(flow.previewReview(review).environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source),
                            name: "review-" + suffix, size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                    }
                }
                finishCaptureEvidence(); exit(0)
            } catch { fputs("Library flow capture failed: \(error)\n", stderr); exit(1) }
        }
        NSApp.run(); exit(0)
    }
    if CommandLine.arguments.contains("--package-ux-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                let package = SettingsAuthorCanvasFixtures.windowPackage()
                for language in AppLanguageMode.allCases where language != .automatic {
                    LocalizationContext.language.languageIdentifier = language.languageIdentifier
                    try await captureExecution(AuthorSourceReviewView(
                        review: SettingsAuthorCanvasFixtures.sourceReview(package: package),
                        error: nil, isSaving: false, save: { false }, close: {}),
                        name: "package-import-" + language.rawValue, size: CGSize(width: 580, height: 640),
                        directory: directory, waitForSurface: false)
                }
                LocalizationContext.language.languageIdentifier = "zh-Hant"
                for route in TwoTabCanvasRoute.packageRoutes {
                    let fixture = TwoTabSettingsCanvasFixture(route: route)
                    await fixture.prepare()
                    try await captureExecution(TwoTabSettingsCanvas(fixture: fixture),
                        name: "package-detail-" + route.rawValue, size: SpiraWorkspaceMetrics.minimumContentSize,
                        directory: directory, waitForSurface: false)
                }
                let fixture = TwoTabSettingsCanvasFixture(route: .windows)
                await fixture.prepare()
                let context = ActionComposition(placement: .init(profileID: "default", region: nil, slot: .dial(nil)),
                    previous: fixture.model.configuration, action: nil, locksProvider: false)
                let choices = fixture.model.packageOperationChoices(for: context)
                try await captureExecution(ActionCompositionView(context: context, dependencies: SpiraPreviewMemory(context.previous).dependencies.editor,
                    save: { _ in false }, close: {}, packageOperations: choices, choosePackageOperation: { _ in }),
                    name: "action-create", size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                for query in ["CalDays", "no-such-operation"] {
                    try await captureExecution(ActionFunctionSearchView(functions: ActionFunction.all, query: .constant(query), choose: { _ in },
                        packageOperations: choices, choosePackageOperation: { _ in }),
                        name: "action-search-" + query, size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                }
                try await captureExecution(ActionEditorView(macOSShortcuts: .unavailable,
                    action: SpiraConfiguration.demo.actions[0], onChange: { _ in false }, onClose: {}, onRemove: {}, onReplace: {}),
                    name: "action-change-function", size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                try await captureExecution(DialConfigurationCanvasFixture.view(), name: "dial-overview",
                    size: CGSize(width: 380, height: 1050), directory: directory, waitForSurface: false)
                let packageMemory = SpiraPreviewMemory(try PackageSourceLifecycle.storing(package, in: .demo))
                let packageModel = SettingsFeatureModel(dependencies: packageMemory.dependencies)
                packageModel.beginPackageKitUse(package.manifest.id, kitID: package.manifest.configurations[0].id)
                guard case .appPresetUse(let application) = packageModel.presentedSheet else { throw CocoaError(.coderInvalidValue) }
                try await captureExecution(GestureKitUseView(context: application, error: nil,
                    prepare: { _, _ in nil }, save: { _ in false }, finished: { _ in }, close: {}),
                    name: "package-apply-configuration", size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                finishCaptureEvidence(); exit(0)
            } catch { fputs("Package UX capture failed: \(error)\n", stderr); exit(1) }
        }
        NSApp.run(); exit(0)
    }
    if CommandLine.arguments.contains("--two-tab-only") || CommandLine.arguments.contains("--windows-package-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                let windowsOnly = CommandLine.arguments.contains("--windows-package-only")
                var languages: [AppLanguageMode] = [.english, .traditionalChinese, .simplifiedChinese, .japanese, .german, .french, .italian, .spanish]
                if windowsOnly {
                    languages = [.traditionalChinese]
                } else if let index = CommandLine.arguments.firstIndex(of: "--capture-language") {
                    guard CommandLine.arguments.indices.contains(index + 1),
                          let selected = languages.first(where: { $0.rawValue == CommandLine.arguments[index + 1] }) else { throw CocoaError(.coderInvalidValue) }
                    languages = [selected]
                }
                for language in languages {
                    LocalizationContext.language.languageIdentifier = language.languageIdentifier
                    for route in windowsOnly ? [.windows] : TwoTabCanvasRoute.packageRoutes {
                        let fixture = TwoTabSettingsCanvasFixture(route: route)
                        await fixture.prepare()
                        let name = route.rawValue
                        guard fixture.tab == .details, fixture.route == route else { throw CocoaError(.coderInvalidValue) }
                        var expectedState: [String: Any] = ["primaryTab": "details", "detailRoute": name, "inMemoryOnly": true]
                        if windowsOnly {
                            let visible = AppPackageResources.gestureReference(packageID: "app.spira.windows", gestureID: "split")
                            let hidden = AppPackageResources.gestureReference(packageID: "app.spira.windows", gestureID: "verticalSplit")
                            await fixture.model.setTemplatesVisible(false, references: [hidden])
                            guard fixture.model.isTemplateVisible(visible), !fixture.model.isTemplateVisible(hidden) else {
                                throw CocoaError(.coderInvalidValue)
                            }
                            expectedState["visibleGesture"] = visible.gestureID
                            expectedState["hiddenGesture"] = hidden.gestureID
                        }
                        try await captureExecution(TwoTabSettingsCanvas(fixture: fixture),
                            name: "two-tab-" + name + "-" + language.rawValue,
                            size: SpiraWorkspaceMetrics.minimumContentSize, directory: directory, waitForSurface: false,
                            expectedState: expectedState)
                    }
                    if windowsOnly { continue }
                    let fixture = TwoTabSettingsCanvasFixture()
                    await fixture.openGesture(resolve: false)
                    guard fixture.tab == .gestures, fixture.model.selectedGesture?.startRegion == .bottom else { throw CocoaError(.coderInvalidValue) }
                    try await captureExecution(TwoTabSettingsCanvas(fixture: fixture),
                        name: "two-tab-gestures-" + language.rawValue,
                        size: SpiraWorkspaceMetrics.minimumContentSize, directory: directory,
                        expectedState: ["primaryTab": "gestures", "selectedEdge": "bottom", "inMemoryOnly": true])
                }
                finishCaptureEvidence(); exit(0)
            } catch { fputs("Two-tab capture failed: \(error)\n", stderr); exit(1) }
        }
        NSApp.run(); exit(0)
    }
    if CommandLine.arguments.contains("--gesture-customization-only") {
        for mode in AppLanguageMode.allCases where mode != .automatic {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            for custom in [false, true] {
                let fixture = gestureCaptureFixture(.windowSplit, custom: custom)
                let binding = fixture.selectedGesture!
                try capture(GestureEditorView(read: { binding }, onUpdate: { _ in false }, actions: fixture.configuration.actions,
                    selectedStage: .constant(nil), embedded: true, commands: .preview),
                    name: "gesture-customization-" + (custom ? "after-" : "before-") + mode.rawValue,
                    size: CGSize(width: 420, height: 900), directory: directory)
                if !custom {
                    try MainActor.assumeIsolated {
                        let editor = GestureEditorView(read: { binding }, onUpdate: { _ in false }, actions: fixture.configuration.actions,
                            selectedStage: .constant(nil), embedded: true, commands: .preview)
                        try capture(editor.previewCustomizationConfirmation(), name: "gesture-customization-confirm-" + mode.rawValue,
                            size: CGSize(width: 480, height: 650), directory: directory, presentedAlert: true)
                    }
                }
            }
        }
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--settings-content-flows-only") {
        for mode in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            let (configuration, definitions, preset) = try resolveCaptureContent()
            for custom in [false, true] {
                let fixture = gestureCaptureFixture(.resolveShuttle, custom: custom)
                let binding = fixture.selectedGesture!
                let editor = GestureEditorView(read: { binding }, onUpdate: { _ in false }, actions: fixture.configuration.actions,
                    selectedStage: .constant(nil), embedded: true, commands: .preview)
                try capture(editor, name: "resolve-shuttle-" + (custom ? "custom-" : "template-") + mode.rawValue,
                    size: CGSize(width: 420, height: 1000), directory: directory)
                if !custom {
                    try capture(editor.previewNavigationPath([.operationSettings]), name: "resolve-change-function-" + mode.rawValue,
                        size: CGSize(width: 420, height: 800), directory: directory)
                    try MainActor.assumeIsolated {
                        try capture(editor.previewCustomizationConfirmation(), name: "resolve-custom-confirmation-" + mode.rawValue,
                            size: CGSize(width: 480, height: 650), directory: directory, presentedAlert: true)
                    }
                }
            }
            try capture(ContentLibraryView(definitions: definitions, configurations: [preset], selection: .constant(nil),
                query: .constant("Resolve"), path: .constant([.search])), name: "resolve-content-search-" + mode.rawValue,
                size: CGSize(width: 600, height: 720), directory: directory)
            let context = GestureKitApplicationContext(definition: preset, previous: configuration, definitions: definitions)
            let flow = GestureKitUseView(context: context, error: nil, prepare: { _, _ in nil }, save: { _ in false }, finished: { _ in }, close: {})
            try capture(flow, name: "resolve-config-selection-" + mode.rawValue, size: CGSize(width: 600, height: 720), directory: directory)
            let review = try capturePresetReview(context)
            try capture(flow.previewReview(review), name: "resolve-config-review-" + mode.rawValue, size: CGSize(width: 600, height: 720), directory: directory)
        }
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--app-preset-only") {
        for mode in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            let (configuration, definitions, preset) = try resolveCaptureContent()
            let first = GestureKitApplicationContext(definition: preset, previous: configuration, definitions: definitions)
            let candidate = try PackageConfigurationPlanner.applying(preset, choices: first.choices, to: first.previous, definitions: definitions)
            let existing = GestureKitApplicationContext(definition: preset, previous: candidate, definitions: definitions)
            for (name, context) in [("first", first), ("existing", existing)] {
                let view = GestureKitUseView(context: context, error: nil, prepare: { _, _ in nil }, save: { _ in false }, finished: { _ in }, close: {})
                try capture(view.environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source), name: "app-preset-" + name + "-" + mode.rawValue,
                    size: CGSize(width: 600, height: 720), directory: directory)
                let review = try capturePresetReview(context)
                try capture(view.previewReview(review).environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source), name: "app-preset-review-" + name + "-" + mode.rawValue,
                    size: CGSize(width: 600, height: 720), directory: directory)
            }
        }
        print("Captured App preset selection and review in three languages: \(directory.path)")
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--action-feedback-only") {
        for mode in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            let subject = ActionFeedbackSubject.operation(title: L10n.Settings.shuttleOperation, icon: .systemSymbol("backward.end.fill"))
            for (name, detail) in [
                ("command", [String(localized: L10n.System.shuttleCommandFailed), String(localized: L10n.System.keyboardFailed),
                             String(localized: L10n.System.shuttleStopUnconfirmed)].joined(separator: "\n")),
                ("release", [String(localized: L10n.System.keyboardFailed), String(localized: L10n.System.shuttleStopUnconfirmed)].joined(separator: "\n"))
            ] {
                try capture(ActionFeedbackView(subject: subject, detail: detail),
                    name: "action-feedback-" + name + "-" + mode.rawValue,
                    size: CGSize(width: 360, height: 132), directory: directory)
            }
        }
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--dial-rendering-comparison") {
        guard CommandLine.arguments.contains("--native") else {
            print("Dial hosting comparisons require --native so screen captures include child panels and RealityKit.")
            exit(2)
        }
        NSApp.setActivationPolicy(.regular)
        Task { @MainActor in
            do {
                for rendering in TrackpadDialRenderingMode.allCases {
                    try await captureExecution(TrackpadDialRenderingComparison(rendering: rendering),
                        name: "dial-render-" + rendering.rawValue + (CommandLine.arguments.contains("--dark") ? "-dark" : "-light"),
                        size: TrackpadDialRenderingComparison.size, directory: directory)
                }
                print("Captured identical-scene embedded/native Dial comparison: \(directory.path)")
                finishCaptureEvidence(); exit(0)
            } catch {
                FileHandle.standardError.write(Data("Dial comparison failed: \(error)\n".utf8)); exit(1)
            }
        }
        NSApp.run()
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--execution-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                for mode in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
                    LocalizationContext.language.languageIdentifier = mode.languageIdentifier
                    for scenario in ["debug-gestures", "debug-settings", "running-settings", "debug-permissions", "debug-input"] {
                        var state = SpiraPreviewState()
                        state.size = SpiraWorkspaceMetrics.minimumContentSize
                        state.languageMode = mode
                        state.readinessStatus.actionsSuppressed = scenario != "running-settings"
                        if scenario.hasSuffix("settings") { state.section = .settings }
                        if scenario == "debug-permissions" { state.readinessStatus.inputMonitoring = false }
                        if scenario == "debug-input" { state.readinessStatus.eventTapRunning = false }
                        try await captureExecution(SettingsCanvasPreview(state: state), name: scenario + "-" + mode.rawValue,
                            size: state.size, directory: directory)
                    }
                }
                print("Captured execution state in three languages: \(directory.path)")
                finishCaptureEvidence(); exit(0)
            } catch {
                FileHandle.standardError.write(Data("Execution capture failed: \(error)\n".utf8))
                exit(1)
            }
        }
        NSApp.run()
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--permission-termination-only") {
        NSApp.setActivationPolicy(.accessory)
        MainActor.assumeIsolated {
            let probe = PermissionSheetTerminationProbe(directory: directory)
            NSApp.delegate = probe
            probe.start()
            withExtendedLifetime(probe) { NSApp.run() }
        }
        exit(1)
    }
    if CommandLine.arguments.contains("--permission-recovery-only") {
        Task { @MainActor in
            do {
                LocalizationContext.language.languageIdentifier = AppLanguageMode.traditionalChinese.languageIdentifier
                for scenario in [OnboardingCanvasPreview.Scenario.repair, .monitoringGranted, .permissionsGranted, .eventTapStopped, .noDevice] {
                    let model = OnboardingFeatureModel(dependencies: .init(), send: { _ in })
                    model.receivePresentation(OnboardingCanvasPreview.snapshot(step: .verification, repair: true, scenario: scenario))
                    try await captureExecution(SpiraPermissionRecoveryView(model: model, onDone: {})
                        .environment(\.onboardingVisualTime, 3),
                        name: "permission-recovery-" + scenario.rawValue + "-zh-Hant",
                        size: CGSize(width: 560, height: model.status.permissionsGranted && !model.status.isReady ? 420 : 320), directory: directory, waitForSurface: false,
                        expectedState: ["fixture": scenario.rawValue, "surface": "permissionRecoverySheetContent"])
                }
                finishCaptureEvidence(); exit(0)
            } catch {
                FileHandle.standardError.write(Data("Permission recovery capture failed: \(error)\n".utf8))
                exit(1)
            }
        }
        NSApp.run()
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--onboarding-only") {
        let supported: [AppLanguageMode] = [.english, .simplifiedChinese, .traditionalChinese]
        let languageIndex = CommandLine.arguments.firstIndex(of: "--capture-language")
        let language = languageIndex.flatMap { CommandLine.arguments.indices.contains($0 + 1) ? CommandLine.arguments[$0 + 1] : nil }
        let modes = language.map { value in supported.filter { $0.rawValue == value } } ?? supported
        guard !modes.isEmpty else { fatalError("Unsupported onboarding capture language") }
        let reduced = CommandLine.arguments.contains("--reduce-motion")
        Task { @MainActor in
            do {
                for mode in modes {
                    LocalizationContext.language.languageIdentifier = mode.languageIdentifier
                    for step in OnboardingPlan.Step.allCases {
                        try await captureExecution(OnboardingCanvasPreview(step: step)
                            .environment(\.onboardingVisualTime, step == .welcome ? 5.4 : 3)
                            .environment(\.onboardingReduceMotionOverride, reduced),
                            name: "onboarding-" + step.rawValue + "-" + mode.rawValue,
                            size: SpiraWorkspaceMetrics.minimumContentSize, directory: directory,
                            waitForSurface: step == .welcome)
                    }
                    for scenario in OnboardingCanvasPreview.Scenario.allCases {
                        try await captureExecution(OnboardingCanvasPreview(scenario: scenario)
                            .environment(\.onboardingVisualTime, 3)
                            .environment(\.onboardingReduceMotionOverride, reduced),
                            name: "onboarding-" + scenario.rawValue + "-" + mode.rawValue,
                            size: SpiraWorkspaceMetrics.minimumContentSize, directory: directory, waitForSurface: false)
                    }
                }
                print("Captured onboarding: \(directory.path)")
                finishCaptureEvidence(); exit(0)
            } catch {
                FileHandle.standardError.write(Data("Onboarding capture failed: \(error)\n".utf8))
                exit(1)
            }
        }
        NSApp.run()
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--appearance-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                for mode in AppLanguageMode.allCases where mode != .automatic {
                    LocalizationContext.language.languageIdentifier = mode.languageIdentifier
                    try await captureExecution(AppearanceCanvasFixture(), name: "appearance-" + mode.rawValue,
                        size: CGSize(width: 900, height: 1004), directory: directory, waitForSurface: false,
                        expectedState: ["stateMatrix": ["normal", "selected", "waiting", "disabled", "error"], "productionEdgeAndDial": true, "authoredAppearanceCaptured": true, "hostFallback": true, "appearanceEditing": false, "sourceLookup": false, "standaloneSVG": true, "sizes": [16, 24, 32], "writes": 0])
                }
                finishCaptureEvidence(); exit(0)
            } catch {
                FileHandle.standardError.write(Data("Appearance capture failed: \(error)\n".utf8)); exit(1)
            }
        }
        NSApp.run()
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--language-options-only") {
        try MainActor.assumeIsolated {
            for interface in AppLanguageMode.allCases where interface != .automatic {
                LocalizationContext.language.languageIdentifier = interface.languageIdentifier
                try capture(VStack(spacing: 16) {
                    ForEach(AppLanguageMode.allCases, id: \.self) { selected in
                        SpiraSettingsSelectRow(title: L10n.Settings.language, systemImage: "globe",
                            options: AppLanguageMode.allCases, selected: selected,
                            optionTitle: { $0.title }, choose: { _ in })
                    }
                }.padding(24).frame(width: 640).background(SpiraColors.canvas),
                    name: "language-options-" + interface.rawValue,
                    size: CGSize(width: 640, height: 600), directory: directory,
                    expectedState: ["surface": "languageOptions", "optionCount": AppLanguageMode.allCases.count,
                        "interfaceLanguage": interface.rawValue])
            }
        }
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--cli-only") {
        try MainActor.assumeIsolated {
            LocalizationContext.language.languageIdentifier = "zh-Hant"
            for installed in [false, true] {
                let model = CommandLineToolsModel(value: installed
                    ? .init(state: .installed, manager: .spira, entry: "/Users/example/.local/bin/spira",
                            canInstall: false, pathCommand: #"export PATH="$HOME/.local/bin:$PATH""#)
                    : .init(canInstall: true))
                try capture(CommandLineToolsSection(model: model)
                    .frame(width: 672).padding(24)
                    .frame(width: 720, height: 300, alignment: .topLeading)
                    .background(SpiraColors.canvas),
                    name: "cli-" + (installed ? "installed" : "not-installed") + "-zh-Hant",
                    size: CGSize(width: 720, height: 300), directory: directory,
                    expectedState: ["fixture": installed ? "installed" : "notInstalled",
                        "surface": "commandLineTools", "liveInstallation": false])
            }
        }
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--settings-only") {
        Task { @MainActor in
            do {
                LocalizationContext.language.languageIdentifier = "zh-Hant"
                let fixture = TwoTabSettingsCanvasFixture(route: .general)
                fixture.general.languageMode = .traditionalChinese
                fixture.general.appearanceMode = .light
                await fixture.prepare()
                try await captureExecution(TwoTabSettingsCanvas(fixture: fixture),
                    name: "settings-zh-Hant", size: CGSize(width: 1120, height: 780),
                    directory: directory, waitForSurface: false,
                    expectedState: ["fixture": "settings", "surface": "generalSettings"])
                finishCaptureEvidence(); exit(0)
            } catch {
                FileHandle.standardError.write(Data("Settings capture failed: \(error)\n".utf8))
                exit(1)
            }
        }
        NSApp.run()
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--template-center-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                for language in AppLanguageMode.allCases where language != .automatic {
                    LocalizationContext.language.languageIdentifier = language.languageIdentifier
                    var configuration = SpiraConfiguration.withSampleAppDials
                    var firstSource = SettingsAuthorCanvasFixtures.windowPackage()
                    firstSource.manifest.id = "org.example.caldays.first"
                    var secondSource = firstSource; secondSource.manifest.id = "org.example.caldays.second"
                    configuration.sourceEntries += [firstSource, secondSource].map { .init(package: $0, acquisition: .externalFile) }
                    let model = SettingsFeatureModel(dependencies: SpiraPreviewMemory(configuration).dependencies)
                    await model.requestNavigation(.page(.library))
                    try await captureExecution(SettingsPresentationView(model: model) { EmptyView() },
                        name: "template-center-" + language.rawValue, size: CGSize(width: 1024, height: 700), directory: directory, waitForSurface: false)
                    guard let split = model.templateDefinitions.first(where: { $0.reference.gestureID == "split" }),
                          let volume = model.templateDefinitions.first(where: { $0.reference.gestureID == "volume" }) else { throw CocoaError(.coderInvalidValue) }
                    model.templateCenterPath = [.category(split.category)]
                    try await captureExecution(SettingsPresentationView(model: model) { EmptyView() },
                        name: "template-category-" + language.rawValue, size: CGSize(width: 1024, height: 700), directory: directory, waitForSurface: false)
                    model.templateCenterPath = [.search]
                    model.templateCenterQuery = model.templateDefinitions.first { $0.reference.source.packageID == "extension.org.example.caldays.first" }!.displayTitle
                    try await captureExecution(SettingsPresentationView(model: model) { EmptyView() },
                        name: "template-search-" + language.rawValue, size: CGSize(width: 1024, height: 700), directory: directory, waitForSurface: false)
                    model.selectLibraryTemplate(volume.reference)
                    try await captureExecution(SettingsPresentationView(model: model) { EmptyView() },
                        name: "template-continuous-" + language.rawValue, size: CGSize(width: 1024, height: 700), directory: directory, waitForSurface: false)
                    let tap = TemplateOperationGuide(identity: "tap-preview", axis: .vertical,
                        interaction: .staged([]), actions: split.actions, trigger: .init(activation: .tap, tapZones: [
                            .init(id: "first", lower: 0, upper: 0.3, actionID: split.actions[0].id),
                            .init(id: "last", lower: 0.6, upper: 1, actionID: split.actions[1].id)]))
                    try await captureExecution(ScrollView { TemplateOperationGuideView(guide: tap).padding(20) }
                        .foregroundStyle(SpiraColors.contentPrimary).tint(SpiraColors.accentContent).background(SpiraColors.surface),
                        name: "template-tap-" + language.rawValue, size: CGSize(width: 360, height: 900), directory: directory, waitForSurface: false)
                    model.templateCenterPath = [.category(split.category)]
                    model.templateCenterQuery = ""
                    let item = TemplateLibraryItem.template(split.reference)
                    model.selectTemplateLibraryItem(item)
                    try await captureExecution(SettingsPresentationView(model: model) { EmptyView() },
                        name: "template-detail-" + language.rawValue, size: CGSize(width: 1024, height: 700), directory: directory, waitForSurface: false)
                    model.beginTemplateUse(item)
                    guard case .templateUse(let context) = model.presentedSheet,
                          let profile = configuration.profiles.first(where: { !$0.isDefault }),
                          let target = context.targets(in: .init(profile: profile)).first,
                          let review = await model.reviewTemplateUse(context, destination: .init(profile: profile), region: target.startRegion) else { throw CocoaError(.coderInvalidValue) }
                    let flow = GestureUseView(context: context, error: nil, prepare: { await model.reviewTemplateUse(context, destination: $0, region: $1) },
                        save: { _ in false }, finished: { _ in }, close: {})
                    try await captureExecution(flow.environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source).environment(\.templateSourcePackages, model.packageUnits), name: "template-apps-" + language.rawValue,
                        size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                    try await captureExecution(flow.previewPositions(.init(profile: profile)).environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source).environment(\.templateSourcePackages, model.packageUnits), name: "template-positions-" + language.rawValue,
                        size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                    try await captureExecution(flow.previewReview(review).environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source).environment(\.templateSourcePackages, model.packageUnits), name: "template-review-" + language.rawValue,
                        size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                    try await captureExecution(ContentLibraryView(definitions: [], selection: .constant(nil), section: .constant(.gestures))
                        .foregroundStyle(SpiraColors.contentPrimary).tint(SpiraColors.accentContent).background(SpiraColors.canvas),
                        name: "template-empty-" + language.rawValue, size: CGSize(width: 600, height: 680), directory: directory, waitForSurface: false)
                }
                finishCaptureEvidence(); exit(0)
            } catch { FileHandle.standardError.write(Data("Template center capture failed: \(error)\n".utf8)); exit(1) }
        }
        NSApp.run(); exit(0)
    }
    if CommandLine.arguments.contains("--gesture-layers-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                for language in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
                    LocalizationContext.language.languageIdentifier = language.languageIdentifier
                    let staged = gestureCaptureFixture(.windowSplit)
                    let custom = gestureCaptureFixture(.windowSplit, custom: true)
                    let continuous = gestureCaptureFixture(.volumeContinuous)
                    let shuttle = gestureCaptureFixture(.resolveShuttle)
                    let pages: [(String, GestureBinding, [SpiraAction], [GestureEditorView.DetailRoute])] = [
                        ("stage-template", staged.selectedGesture!, staged.configuration.actions, []),
                        ("stage-custom", custom.selectedGesture!, custom.configuration.actions, []),
                        ("continuous-template", continuous.selectedGesture!, continuous.configuration.actions, []),
                        ("shuttle-template", shuttle.selectedGesture!, shuttle.configuration.actions, []),
                        ("stage-zones", custom.selectedGesture!, custom.configuration.actions, [.regionSettings]),
                        ("stage-feedback", custom.selectedGesture!, custom.configuration.actions, [.feedbackSettings]),
                        ("template-operation", staged.selectedGesture!, staged.configuration.actions, [.operationSettings]),
                        ("template-source", staged.selectedGesture!, staged.configuration.actions, []),
                        ("custom-source", custom.selectedGesture!, custom.configuration.actions, [])]
                    for (name, binding, actions, path) in pages {
                        try await captureExecution(GestureEditorView(read: { binding }, onUpdate: { _ in false }, actions: actions,
                            selectedStage: .constant(nil), embedded: true, commands: .preview).previewNavigationPath(path),
                            name: "layers-" + name + "-" + language.rawValue, size: CGSize(width: 380, height: 1050), directory: directory, waitForSurface: false)
                    }
                    for (name, inherited, canInherit, path) in [
                        ("global", false, false, [DialActionsEditorView.Page]()),
                        ("inherited", true, true, []), ("custom", false, true, []),
                        ("preferences", false, false, [.preferences])] {
                        try await captureExecution(DialConfigurationCanvasFixture.view(path: path, isInherited: inherited, canInherit: canInherit),
                            name: "layers-dial-" + name + "-" + language.rawValue,
                            size: CGSize(width: 380, height: 1050), directory: directory, waitForSurface: false)
                    }
                    let context = ActionComposition(placement: .init(profileID: "default", region: nil, slot: .dial(nil)),
                        previous: staged.configuration, action: nil, locksProvider: false)
                    try await captureExecution(ActionCompositionView(context: context, dependencies: SpiraPreviewMemory(staged.configuration).dependencies.editor,
                        save: { _ in false }, close: {}), name: "layers-create-reuse-" + language.rawValue,
                        size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                }
                finishCaptureEvidence(); exit(0)
            } catch { FileHandle.standardError.write(Data("Gesture layers capture failed: \(error)\n".utf8)); exit(1) }
        }
        NSApp.run(); exit(0)
    }
    if CommandLine.arguments.contains("--action-presets-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                for language in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
                    LocalizationContext.language.languageIdentifier = language.languageIdentifier
                    var configuration = SpiraConfiguration.demo
                    configuration.savedActionPresets = ActionPresetCanvasFixture.presets
                    let dependencies = SpiraPreviewMemory(configuration).dependencies
                    let positions: [(String, ActionPlacement)] = [
                        ("dial", .init(profileID: "default", region: nil, slot: .dial(nil))),
                        ("stage", .init(profileID: "default", region: .top, slot: .stage(0, negative: true))),
                        ("tap", .init(profileID: "default", region: .bottom, slot: .tap(nil)))]
                    for (name, placement) in positions {
                        let context = ActionComposition(placement: placement, previous: configuration, action: nil, locksProvider: false)
                        try await captureExecution(ActionCompositionView(context: context, dependencies: dependencies.editor, save: { _ in false }, close: {},
                            presets: configuration.savedActionPresets, savePreset: { _, _, _ in true }),
                            name: "preset-entry-" + name + "-" + language.rawValue, size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                    }
                    let placement = positions[0].1
                    let context = ActionComposition(placement: placement, previous: configuration, action: nil, locksProvider: false)
                    try await captureExecution(ActionCompositionView(context: context, dependencies: dependencies.editor, save: { _ in false }, close: {},
                        presets: configuration.savedActionPresets, savePreset: { _, _, _ in true }).previewPresets(),
                        name: "preset-list-" + language.rawValue, size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                    let local = ActionComposition(placement: placement, previous: configuration, action: nil, locksProvider: false,
                        seed: configuration.savedActionPresets[0].instantiate())
                    try await captureExecution(ActionCompositionView(context: local, dependencies: dependencies.editor, save: { _ in false }, close: {},
                        presets: configuration.savedActionPresets, savePreset: { _, _, _ in true }),
                        name: "preset-local-copy-" + language.rawValue, size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                    try await captureExecution(ActionPresetForm(title: L10n.Settings.saveActionPreset, initialName: configuration.savedActionPresets[0].name,
                        presets: configuration.savedActionPresets, save: { _, _ in true }, close: {})
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(SpiraColors.canvas),
                        name: "preset-save-" + language.rawValue, size: CGSize(width: 520, height: 360), directory: directory, waitForSurface: false)
                    try await captureExecution(ActionPresetForm(title: L10n.Settings.renameActionPreset, initialName: configuration.savedActionPresets[0].name,
                        save: { _, _ in true }, close: {})
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(SpiraColors.canvas),
                        name: "preset-rename-" + language.rawValue, size: CGSize(width: 520, height: 300), directory: directory, waitForSurface: false)
                    try await captureExecution(ActionPresetListView(presets: [], capability: .oneShot, choose: { _ in }, rename: { _, _ in true }, remove: { _ in true })
                        .foregroundStyle(SpiraColors.contentPrimary).tint(SpiraColors.accentContent).background(SpiraColors.canvas),
                        name: "preset-empty-" + language.rawValue, size: CGSize(width: 560, height: 620), directory: directory, waitForSurface: false)
                    try await captureExecution(ActionPresetListView(presets: configuration.savedActionPresets, capability: .continuous, choose: { _ in }, rename: { _, _ in true }, remove: { _ in true })
                        .foregroundStyle(SpiraColors.contentPrimary).tint(SpiraColors.accentContent).background(SpiraColors.canvas),
                        name: "preset-continuous-" + language.rawValue, size: CGSize(width: 560, height: 620), directory: directory, waitForSurface: false)
                }
                finishCaptureEvidence(); exit(0)
            } catch { FileHandle.standardError.write(Data("Preset capture failed: \(error)\n".utf8)); exit(1) }
        }
        NSApp.run(); exit(0)
    }
    if CommandLine.arguments.contains("--action-library-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                for language in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
                    LocalizationContext.language.languageIdentifier = language.languageIdentifier
                    let configuration = SpiraConfiguration.demo
                    let model = SettingsFeatureModel(dependencies: SpiraPreviewMemory(configuration).dependencies)
                    try await captureExecution(ActionFunctionCatalogView(choose: { _ in }),
                        name: "function-catalog-" + language.rawValue, size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                    try await captureExecution(ActionFunctionCatalogView(capability: .continuous, choose: { _ in }),
                        name: "continuous-functions-" + language.rawValue, size: CGSize(width: 600, height: 620), directory: directory, waitForSurface: false)
                    try await captureExecution(ActionFunctionCatalogView(capability: .oneShot, choose: { _ in }).previewCategory(.windows),
                        name: "window-functions-" + language.rawValue, size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                    let search = String(localized: L10n.Settings.windowsCategory)
                    try await captureExecution(ActionFunctionCatalogView(choose: { _ in }).previewSearch(search),
                        name: "function-search-" + language.rawValue, size: CGSize(width: 600, height: 720), directory: directory, waitForSurface: false)
                    try await captureExecution(DialConfigurationCanvasFixture.view(path: [.quickConfiguration]),
                        name: "shared-detail-header-" + language.rawValue, size: CGSize(width: 380, height: 720), directory: directory, waitForSurface: false)
                    let stagePlacement = ActionPlacement(profileID: AppProfile.defaultID, region: .top, slot: .stage(0, negative: false))
                    let stageContext = ActionComposition(placement: stagePlacement, previous: configuration, action: nil, locksProvider: false)
                    try await captureExecution(ActionCompositionView(context: stageContext, dependencies: model.editorDependencies, save: { _ in false }, close: {}),
                        name: "stage-one-shot-picker-" + language.rawValue, size: CGSize(width: 600, height: 740), directory: directory, waitForSurface: false)
                    let placement = ActionPlacement(profileID: "default", region: nil, slot: .dial(nil))
                    var action = ActionFunction(kind: .openURL).draft()
                    action.configuration = .openURL("https://example.com")
                    let context = ActionComposition(placement: placement, previous: configuration, action: nil, locksProvider: false, seed: action)
                    try await captureExecution(ActionCompositionView(context: context, dependencies: model.editorDependencies, save: { _ in false }, close: {}),
                        name: "local-website-" + language.rawValue, size: CGSize(width: 600, height: 740), directory: directory, waitForSurface: false)

                }
            } catch { print("Capture failed: \(error)"); exit(1) }
            finishCaptureEvidence(); exit(0)
        }
        NSApp.run(); exit(0)
    }
    if CommandLine.arguments.contains("--app-profile-list-only") || CommandLine.arguments.contains("--fresh-workspace-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                let language = AppLanguageMode.traditionalChinese
                LocalizationContext.language.languageIdentifier = language.languageIdentifier
                var state = SpiraPreviewState()
                state.size = CGSize(width: 1120, height: 780)
                state.languageMode = language
                let fresh = CommandLine.arguments.contains("--fresh-workspace-only")
                if !fresh {
                    state.configuration = .withSampleAppDials
                    state.selectedGestureID = "top"
                }
                try await captureExecution(
                    SettingsCanvasPreview(state: state, fixedSize: false)
                        .environment(\.showAppProfileListInPreview, !fresh),
                    name: fresh ? "fresh-workspace-zh-Hant" : "app-profile-list-zh-Hant",
                    size: state.size, directory: directory, expectedState: ["globalOnly": fresh], verifyState: {
                        guard !fresh || state.configuration.profiles.map(\.id) == [AppProfile.defaultID] else {
                            throw CocoaError(.coderInvalidValue)
                        }
                    })
                finishCaptureEvidence(); exit(0)
            } catch {
                FileHandle.standardError.write(Data("App workspace capture failed: \(error)\n".utf8))
                exit(1)
            }
        }
        NSApp.run(); exit(1)
    }
    if CommandLine.arguments.contains("--dial-tab-switch-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                LocalizationContext.language.languageIdentifier = AppLanguageMode.traditionalChinese.languageIdentifier
                var settings = GeneralSettingsCanvasState()
                settings.languageMode = .traditionalChinese
                let memory = SpiraPreviewMemory(.demo)
                let model = SettingsFeatureModel(dependencies: memory.dependencies)
                await model.requestNavigation(.mode(.dial))
                let workspace = SettingsPresentationView(model: model) {
                    GeneralSettingsCanvasPreview(state: .constant(settings))
                }
                .environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source)
                try await captureExecution(workspace, name: "dial-tab-switch-before-zh-Hant",
                    size: CGSize(width: 1120, height: 780), directory: directory, switchPage: {
                        await model.requestNavigation(.primary(.details))
                    })
                finishCaptureEvidence(); exit(0)
            } catch {
                FileHandle.standardError.write(Data("Dial tab switch capture failed: \(error)\n".utf8))
                exit(1)
            }
        }
        NSApp.run(); exit(1)
    }
    if CommandLine.arguments.contains("--dial-configuration-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                for language in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
                    LocalizationContext.language.languageIdentifier = language.languageIdentifier
                    var state = SettingsCanvasFixtures.appProfileState(.custom, language: language)
                    state.size = SpiraWorkspaceMetrics.minimumContentSize
                    try await captureExecution(SettingsCanvasPreview(state: state, fixedSize: false),
                        name: "dial-entry-" + language.rawValue, size: state.size, directory: directory)
                    for (name, path) in [("overview", [DialActionsEditorView.Page]()), ("quick", [.quickConfiguration]),
                                         ("apps", [.quickConfiguration, .applications]), ("raycast", [.quickConfiguration, .raycast])] {
                        try await captureExecution(DialConfigurationCanvasFixture.view(path: path),
                            name: "dial-" + name + "-" + language.rawValue, size: CGSize(width: 380, height: 800), directory: directory, waitForSurface: false)
                    }
                    try await captureExecution(RaycastDialSetupView(actions: DialConfigurationCanvasFixture.commands,
                        apply: { _ in true }, add: {}, edit: { _ in }, finished: {})
                        .previewSelection([DialConfigurationCanvasFixture.commands[0].id]).padding(16)
                        .foregroundStyle(SpiraColors.contentPrimary).tint(SpiraColors.accentContent),
                        name: "dial-raycast-selection-" + language.rawValue,
                        size: CGSize(width: 380, height: 640), directory: directory, waitForSurface: false)
                }
                finishCaptureEvidence(); exit(0)
            } catch { FileHandle.standardError.write(Data("Dial configuration capture failed: \(error)\n".utf8)); exit(1) }
        }
        NSApp.run(); finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--macos-shortcuts-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                for mode in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
                    LocalizationContext.language.languageIdentifier = mode.languageIdentifier
                    for target in ["Focus", "Removed"] {
                        try await captureExecution(ActionEditorView(macOSShortcuts: MacOSShortcutCanvasFixture.catalog,
                            action: .init(name: target, icon: "square.stack.3d.up", configuration: .macOSShortcut(target)),
                            onChange: { _ in true }, onClose: {}), name: "macos-shortcut-" + target + "-" + mode.rawValue,
                            size: CGSize(width: 560, height: 680), directory: directory, waitForSurface: false)
                    }
                    let model = MacOSShortcutCatalogModel()
                    await model.refresh(MacOSShortcutCanvasFixture.catalog)
                    try await captureExecution(MacOSShortcutChoiceContent(model: model, catalog: MacOSShortcutCanvasFixture.catalog,
                        selected: "Focus", choose: { _ in }), name: "macos-shortcut-picker-" + mode.rawValue,
                        size: CGSize(width: 372, height: 392), directory: directory, waitForSurface: false)
                }
                finishCaptureEvidence(); exit(0)
            } catch { FileHandle.standardError.write(Data("Shortcut capture failed: \(error)\n".utf8)); exit(1) }
        }
        NSApp.run(); finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--applications-only") {
        NSApp.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
        for mode in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            try await captureExecution(ActionEditorView(macOSShortcuts: MacOSShortcutCanvasFixture.catalog, action: ApplicationActionCanvasFixture.action,
                applications: ApplicationActionCanvasFixture.catalog, onChange: { _ in true }, onClose: {}),
                name: "application-editor-" + mode.rawValue, size: CGSize(width: 560, height: 680), directory: directory, waitForSurface: false)
            try await captureExecution(ApplicationDialSetupView(catalog: ApplicationActionCanvasFixture.catalog, apply: { _ in true }, finished: {})
                .padding(16), name: "application-dial-" + mode.rawValue, size: CGSize(width: 380, height: 640), directory: directory, waitForSurface: false)
            try await captureExecution(ApplicationChoiceContent(applications: ApplicationActionCanvasFixture.applications,
                loaded: true, selectedIDs: ["com.apple.Safari"], choose: { _ in }),
                name: "application-picker-" + mode.rawValue, size: CGSize(width: 372, height: 392), directory: directory, waitForSurface: false)
        }
                print("Captured application actions in three languages: \(directory.path)")
                finishCaptureEvidence(); exit(0)
            } catch {
                FileHandle.standardError.write(Data("Application capture failed: \(error)\n".utf8)); exit(1)
            }
        }
        NSApp.run(); finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--author-package-only") {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let package = try ExtensionPackageLoader.load(from: root.appendingPathComponent("Packages/SpiraExtensionKit/Tests/PublicAuthorSDKTests/Fixtures/Current.json"))
        for mode in AppLanguageMode.allCases where mode != .automatic {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            let definitions = try GestureSourceAdapter.definitions(from: package, locale: mode.languageIdentifier ?? "en")
            let contentPackage = try NativeContentPackage.imported(package, locale: mode.languageIdentifier ?? "en")
            let preset = contentPackage.application(for: contentPackage.configurations[0])
            let context = GestureKitApplicationContext(definition: preset, previous: .demo,
                definitions: definitions, externalPackage: package)
            let view = GestureKitUseView(context: context, error: nil, prepare: { _, _ in nil }, save: { _ in false }, finished: { _ in }, close: {})
            try capture(view, name: "author-package-" + mode.rawValue, size: CGSize(width: 600, height: 720), directory: directory)
            let review = try capturePresetReview(context)
            try capture(view.previewReview(review), name: "author-package-review-" + mode.rawValue,
                size: CGSize(width: 600, height: 720), directory: directory)
        }
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--recovery-only") {
        for mode in AppLanguageMode.allCases where mode != .automatic {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            let model = MainActor.assumeIsolated {
                let memory = SpiraPreviewMemory(.demo)
                var dependencies = memory.dependencies
                dependencies.loadError = { String(localized: L10n.System.configurationChangedOnDisk) }
                return SettingsFeatureModel(dependencies: dependencies)
            }
            try capture(SettingsPresentationView(model: model) { EmptyView() },
                name: "configuration-recovery-" + mode.rawValue,
                size: SpiraWorkspaceMetrics.minimumContentSize, directory: directory)
        }
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--finder-localization-only") {
        for mode in AppLanguageMode.allCases where mode != .automatic {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            let state = SpiraPreviewState(size: SpiraWorkspaceMetrics.minimumContentSize, configuration: .withSampleAppDials,
                selectedProfileID: "finder", section: .dial, languageMode: mode)
            try capture(SettingsCanvasPreview(state: state), name: "finder-dial-" + mode.rawValue,
                size: SpiraWorkspaceMetrics.minimumContentSize, directory: directory)
        }
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--localization-only") {
        for mode in AppLanguageMode.allCases where mode != .automatic {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            for kind in [ConfigurationEditingKind.templateLocked, .editableCopy, .manual] {
                let sourceState = MainActor.assumeIsolated {
                    var state = SettingsCanvasFixtures.sourceExplanationState(kind, language: mode)
                    state.size = SpiraWorkspaceMetrics.minimumContentSize
                    return state
                }
                try capture(SettingsCanvasPreview(state: sourceState), name: "configuration-source-" + kind.rawValue + "-" + mode.rawValue,
                    size: SpiraWorkspaceMetrics.minimumContentSize, directory: directory)
            }
            let state = MainActor.assumeIsolated {
                var state = GeneralSettingsCanvasState()
                state.languageMode = mode
                return state
            }
            try capture(GeneralSettingsCanvasPreview(state: .constant(state)),
                name: "localization-settings-" + mode.rawValue, size: CGSize(width: 460, height: 1100), directory: directory)
            try capture(OnboardingCanvasPreview(step: .permissions),
                name: "localization-permissions-" + mode.rawValue,
                size: SpiraWorkspaceMetrics.minimumContentSize, directory: directory)
            try capture(VStack(alignment: .leading, spacing: 20) {
                SpiraSettingsSelectRow(title: L10n.Settings.language, systemImage: "globe",
                    options: AppLanguageMode.allCases, selected: .traditionalChinese, optionTitle: { $0.title }, choose: { _ in })
                SpiraSettingsRow(L10n.Onboarding.permissions, subtitle: L10n.Onboarding.permissionMissingHelp,
                    systemImage: "lock.shield") { EmptyView() }
                SpiraSettingsRow(L10n.Settings.cliTools, subtitle: L10n.Settings.cliTerminalHelp,
                    systemImage: "terminal") { EmptyView() }
                Text(L10n.Settings.nativeWindowFocusHelp).font(.callout).fixedSize(horizontal: false, vertical: true)
            }.padding(20), name: "localization-long-copy-" + mode.rawValue,
                size: CGSize(width: 340, height: 660), directory: directory)
        }
        print("Captured eight-language Settings, permissions and narrow long-copy rows: \(directory.path)")
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--language-settings-only") {
        for mode in AppLanguageMode.allCases where mode != .automatic {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            let state = MainActor.assumeIsolated {
                var state = GeneralSettingsCanvasState()
                state.languageMode = mode
                return state
            }
            try capture(GeneralSettingsCanvasPreview(state: .constant(state)),
                name: "settings-" + mode.rawValue, size: CGSize(width: 680, height: 1000), directory: directory)
        }
        print("Captured eight language settings forms: \(directory.path)")
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--continuous-only") {
        let configuration = SpiraConfiguration.demo
        var binding = configuration.defaultProfile.gestureBindings.first { $0.id == "bottom" }!
        let definition = AppPackageResources.initialGestures.first { $0.reference.gestureID == "volume" }!
        binding = try GestureSourceEdits(configuration: configuration, profileID: AppProfile.defaultID,
            gestures: configuration.defaultProfile.gestureBindings, definitions: [definition]).applyGesture(definition.reference, to: binding)!.defaultProfile.gestureBindings.first { $0.id == binding.id }!
        try capture(GestureEditorView(read: { binding }, onUpdate: { _ in false }, actions: configuration.actions, selectedStage: .constant(nil), commands: .preview),
                    name: "volume-detail", size: CGSize(width: 520, height: 860), directory: directory)
        try capture(ContinuousControlSettingsView(tuning: .constant(ContinuousResponsePreset.slow.applying(to: .init(), isVolume: true)), calibration: .volume)
            .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading),
            name: "slow-response", size: CGSize(width: 410, height: 560), directory: directory)
        print("Captured inert continuous controls: \(directory.path)")
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--raycast-only") {
        let link = "raycast://extensions/example/tools/run?opaque=preserved"
        var slot = (try GestureSourceAdapter.definitions(from: AppPackageResources.raycast, locale: LocalizationContext.locale.identifier))[0].actionSlots[1]
        slot.id = "raycast-preview"
        let action = SpiraAction(id: slot.id, name: String(localized: L10n.Settings.newRaycast), icon: "bolt.fill",
            configuration: .needsLocalSetup(.raycastCommand), isEnabled: false, templateSlot: slot)
        try capture(ActionEditorView(macOSShortcuts: MacOSShortcutCanvasFixture.catalog, action: action, applications: .unavailable,
            onChange: { _ in true }, onClose: {}), name: "raycast-unbound", size: CGSize(width: 600, height: 820), directory: directory)
        let connected = SpiraAction(name: String(localized: L10n.Settings.newRaycast), icon: "bolt.fill", configuration: .raycastCommand(link))
        try capture(ActionEditorView(macOSShortcuts: MacOSShortcutCanvasFixture.catalog, action: connected, applications: .unavailable,
            onChange: { _ in true }, onClose: {}), name: "raycast-connected", size: CGSize(width: 600, height: 820), directory: directory)
        try capture(RaycastActionEditor(link: .constant(link), needsLocalSetup: false, transport: .unavailable,
            onUseSuggestedName: { _ in }, advancedExpanded: true).padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading),
            name: "raycast-options", size: CGSize(width: 600, height: 760), directory: directory)
        print("Captured inert Raycast editors: \(directory.path)")
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--profile-identity-only") {
        let profiles = SpiraConfiguration.demo.profiles + [AppProfile(id: "missing-app",
            bundleIdentifier: "com.example.uninstalled.application",
            isEnabled: true)]
        let names = SettingsAppIconCanvasFixture.source
        try capture(AppProfileSidebar(profiles: profiles, selection: .constant(""), onAdd: {}, onRemove: {})
            .environment(\.settingsAppIcons, names), name: "profile-identity", size: CGSize(width: 300, height: 600), directory: directory)
        print("Captured profile identity UI: \(directory.path)")
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--windows-only") {
        for mode in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            for scenario in [GestureDetailPreviewScenario.windowSplit, .windowQuarters, .windowCenterSizes, .windowCenterPosition, .windowFocus, .windowVerticalSplit] {
                let model = gestureCaptureFixture(scenario)
                try capture(GestureEditorView(read: { model.selectedGesture! }, onUpdate: { _ in false }, actions: model.configuration.actions,
                    selectedStage: .constant(nil), embedded: true, definitions: model.templateDefinitions, commands: .preview), name: scenario.rawValue + "-" + mode.rawValue,
                    size: CGSize(width: 360, height: 1250), directory: directory)
                if scenario == .windowSplit {
                    for custom in [false, true] {
                        let triggerModel = gestureCaptureFixture(scenario, custom: custom)
                        let selected = triggerModel.selectedGesture!
                        try capture(GestureEditorView(read: { selected }, onUpdate: { _ in false }, actions: triggerModel.configuration.actions,
                            selectedStage: .constant(nil), embedded: true, definitions: triggerModel.templateDefinitions, commands: .preview)
                            .previewNavigationPath([.triggerSettings]),
                            name: "centered-trigger-" + (custom ? "custom-" : "default-") + mode.rawValue,
                            size: CGSize(width: 360, height: 900), directory: directory)
                    }
                }
                if scenario == .windowCenterPosition || scenario == .windowFocus {
                    try MainActor.assumeIsolated {
                        let binding = model.selectedGesture!
                        let layout = GestureStageLayout(binding: binding)
                        let state = GestureFeedbackState()
                        state.track = .init(axis: binding.axis, region: binding.startRegion, action: nil,
                            position: layout.origin, selectedStage: 0, stages: layout.stages.map { stage in
                                .init(id: stage.signedIndex,
                                    position: layout.origin + (stage.signedIndex < 0 ? -1 : 1) * (stage.near + stage.far) / 2,
                                    action: model.configuration.actions.first { $0.id == stage.actionID })
                            }, neutralPosition: layout.origin)
                        var simulation = TrackFeedbackSimulationSession(binding: binding.resolvedSnapshot!, actions: model.configuration.actions)
                        GestureFeedbackFixture.drag(state, displacement: scenario == .windowFocus ? 0.4 : 0.2, session: &simulation)
                        try capture(GestureFeedbackView(state: state, backdropContext: .systemMaterial)
                            .frame(width: state.viewportSize.width, height: state.viewportSize.height)
                            .background { GesturePreviewBackdrop() }, name: (scenario == .windowFocus ? "window-fullscreen-hud-" : "window-center-hud-") + mode.rawValue,
                            size: state.viewportSize, directory: directory)
                    }
                }
            }
            try capture(ActionEditorView(macOSShortcuts: MacOSShortcutCanvasFixture.catalog, action: .init(name: String(localized: L10n.Settings.customizeWindowLayout), icon: "macwindow",
                configuration: .windowLayout(.init(width: 0.8, height: 0.85, horizontal: .center, margin: 16))),
                applications: .unavailable, onChange: { _ in true }, onClose: {},
                nativeWindows: .init(permitted: { true })), name: "window-custom-" + mode.rawValue,
                size: CGSize(width: 560, height: 820), directory: directory)
            for permitted in [true, false] {
                try capture(ActionEditorView(macOSShortcuts: MacOSShortcutCanvasFixture.catalog, action: .init(name: "Left Half", icon: "macwindow",
                    configuration: .windowCommand(.leftHalf), builtInName: .leftHalf),
                    applications: .unavailable, onChange: { _ in true }, onClose: {},
                    nativeWindows: .init(permitted: { permitted })),
                    name: "window-editor-" + (permitted ? "ready-" : "permission-") + mode.rawValue,
                    size: CGSize(width: 560, height: 640), directory: directory)
            }
        }
        print("Captured native window editor readiness in three languages: \(directory.path)")
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--trackpad-fit-only") {
        let app = NSApplication.shared
        Task { @MainActor in
            do {
                LocalizationContext.language.languageIdentifier = AppLanguageMode.traditionalChinese.languageIdentifier
                for (sizeName, size) in [("minimum", SpiraWorkspaceMetrics.minimumContentSize),
                    ("default", SpiraWorkspaceMetrics.defaultContentSize), ("large", CGSize(width: 1440, height: 900)),
                    ("tall", CGSize(width: 1024, height: 900))] {
                    for (name, scenario) in [("stage", GestureDetailPreviewScenario.windowSplit), ("continuous", .volumeContinuous)] {
                        var state = scenario.workspaceState()
                        state.languageMode = .traditionalChinese; state.size = size
                        try await captureExecution(SettingsCanvasPreview(state: state, fixedSize: false)
                            .environment(\.trackpadReduceMotionOverride, true), name: "trackpad-fit-" + sizeName + "-" + name,
                            size: size, directory: directory)
                    }
                    var dial = SettingsCanvasFixtures.appDialState(inherited: false, language: .traditionalChinese)
                    dial.size = size
                    try await captureExecution(SettingsCanvasPreview(state: dial, fixedSize: false)
                        .environment(\.trackpadReduceMotionOverride, true), name: "trackpad-fit-" + sizeName + "-dial",
                        size: size, directory: directory)
                }
                print("Captured trackpad fit: \(directory.path)"); finishCaptureEvidence(); exit(0)
            } catch {
                FileHandle.standardError.write(Data("Trackpad fit capture failed: \(error)\n".utf8)); exit(1)
            }
        }
        app.run(); finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--trackpad-labels-only") {
        let app = NSApplication.shared
        Task { @MainActor in
            do {
                LocalizationContext.language.languageIdentifier = AppLanguageMode.traditionalChinese.languageIdentifier
                for (name, scenario) in [("top", GestureDetailPreviewScenario.windowSplit),
                    ("left", .windowVerticalSplit), ("right", .windowSize), ("bottom", .volumeContinuous)] {
                    var state = scenario.workspaceState()
                    state.languageMode = .traditionalChinese
                    state.size = CGSize(width: 1440, height: 900)
                    try await captureExecution(SettingsCanvasPreview(state: state, fixedSize: false)
                        .environment(\.trackpadReduceMotionOverride, true), name: "trackpad-labels-" + name,
                        size: state.size, directory: directory)
                }
                print("Captured trackpad labels: \(directory.path)"); finishCaptureEvidence(); exit(0)
            } catch {
                FileHandle.standardError.write(Data("Trackpad label capture failed: \(error)\n".utf8)); exit(1)
            }
        }
        app.run(); finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--detail-surfaces-only") {
        let app = NSApplication.shared
        Task { @MainActor in
            do {
                LocalizationContext.language.languageIdentifier = AppLanguageMode.traditionalChinese.languageIdentifier
                let fixtures: [(String, SpiraPreviewState)] = [
                    ("dial", SettingsCanvasFixtures.appDialState(inherited: false, language: .traditionalChinese)),
                    ("stage", GestureDetailPreviewScenario.windowSplit.workspaceState()),
                    ("continuous", GestureDetailPreviewScenario.volumeContinuous.workspaceState())
                ]
                let appearance = CommandLine.arguments.contains("--dark") ? "dark" : "light"
                for (name, fixture) in fixtures {
                    var state = fixture
                    state.languageMode = .traditionalChinese
                    state.size = SpiraWorkspaceMetrics.minimumContentSize
                    try await captureExecution(SettingsCanvasPreview(state: state, fixedSize: false),
                        name: "detail-raised-" + name + "-" + appearance,
                        size: state.size, directory: directory)
                }
                print("Captured raised Detail surfaces: \(directory.path)")
                finishCaptureEvidence(); exit(0)
            } catch {
                FileHandle.standardError.write(Data("Detail surface capture failed: \(error)\n".utf8)); exit(1)
            }
        }
        app.run()
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--profile-only") {
        let app = NSApplication.shared
        Task { @MainActor in
            do {
                for language in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
                    LocalizationContext.language.languageIdentifier = language.languageIdentifier
                    for mode in ProfileGestureMode.allCases {
                        var state = SettingsCanvasFixtures.appProfileState(mode, language: language)
                        state.size = SpiraWorkspaceMetrics.minimumContentSize
                        try await captureExecution(SettingsCanvasPreview(state: state, fixedSize: false),
                            name: "profile-" + mode.rawValue + "-" + language.rawValue,
                            size: state.size, directory: directory)
                    }
                    for inherited in [true, false] {
                        var state = SettingsCanvasFixtures.appDialState(inherited: inherited, language: language)
                        state.size = SpiraWorkspaceMetrics.minimumContentSize
                        try await captureExecution(SettingsCanvasPreview(state: state, fixedSize: false),
                            name: "profile-dial-" + (inherited ? "inherit-" : "custom-") + language.rawValue,
                            size: state.size, directory: directory)
                    }
                }
                print("Captured App Profile inheritance in three languages: \(directory.path)")
                finishCaptureEvidence(); exit(0)
            } catch {
                FileHandle.standardError.write(Data("Profile capture failed: \(error)\n".utf8)); exit(1)
            }
        }
        app.run()
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--shortcut-only") {
        for mode in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            let action = (try GestureSourceAdapter.definitions(from: AppPackageResources.shortcuts, locale: LocalizationContext.locale.identifier))[0].actions[0]
            try capture(ActionEditorView(macOSShortcuts: MacOSShortcutCanvasFixture.catalog, action: action, applications: .unavailable, onChange: { _ in true }, onClose: {},
                shortcutTesting: .init(targetName: "Safari", test: { _ in .sent })),
                name: "shortcut-editor-" + mode.rawValue, size: CGSize(width: 560, height: 720), directory: directory)
            let model = gestureCaptureFixture(.windowSplit)
            let initial = model.configuration, selected = model.selectedGesture!
            let edits = GestureSourceEdits(configuration: initial, profileID: initial.defaultProfile.id,
                gestures: initial.effectiveGestures(for: initial.defaultProfile), definitions: model.templateDefinitions)
            let configured = try edits.applyGesture((try GestureSourceAdapter.definitions(from: AppPackageResources.shortcuts, locale: LocalizationContext.locale.identifier))[0].reference, to: selected)!
            let binding = configured.defaultProfile.gestureBindings.first { $0.id == selected.id }!
            try capture(GestureEditorView(read: { binding }, onUpdate: { _ in false }, actions: configured.actions,
                selectedStage: .constant(nil), embedded: true, commands: .preview), name: "shortcut-stage-" + mode.rawValue,
                size: CGSize(width: 360, height: 900), directory: directory)
        }
        print("Captured shortcut editor and Stage in three languages: \(directory.path)")
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--gesture-custom-only") {
        let pages: [(String, GestureDetailPreviewScenario, [GestureEditorView.DetailRoute])] = [
            ("window-stages", .windowSplit, []), ("volume-continuous", .volumeContinuous, []),
            ("shuttle", .resolveShuttle, []),
            ("trigger-feedback", .volumeContinuous, [.triggerSettings]), ("value-range", .volumeContinuous, [.valueSettings])
        ]
        for mode in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            for (name, scenario, path) in pages {
                let model = gestureCaptureFixture(scenario, custom: true)
                try capture(GestureEditorView(read: { model.selectedGesture! }, onUpdate: { _ in false }, actions: model.configuration.actions,
                    selectedStage: .constant(nil), embedded: true, commands: .preview).previewNavigationPath(path),
                    name: name + "-custom-" + mode.rawValue, size: CGSize(width: 360, height: 900), directory: directory)
            }
        }
        print("Captured custom gesture controls and destinations in three languages: \(directory.path)")
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--gesture-navigation-only") {
        let pages: [(String, [GestureEditorView.DetailRoute])] = [
            ("overview", []), ("template-categories", [.operationSettings]),
            ("template-volume", [.operationSettings]),
            ("value-settings", [.valueSettings]), ("trigger-feedback", [.triggerSettings])
        ]
        for mode in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            let model = gestureCaptureFixture(.volumeContinuous)
            for (name, path) in pages {
                try capture(GestureEditorView(read: { model.selectedGesture! }, onUpdate: { _ in false }, actions: model.configuration.actions,
                    selectedStage: .constant(nil), embedded: true, commands: .preview).previewNavigationPath(path),
                    name: name + "-" + mode.rawValue, size: CGSize(width: 360, height: 800), directory: directory)
            }
        }
        print("Captured gesture navigation destinations in three languages: \(directory.path)")
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--gesture-flow-only") {
        for mode in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            for (scenario, custom) in [(GestureDetailPreviewScenario.windowSplit, false), (.windowSplit, true),
                                       (.volumeContinuous, false), (.volumeContinuous, true), (.resolveShuttle, false), (.resolveShuttle, true)] {
                let model = gestureCaptureFixture(scenario, custom: custom)
                try capture(GestureEditorView(read: { model.selectedGesture! }, onUpdate: { _ in false }, actions: model.configuration.actions,
                    selectedStage: .constant(nil), embedded: true, commands: .preview),
                    name: scenario.rawValue + (custom ? "-custom-" : "-template-") + mode.rawValue,
                    size: CGSize(width: 360, height: 1050), directory: directory)
            }
        }
        print("Captured shared gesture source/execution flow in three languages: \(directory.path)")
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--detail-flow-only") {
        for mode in [AppLanguageMode.english, .simplifiedChinese, .traditionalChinese] {
            LocalizationContext.language.languageIdentifier = mode.languageIdentifier
            let quiet = ExtensionValueMapping(minimum: 0.1, maximum: 0.4)
            let quietPolicy = ExtensionValueMappingPolicy(editableFields: [.range],
                constraints: .init(minimum: 0.1, maximum: 0.6))
            try capture(ValueMappingSettingsView(mapping: quiet, policy: quietPolicy, apply: { _ in true },
                presets: [.init(id: "quiet", title: ["en": "Quiet", "zh-Hans": "安静", "zh-Hant": "安靜"], valueMapping: quiet)]),
                name: "value-preferences-constrained-" + mode.rawValue,
                size: CGSize(width: 360, height: 450), directory: directory)
            try capture(ValueMappingSettingsView(mapping: quiet, policy: .init(editableFields: []), apply: { _ in false }),
                name: "value-preferences-locked-" + mode.rawValue,
                size: CGSize(width: 360, height: 450), directory: directory)
            for scenario in GestureDetailPreviewScenario.allCases {
                for custom in [false, true] {
                    let model = gestureCaptureFixture(scenario, custom: custom)
                    let fixture = model.selectedGesture!
                    try capture(GestureEditorView(read: { fixture }, onUpdate: { _ in false }, actions: model.configuration.actions,
                        selectedStage: .constant(fixture.usesStageLayout ? .init(index: 0, negative: custom) : nil), embedded: true, commands: .preview),
                        name: scenario.rawValue + (custom ? "-custom-" : "-template-") + mode.rawValue,
                        size: CGSize(width: 360, height: 1250), directory: directory)
                }
            }
        }
        print("Captured Detail flow in three languages: \(directory.path)")
        finishCaptureEvidence(); exit(0)
    }
    if CommandLine.arguments.contains("--detail-content-only") {
        if CommandLine.arguments.contains("--single") {
            LocalizationContext.language.languageIdentifier = AppLanguageMode.traditionalChinese.languageIdentifier
            let model = gestureCaptureFixture(.windowSplit)
            let binding = model.selectedGesture!
            guard binding.stageCount > 1 else { throw CocoaError(.coderInvalidValue) }
            try capture(GestureEditorView(read: { binding }, onUpdate: { _ in false }, actions: model.configuration.actions,
                selectedStage: .constant(.init(index: 1, negative: false)), embedded: true, definitions: model.templateDefinitions, commands: .preview)
                .environment(\.settingsSurfaceHierarchy, .raisedDetail),
                name: "gesture-detail", size: CGSize(width: 380, height: 800), directory: directory)
            finishCaptureEvidence(); exit(0)
        }
        let configuration = SpiraConfiguration.demo
        let binding = configuration.defaultProfile.gestureBindings[0]
        try capture(GestureEditorView(read: { binding }, onUpdate: { _ in false }, actions: configuration.actions,
            selectedStage: .constant(nil), embedded: true, commands: .preview), name: "detail-template", size: CGSize(width: 340, height: 800), directory: directory)
        var custom = binding
        custom.editingPolicy = .unrestricted; custom.slotBindings = nil
        try capture(GestureEditorView(read: { custom }, onUpdate: { _ in false }, actions: configuration.actions,
            selectedStage: .constant(nil), embedded: true, commands: .preview), name: "detail-custom", size: CGSize(width: 340, height: 800), directory: directory)
        var disabled = binding; disabled.isEnabled = false
        try capture(GestureEditorView(read: { disabled }, onUpdate: { _ in false }, actions: configuration.actions,
            selectedStage: .constant(nil), embedded: true, commands: .preview), name: "detail-disabled", size: CGSize(width: 340, height: 500), directory: directory)
        try capture(ContentLibraryView(definitions: AppPackageResources.initialGestures, selection: .constant(nil)), name: "content-library", size: CGSize(width: 600, height: 800), directory: directory)
        print("Captured detail and library UI: \(directory.path)")
        finishCaptureEvidence(); exit(0)
    }
    NSApp.setActivationPolicy(.accessory)
    Task { @MainActor in
        do {
            let captureAll = CommandLine.arguments.contains("--all")
            let sections: [SettingsFeatureModel.Section] = captureAll ? [.settings, .library, .gestures, .dial] : [.settings]
            for section in sections {
                var state = SpiraPreviewState()
                state.section = section
                state.size = SpiraWorkspaceMetrics.minimumContentSize
                try await captureExecution(SettingsCanvasPreview(state: state), name: section.rawValue, size: state.size, directory: directory, waitForSurface: section == .gestures || section == .dial)
            }
            let settingsReview = SpiraPreviewState(size: CGSize(width: 1024, height: 1600), section: .settings)
            try await captureExecution(SettingsCanvasPreview(state: settingsReview), name: "general-settings-full",
                size: settingsReview.size, directory: directory, waitForSurface: false)
            if captureAll {
                let configuration = SpiraConfiguration.demo
                try await captureExecution(ActionEditorView(macOSShortcuts: MacOSShortcutCanvasFixture.catalog, action: configuration.actions[0], applications: .unavailable,
                    onChange: { _ in true }, onClose: {}), name: "action-editor", size: CGSize(width: 560, height: 470), directory: directory, waitForSurface: false)
                try await captureExecution(GestureEditorView(read: { configuration.defaultProfile.gestureBindings[3] }, onUpdate: { _ in false }, actions: configuration.actions, selectedStage: .constant(nil), commands: .preview),
                    name: "continuous-gesture", size: CGSize(width: 480, height: 650), directory: directory, waitForSurface: false)
                var empty = SpiraPreviewState()
                empty.configuration = .init(profiles: [.init(id: AppProfile.defaultID, bundleIdentifier: nil,
                    dialOverride: .custom(.init(actionIDs: [])), isEnabled: true)])
                empty.section = .library
                empty.size = SpiraWorkspaceMetrics.minimumContentSize
                try await captureExecution(SettingsCanvasPreview(state: empty), name: "empty-library", size: empty.size, directory: directory, waitForSurface: false)
                empty.section = .dial
                try await captureExecution(SettingsCanvasPreview(state: empty), name: "empty-dial", size: empty.size, directory: directory)
                var disabled = SpiraPreviewState()
                disabled.configuration.profiles[0].setDialEnabled(false)
                disabled.section = .dial
                disabled.size = SpiraWorkspaceMetrics.minimumContentSize
                try await captureExecution(SettingsCanvasPreview(state: disabled), name: "disabled-dial", size: disabled.size, directory: directory)
            }
            print("Captured \(captureAll ? 11 : 2) inert views in \(LocalizationContext.locale.identifier): \(directory.path)")
        } catch {
            print("Capture failed: \(error)")
            exit(1)
        }
        finishCaptureEvidence(); exit(0)
    }
    NSApp.run()
    finishCaptureEvidence(); exit(0)
}

// UI-only host: identical presentation and memory fixtures to Xcode Canvas.
guard CommandLine.arguments.contains("--open") else {
    print("Choose --open or --capture-dir DIRECTORY [--all]. Use Xcode Canvas for everyday UI work.")
    finishCaptureEvidence(); exit(0)
}
let app = NSApplication.shared
private let previewDelegate = SettingsPreviewApplicationDelegate()
app.delegate = previewDelegate
app.setActivationPolicy(.regular)
var reviewState = SpiraPreviewState()
if CommandLine.arguments.contains("--minimum") { reviewState.size = SpiraWorkspaceMetrics.minimumContentSize }
if CommandLine.arguments.contains("--wide") { reviewState.size = CGSize(width: 1440, height: 900) }
if CommandLine.arguments.contains("--empty-dial") {
    reviewState.configuration.profiles[0].storeDial(.init(actionIDs: []))
    reviewState.section = .dial
}
if CommandLine.arguments.contains("--disabled-dial") {
    reviewState.configuration.profiles[0].setDialEnabled(false)
    reviewState.section = .dial
}
var resourceBundle = Bundle.main
if CommandLine.arguments.contains("--missing-model") {
    let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("SpiraPreviewMissingModel.bundle")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    resourceBundle = Bundle(path: url.path)!
}
let reviewScheme: ColorScheme? = CommandLine.arguments.contains("--light") ? .light : (CommandLine.arguments.contains("--dark") ? .dark : nil)
let dialComparison = CommandLine.arguments.contains("--dial-rendering-comparison")
let onboardingReview = CommandLine.arguments.contains("--onboarding-only")
let reviewSize = onboardingReview ? OnboardingVisualReview.size : CommandLine.arguments.contains("--two-tab-only") ? CGSize(width: 1120, height: 780) : (dialComparison ? TrackpadDialRenderingComparison.size : reviewState.size)
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: reviewSize.width, height: reviewSize.height),
                      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
window.title = String(localized: L10n.System.settingsPreview)
window.contentMinSize = onboardingReview ? OnboardingVisualReview.size : dialComparison ? TrackpadDialRenderingComparison.size : SpiraWorkspaceMetrics.minimumContentSize
if onboardingReview {
    window.contentView = NSHostingView(rootView: OnboardingVisualReview()
        .preferredColorScheme(reviewScheme)
        .environment(\.onboardingReduceMotionOverride, CommandLine.arguments.contains("--reduce-motion")))
} else if CommandLine.arguments.contains("--two-tab-only") {
    window.contentView = MainActor.assumeIsolated {
        NSHostingView(rootView: TwoTabSettingsCanvas().preferredColorScheme(reviewScheme).environment(\.trackpadPreviewRendering, true))
    }
} else if dialComparison {
    window.contentView = NSHostingView(rootView: TrackpadDialRenderingComparison().preferredColorScheme(reviewScheme).environment(\.trackpadPreviewRendering, true))
} else {
window.contentView = NSHostingView(rootView: SettingsCanvasPreview(state: reviewState, fixedSize: false)
    .environment(\.trackpadResourceBundle, resourceBundle)
    .environment(\.trackpadReduceMotionOverride, CommandLine.arguments.contains("--reduce-motion") ? true : nil)
    .preferredColorScheme(reviewScheme))
}
window.center()
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
withExtendedLifetime(previewDelegate) { app.run() }

#endif
