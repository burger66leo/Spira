#if DEBUG
import Observation
import SwiftUI
import SpiraExtensionKit

/// Inert UI state. No permission queries, timers, private APIs, or hardware services.
@Observable
final class SettingsCanvasAccess: SettingsAccessProviding {
    let inputMonitoring: Bool
    let accessibility: Bool
    let eventTapRunning: Bool
    let touchInputRunning: Bool

    init(inputMonitoring: Bool = true, accessibility: Bool = true,
         eventTapRunning: Bool = false, touchInputRunning: Bool = false) {
        self.inputMonitoring = inputMonitoring
        self.accessibility = accessibility
        self.eventTapRunning = eventTapRunning
        self.touchInputRunning = touchInputRunning
    }
    func refresh() {}
    func requestInputMonitoring() {}
    func requestAccessibility() {}
}

enum CustomIconCanvasFixture {
    static let image = try! ExtensionSVGIcon(source: #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M2 4H11V20H2Z M13 4H22V20H13Z"/></svg>"#)
}

#Preview("Authored icon resources · shared settings tiles") {
    VStack(alignment: .leading, spacing: 16) {
        ForEach([CGFloat(24), 32, 40], id: \.self) { size in
            HStack(spacing: 16) {
                SpiraSettingsIcon(icon: .systemSymbol("macwindow"), size: size)
                SpiraSettingsIcon(icon: .svg(CustomIconCanvasFixture.image), size: size)
                SpiraSettingsIcon(icon: .svg(CustomIconCanvasFixture.image), size: size)
                SpiraSettingsIcon(icon: .systemSymbol("unavailable.preview.symbol"), size: size)
            }
        }
    }.padding(20).background(SpiraColors.canvas)
}

/// Fixed 64-pixel App icon snapshots for Canvas and standalone captures.
/// Embedded data keeps previews independent of installed applications and live services.
enum SettingsAppIconCanvasFixture {
    static let source = SettingsAppIcons(
        name: { ["com.apple.Safari": "Safari", "com.apple.finder": "Finder", "com.apple.iCal": "Calendar", "com.blackmagic-design.DaVinciResolve": "DaVinci Resolve", "com.openai.codex": "Codex"][$0] },
        resolve: { images[$0] })
    private static let images: [String: Image] = [
        "com.apple.Safari": image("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"),
        "com.apple.finder": image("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"),
    ]
    private static func image(_ encoded: String) -> Image {
        guard let data = Data(base64Encoded: encoded), let image = NSImage(data: data) else {
            preconditionFailure("Invalid preview App icon snapshot")
        }
        return Image(nsImage: image)
    }
}

enum SettingsCanvasFixtures {
    static var profile: AppProfile { SpiraConfiguration.demo.defaultProfile }
    static func appDialState(inherited: Bool, language: AppLanguageMode = .automatic) -> SpiraPreviewState {
        var configuration = SpiraConfiguration.withSampleAppDials
        if inherited { configuration.profiles[1].storeDial(nil) }
        return SpiraPreviewState(configuration: configuration, selectedProfileID: "safari",
            section: .dial, languageMode: language)
    }
    static func sourceExplanationState(_ kind: ConfigurationEditingKind, language: AppLanguageMode) -> SpiraPreviewState {
        var state = appProfileState(.custom, language: language)
        if kind != .templateLocked {
            let configuration = state.configuration
            let binding = configuration.effectiveGestures(for: configuration.profiles[1]).first { $0.startRegion == .top }!
            let edits = GestureSourceEdits(configuration: configuration, profileID: "safari",
                gestures: configuration.effectiveGestures(for: configuration.profiles[1]), definitions: AppPackageResources.initialGestures)
            state.configuration = try! edits.convertToCustom(binding)!
            if kind == .manual {
                let custom = state.configuration.effectiveGestures(for: state.configuration.profiles[1]).first { $0.startRegion == .top }!
                state.configuration = try! GestureConfigurationCommand.structure(profileID: "safari", edge: .top, value: custom.interaction).applying(to: state.configuration)
            }
        }
        return state
    }
    static func appProfileState(_ mode: ProfileGestureMode, language: AppLanguageMode = .automatic) -> SpiraPreviewState {
        var configuration = GestureDetailPreviewScenario.windowSplit.workspaceState().configuration
        configuration.profiles.append(.init(id: "safari", bundleIdentifier: "com.apple.Safari", isEnabled: true))
        let command: GestureConfigurationCommand
        switch mode {
        case .inherit: command = .inherit(profileID: "safari", edge: .top)
        case .custom: command = .enable(profileID: "safari", edge: .top)
        case .disabled: command = .disable(profileID: "safari", edge: .top)
        }
        configuration = try! command.applying(to: configuration)
        return SpiraPreviewState(configuration: configuration, selectedProfileID: "safari",
            selectedGestureID: "top", languageMode: language)
    }
}

/// Explicit, shared feature fixtures for the Detail component and full workspace.
/// Apply the actual template before conversion so custom previews keep their provider.
enum GestureDetailPreviewScenario: String, CaseIterable {
    case volumeContinuous, resolveShuttle
    case windowSplit, windowVerticalSplit, windowSize, windowQuarters, windowCenterSizes, windowCenterPosition, windowFocus

    var edge: GestureStartRegion {
        switch self {
        case .resolveShuttle: .top
        case .volumeContinuous: .bottom
        case .windowVerticalSplit, .windowCenterPosition, .windowFocus: .left
        case .windowSize: .right
        case .windowSplit, .windowQuarters, .windowCenterSizes: .top
        }
    }
    private var availableDefinitions: [GestureSourceDefinition] {
        AppPackageResources.initialGestures + (self == .resolveShuttle ? (try! GestureSourceAdapter.definitions(from: AppPackageResources.resolve, locale: LocalizationContext.locale.identifier)) : [])
    }
    private var reference: GestureSourceReference {
        let provider: String
        let template: String
        switch self {
        case .resolveShuttle: (provider, template) = ("app.spira.resolve", "shuttle")
        case .volumeContinuous: (provider, template) = ("app.spira.values", "volume")
        case .windowSplit: (provider, template) = ("app.spira.windows", "split")
        case .windowVerticalSplit: (provider, template) = ("app.spira.windows", "verticalSplit")
        case .windowSize: (provider, template) = ("app.spira.windows", "size")
        case .windowQuarters: (provider, template) = ("app.spira.windows", "quarters")
        case .windowCenterSizes: (provider, template) = ("app.spira.windows", "centerSizes")
        case .windowCenterPosition: (provider, template) = ("app.spira.windows", "centerPosition")
        case .windowFocus: (provider, template) = ("app.spira.windows", "focus")
        }
        guard let current = availableDefinitions.first(where: {
            $0.reference.source.packageID == provider && $0.reference.gestureID == template
        }) else { preconditionFailure("Preview template is missing from the bundled catalog") }
        return current.reference
    }
    private var profileID: String { self == .resolveShuttle ? "preview.resolve" : AppProfile.defaultID }
    private func configuration(custom: Bool, enabled: Bool) -> SpiraConfiguration {
        var configuration = SpiraConfiguration.demo
        if self == .resolveShuttle {
            configuration.sourceEntries.append(.init(package: AppPackageResources.resolve, acquisition: .appResource))
            configuration.profiles.append(.init(id: profileID, bundleIdentifier: "com.blackmagic-design.DaVinciResolve", isEnabled: true))
        }
        let catalog: (SpiraConfiguration) throws -> NativeContentCatalog = {
            try .init(configuration: $0, sources: .app, locale: LocalizationContext.locale.identifier, hostVersion: AuthoringCompatibility.minimumHostVersion)
        }
        var operations: [GestureConfigurationCommand] = [.applyGesture(reference: reference, destination: .init(profile: configuration.profiles.first { $0.id == profileID }!), placement: .edge(edge))]
        if custom { operations.append(.customize(profileID: profileID, edge: edge)) }
        configuration = try! ConfigurationPlanner.prepare(operations, in: configuration, catalog: catalog).candidate
        let index = configuration.profiles.firstIndex { $0.id == profileID }!
        var binding = configuration.profiles[index].gestureBindings.first { $0.startRegion == edge }!
        if custom { binding.triggerSize = .init(depth: 0.1, length: 0.4) }
        binding.isEnabled = enabled
        configuration.profiles[index].storeGesture(binding)
        try! ConfigurationValidator.validate(configuration)
        return configuration
    }
    @MainActor func makeModel(custom: Bool = false, enabled: Bool = true) -> SettingsFeatureModel {
        let memory = SpiraPreviewMemory(configuration(custom: custom, enabled: enabled))
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        Task { await model.requestNavigation(.profile(profileID)); await model.requestNavigation(.gesture(edge.rawValue)) }
        return model
    }
    func workspaceState(custom: Bool = false) -> SpiraPreviewState {
        SpiraPreviewState(configuration: configuration(custom: custom, enabled: true), selectedProfileID: profileID, selectedGestureID: edge.rawValue)
    }

}

/// Canvas composes the actual presentation modules with memory-only state.
/// It deliberately does not instantiate the live SettingsView wrapper, ConfigurationStore,
/// UserDefaults, AppStorage, action executors, import/export services, or platform adapters.
struct SettingsCanvasPreview: View {
    private let size: CGSize
    private let fixedSize: Bool
    @State private var readiness: ReadinessMirror
    @State private var model: SettingsFeatureModel
    @State private var settings = GeneralSettingsCanvasState()
    @State private var dialPreferences = DialPreferencesCanvasState()

    init(state: SpiraPreviewState = SpiraPreviewState(), fixedSize: Bool = true, handedness: DialHandedness = .right) {
        var dialState = DialPreferencesCanvasState()
        dialState.handedness = handedness.rawValue
        _dialPreferences = State(initialValue: dialState)
        let readiness = ReadinessMirror(dependencies: .init(), send: { _ in })
        readiness.receivePresentation(.init(route: "workspace", recoveryPresented: false,
            status: state.readinessStatus, kind: .firstRun, step: .verification, touchConfirmed: false))
        _readiness = State(initialValue: readiness)
        size = state.size
        self.fixedSize = fixedSize
        var settingsState = GeneralSettingsCanvasState(runtimeStatus: state.readinessStatus)
        settingsState.languageMode = state.languageMode
        _settings = State(initialValue: settingsState)
        let memory = SpiraPreviewMemory(state.configuration)
        let feature = SettingsFeatureModel(dependencies: memory.dependencies)
        Task {
            await feature.requestNavigation(.profile(state.selectedProfileID))
            await feature.requestNavigation(.page(state.section))
            if state.section == .dial { await feature.requestNavigation(.mode(.dial)) }
            else if let id = state.selectedGestureID { await feature.requestNavigation(.gesture(id)) }
        }
        _model = State(initialValue: feature)
    }

    var body: some View {
        SpiraEntryView(readiness: readiness) {
            SettingsPresentationView(model: model) {
                GeneralSettingsCanvasPreview(state: $settings)
            }
        }
        .preferredColorScheme(settings.appearanceMode.colorScheme)
        .environment(\.locale, settings.languageMode.locale)
        .environment(\.trackpadDisplayOptions, .init(showContacts: settings.showFingerTouches))
        .environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source)
        .environment(\.trackpadPreviewRendering, true)
        .environment(\.dialPreferences, DialPreferences(
            handedness: $dialPreferences.handedness,
            rotationSensitivity: $dialPreferences.rotationSensitivity, freezePointer: $dialPreferences.freezePointer,
            ringAppearance: $dialPreferences.ringAppearance, backgroundBlurRadius: $dialPreferences.backgroundBlurRadius))
        .frame(width: fixedSize ? size.width : nil, height: fixedSize ? size.height : nil)
    }
}

/// Value state lives with its preview owner, so switching pages preserves edits.
@MainActor struct GeneralSettingsCanvasState {
    let access: SettingsCanvasAccess
    var showsMenuBar: Bool
    var showsDock: Bool
    var languageMode = AppLanguageMode.automatic
    var appearanceMode = AppAppearanceMode.automatic
    var threeFingerDragRelease = AppPreference.threeFingerDragRelease.defaultBool
    var showFingerTouches = AppPreference.showFingerTouches.defaultBool
    var loginItemStatus: SettingsLoginItemStatus

    init(permissionsGranted: Bool = true, servicesRunning: Bool = false,
         showsMenuBar: Bool = AppPreference.showMenuBar.defaultBool, showsDock: Bool = AppPreference.showDock.defaultBool,
         runtimeStatus: AppReadinessSnapshot? = nil, loginItemStatus: SettingsLoginItemStatus = .disabled) {
        self.showsMenuBar = showsMenuBar
        self.showsDock = showsDock
        self.loginItemStatus = loginItemStatus
        access = SettingsCanvasAccess(inputMonitoring: runtimeStatus?.inputMonitoring ?? permissionsGranted,
            accessibility: runtimeStatus?.accessibility ?? permissionsGranted,
            eventTapRunning: runtimeStatus?.eventTapRunning ?? servicesRunning,
            touchInputRunning: runtimeStatus?.deviceConnected ?? servicesRunning)
    }
}

@MainActor struct DialPreferencesCanvasState {
    var handedness = AppPreference.dialHandedness.defaultText
    var rotationSensitivity = AppPreference.rotationSensitivity.defaultNumber
    var freezePointer = AppPreference.freezePointer.defaultBool
    var ringAppearance = AppPreference.ringAppearance.defaultText
    var backgroundBlurRadius = AppPreference.backgroundBlur.defaultNumber
}

struct GeneralSettingsCanvasPreview: View {
    @Binding var state: GeneralSettingsCanvasState
    var body: some View {
        GeneralSettingsPresentation(permissions: state.access, allowsAccessRequests: false,
            updateVersion: "0.1.0 (2)",
            loginItemStatus: state.loginItemStatus,
            changeLoginItem: { command in
                if case .setEnabled(let enabled) = command { state.loginItemStatus = enabled ? .enabled : .disabled }
            },
            threeFingerDragRelease: $state.threeFingerDragRelease,
            showsMenuBar: $state.showsMenuBar, showsDock: $state.showsDock,
            appearanceMode: $state.appearanceMode, languageMode: $state.languageMode, showFingerTouches: $state.showFingerTouches)
            .preferredColorScheme(state.appearanceMode.colorScheme)
            .environment(\.locale, state.languageMode.locale)
            .onChange(of: state.languageMode) {
                LocalizationContext.language.languageIdentifier = state.languageMode.languageIdentifier
            }
            .foregroundStyle(SpiraColors.contentPrimary)
            .tint(SpiraColors.accentContent)
            .background(SpiraColors.canvas)
    }
}
#Preview("Configuration recovery") {
    let memory = SpiraPreviewMemory(.demo)
    var dependencies = memory.dependencies
    dependencies.loadError = { String(localized: L10n.System.configurationChangedOnDisk) }
    return SettingsPresentationView(model: SettingsFeatureModel(dependencies: dependencies)) { EmptyView() }
        .frame(width: 1024, height: 700)
}

#endif

#if DEBUG
extension GestureEditorCommands {
    /// Explicit inert operations for image-only fixtures; production callers must supply real commands.
    static var preview: Self {
        .init(onSourceChange: { _ in false },
            onEditAction: { _ in }, onBindSlot: { _, _ in false }, onComposeAction: { _, _ in },
            onComposeTap: { _ in }, onProfileMode: { _ in })
    }
}
#endif

#if DEBUG
/// Authored package previews use the same inert settings fixtures as other pages.
enum SettingsAuthorCanvasFixtures {
    @MainActor static func packageUpdates() -> SettingsFeatureModel {
        var configuration = SpiraConfiguration.demo
        let versions = [(AppPackageResources.windows, "1.4.5"), (AppPackageResources.values, "4.0.5"), (AppPackageResources.codex, "1.0.2")]
        for (package, version) in versions {
            var installed = package
            installed.manifest.version = version
            configuration.sourceEntries.removeAll { $0.package.manifest.id == installed.manifest.id }
            configuration.sourceEntries.append(.init(package: installed, acquisition: .appResource))
        }
        return SettingsFeatureModel(dependencies: SpiraPreviewMemory(configuration).dependencies)
    }

    @MainActor static func codexLibrary(installed: Bool, disabledDial: Bool = false) -> SettingsFeatureModel {
        var configuration = SpiraConfiguration.demo
        let package = AppPackageResources.codex
        if installed {
            configuration = try! PackageSourceLifecycle.storing(package, in: configuration, acquisition: .appResource)
        }
        if disabledDial {
            let action = SpiraAction(id: "codex.preview.previous", name: "Terminal",
                configuration: .keyboardShortcut(.init(keyCode: 38, modifiers: [.control], display: "⌃J")), isEnabled: false)
            let dial = DialConfiguration(actionIDs: [action.id], localActions: [action])
            configuration.profiles.append(.init(id: "codex-preview", bundleIdentifier: "com.openai.codex",
                dialOverride: .disabled(dial), isEnabled: true))
        }
        return SettingsFeatureModel(dependencies: SpiraPreviewMemory(configuration).dependencies)
    }

    @MainActor static func localLibrary(installedVersion: String? = nil, hostVersion: String = AuthoringCompatibility.minimumHostVersion) -> SettingsFeatureModel {
        var configuration = SpiraConfiguration.demo
        configuration.sourceEntries = []
        if let installedVersion {
            var package = AppPackageResources.windows
            package.manifest.version = installedVersion
            configuration.sourceEntries.removeAll { $0.package.manifest.id == package.manifest.id }
            configuration.sourceEntries.append(.init(package: package, acquisition: .externalFile))
        }
        let authored = windowPackage()
        configuration = try! PackageSourceLifecycle.storing(authored, in: configuration)
        let memory = SpiraPreviewMemory(configuration)
        var dependencies = memory.dependencies
        dependencies.contentCatalog = { configuration, locale, version in
            var available = authored; available.manifest.id = "org.example.canvas-available"
            var fallback = authored; fallback.manifest.id = "org.example.canvas-fallback"
            fallback.manifest.icon = nil; fallback.manifest.palette = nil
            return try .init(configuration: configuration, sources: .init(offers: [available, fallback, AppPackageResources.windows]), locale: locale, hostVersion: version)
        }
        dependencies.authorHostVersion = hostVersion
        return SettingsFeatureModel(dependencies: dependencies)
    }
    /// Use an available first-batch package for the in-memory preview.
    static func windowPackage() -> ExtensionPackage {
        var package = AppPackageResources.windows
        package.manifest.id = "org.example.canvas-windows"
        package.manifest.icon = .svg(CustomIconCanvasFixture.image)
        package.manifest.palette = try! .init(foreground: .init("#FFFFFF"), background: .init("#503080"))
        package.manifest.operations[0].icon = .svg(CustomIconCanvasFixture.image)
        let recipe = package.gestures.first { $0.id == "split" }!
        package.gestures = [recipe, .init(id: "workspace.dial", title: recipe.title, summary: recipe.summary, definition: .dial(.init(operationIDs: Array(recipe.operationIDs.prefix(2)))))]
        package.manifest.gestures = ["gestures/split.json", "gestures/workspace.dial.json"]
        package.manifest.operations = package.manifest.operations.filter { recipe.operationIDs.contains($0.id) }
        package.manifest.configurations = [.init(id: "workspace", title: recipe.title,
            summary: recipe.summary, edges: [.init(region: "top", gestureID: recipe.id)], dialGestureID: "workspace.dial")]
        return package
    }
    static func sourceReview(package source: ExtensionPackage? = nil) -> AuthorSourceReview {
        let previous = SpiraConfiguration.demo
        var package = source ?? AppPackageResources.windows
        if source == nil { package.manifest.id = "org.example.canvas" }
        let prepared = try! ConfigurationPlanner.prepare([.storePackage(package)], in: previous)
        return try! .init(package: package, review: .init(handle: UUID(), prepared: prepared))
    }
    static func authorConfiguration() -> SpiraConfiguration {
        var package = AppPackageResources.windows
        let template = package.gestures.first { $0.id == "split" }!
        package.manifest.id = "com.example.canvas"
        package.gestures.append(.init(id: "workspace.dial", title: template.title, summary: template.summary, definition: .dial(.init(operationIDs: Array(template.operationIDs.prefix(2))))))
        package.manifest.gestures.append("gestures/workspace.dial.json")
        package.manifest.configurations = [.init(id: "workspace", title: template.title, summary: template.summary,
            edges: [.init(region: "top", gestureID: template.id)], dialGestureID: "workspace.dial")]
        let unit = try! NativeContentPackage.imported(package, locale: LocalizationContext.locale.identifier)
        let definitions = unit.gestures
        let preset = unit.application(for: unit.configurations[0])
        return try! GestureKitApplicationContext(definition: preset, previous: .demo,
            definitions: definitions, externalPackage: package).candidate(choices: .init(edges: [.top], dial: true, destination: .global))
    }

}
#endif

#if DEBUG
/// Authored values and host fallbacks, rendered without editing services.
struct AppearanceCanvasFixture: View {
    var body: some View {
        VStack(spacing: 0) {
            authoredAppearance.frame(height: 200)
            Divider()
            IconStatesCanvasFixture().frame(height: 160)
            Divider()
            FloatingIconsCanvasFixture().frame(height: 240)
            Divider()
            SVGCanvasFixture().frame(height: 400)
        }
    }
    private var authoredAppearance: some View {
        HStack(spacing: 32) {
            sample(L10n.Settings.operationStages, icon: "star.fill", palette: try! .init(foreground: .init("#FFFFFF"), background: .init("#503080")))
            sample(L10n.Settings.dial, icon: "circle.hexagongrid", palette: try! .init(foreground: .init("#FFFFFF"), background: .init("#503080")))
            VStack(spacing: 16) {
                SpiraSettingsIcon(action: .init(id: "preview.appearance.launch", name: "Finder", configuration: .launchApplication(bundleIdentifier: "com.apple.finder")), size: 64)
                Text(L10n.Settings.editAction)
            }.frame(width: 180, height: 160)
            SpiraIcon(.svg(CustomIconCanvasFixture.image), size: 32)
            SpiraIcon(.svg(CustomIconCanvasFixture.image), size: 32)
            SpiraIcon("hand.draw", size: 32)
        }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SpiraColors.canvas)
        .drawingGroup()
        .environment(\.appearanceApplicationImages, .init(resolve: SettingsAppIconCanvasFixture.source.resolve))
    }
    private func sample(_ title: LocalizedStringResource, icon: ExtensionIcon, palette: AppearancePalette) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                SpiraSettingsIcon(icon: icon, palette: palette)
                SpiraSettingsIcon(icon: icon, palette: palette).disabled(true).foregroundStyle(SpiraColors.contentTertiary)
                SpiraSettingsIcon(icon: icon, palette: palette, selected: true)
                    .padding(8).background(SpiraColors.accentFill, in: RoundedRectangle(cornerRadius: 10))
            }
            Text(title)
        }
    }
}

/// One SVG and symbol through the real shared state resolver, without caller opacity.
struct IconStatesCanvasFixture: View {
    private let pair = try! AppearancePalette(foreground: .init("#FFFFFF"), background: .init("#503080"))
    var body: some View {
        HStack(spacing: 32) {
            ForEach(Array(IconVisualState.allCases.enumerated()), id: \.offset) { _, state in
                VStack(spacing: 8) {
                    Text(verbatim: String(describing: state)).font(.caption)
                    HStack {
                        ForEach([ExtensionIcon.svg(CustomIconCanvasFixture.image), .systemSymbol("macwindow")].indices, id: \.self) { index in
                            let icon: ExtensionIcon = index == 0 ? .svg(CustomIconCanvasFixture.image) : .systemSymbol("macwindow")
                            SpiraSettingsIcon(icon: icon, palette: pair, selected: state == .selected,
                                waiting: state == .waiting, error: state == .error).disabled(state == .disabled)
                        }
                    }
                    let style = FloatingFeedbackStyle.iconStyle(state)
                    SpiraIcon(.svg(CustomIconCanvasFixture.image), size: 24, foreground: style.foreground)
                        .opacity(style.glyphOpacity).frame(width: 48, height: 38)
                        .background(FloatingFeedbackStyle.charcoal, in: Capsule())
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(SpiraColors.canvas)
    }
}

/// Production feedback components share the same SVG; package purple never enters the HUD.
@MainActor struct FloatingIconsCanvasFixture: View {
    @State private var ring: CommandRingModel
    @State private var edge: GestureFeedbackState
    init() {
        let action = SpiraAction(id: "canvas.svg", name: "SVG Window Halves",
            appearance: .init(icon: .svg(CustomIconCanvasFixture.image),
                palette: try! .init(foreground: .init("#FFFFFF"), background: .init("#503080"))), configuration: .volume)
        let ring = CommandRingModel()
        var presentation = RingPresentation()
        presentation.items = [RingItem(action: action), RingItem(action: .init(id: "canvas.symbol", name: "Volume", configuration: .volume))]
        presentation.selectedIndex = 0
        presentation.dialTravel = 1 / Double(presentation.items.count)
        ring.presentation = presentation
        let edge = GestureFeedbackState()
        edge.track = .init(axis: .horizontal, region: .bottom, action: action, position: 0.7,
            selectedStage: 1, stages: [.init(id: 1, position: 0.7, action: action)])
        _ring = State(initialValue: ring); _edge = State(initialValue: edge)
    }
    var body: some View {
        HStack(spacing: 40) {
            CommandRingInlineView(model: ring)
            GestureFeedbackView(state: edge, backdropContext: .none)
                .frame(width: 380, height: 220)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(FloatingFeedbackStyle.charcoal).preferredColorScheme(.dark)
    }
}

/// Shared geometry comparison uses the same validated SVG values as package admission.
struct SVGCanvasFixture: View {
    private static let custom = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" fill-rule="evenodd"><path d="M768.971,514.326C791.856,469.422 802.6,433.289 838.603,417.188C896.287,391.391 944.477,459.28 942.725,526.81C939.788,640.005 895.118,748.129 788.743,817.691C682.368,887.252 590.925,902.481 483.63,879.634C376.334,856.787 318.702,792.101 278.396,724.647C251.69,679.954 238.805,634.877 232.956,596.874L233.069,596.822C233.143,596.808 233.189,596.79 233.203,596.772C233.213,596.76 233.167,596.778 233.069,596.822C233.035,596.829 232.996,596.835 232.951,596.841C227.697,562.684 228.127,534.245 229.314,516.942C229.653,516.105 230,515.263 230.354,514.416C230.621,552.317 246.322,648.965 393.266,689.257C404.24,692.266 414.936,694.766 425.371,696.777C545.502,719.93 630.967,678.277 706.252,602.53C737.006,571.587 755.19,541.367 768.971,514.326Z"/></svg>"#
    private static let panes = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M2,4L10,4L11,5L11,20L2,20L2,4Z" fill-rule="nonzero"/><path d="M13,4L21,4L22,5L22,20L13,20L13,4Z" fill-rule="nonzero"/></svg>"#
    private static let pair = try! AppearancePalette(foreground: .init("#FFFFFF"), background: .init("#503080"))
    private static let samples: [(String, ExtensionSVGIcon)] = [
        ("Affinity outlines", try! .init(source: panes)),
        ("Spira vector layer", try! .init(source: custom)),
        ("Arcs + evenodd", make("M22 12A10 10 0 1 1 2 12A10 10 0 1 1 22 12Z M18 12A6 6 0 1 1 6 12A6 6 0 1 1 18 12Z", rule: "evenodd")),
        ("Curve overshoot", make("M-12 0C36 -12 36 36 -12 24Z")),
        ("Nonzero origin", make("M8 10H20V22H8Z", box: "10 12 24 24")),
        ("Wholly outside", make("M100 100h24v24h-24z"))
    ]
    private static func make(_ d: String, box: String = "0 0 24 24", rule: String = "nonzero") -> ExtensionSVGIcon {
        try! .init(source: "<svg xmlns='http://www.w3.org/2000/svg' viewBox='\(box)'><path fill-rule='\(rule)' d='\(d)'/></svg>")
    }
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(verbatim: "SVG geometry").frame(width: 170, alignment: .leading)
                ForEach(["16 pt", "24 pt", "32 pt", "Package pair", "Host floating"], id: \.self) { title in
                    Text(verbatim: title).frame(width: 104)
                }
            }.font(.caption).foregroundStyle(.secondary)
            ForEach(Self.samples.indices, id: \.self) { index in
                HStack {
                    Text(verbatim: Self.samples[index].0).font(.caption).frame(width: 170, alignment: .leading)
                    ForEach([16, 24, 32], id: \.self) { size in
                        SpiraSVGPathView(Self.samples[index].1, size: CGFloat(size), foreground: .primary)
                            .frame(width: 40, height: 40).border(Color.secondary.opacity(0.25))
                            .frame(width: 104)
                    }
                    SpiraSVGPathView(Self.samples[index].1, size: 32, foreground: Self.pair.foreground.swiftUIColor)
                        .frame(width: 40, height: 40).background(Self.pair.background.swiftUIColor, in: RoundedRectangle(cornerRadius: 8))
                        .frame(width: 104)
                    SpiraSVGPathView(Self.samples[index].1, size: 32, foreground: .primary)
                        .frame(width: 40, height: 40).background(SpiraColors.surface, in: Circle())
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(Color.secondary.opacity(0.25)))
                        .frame(width: 104)
                }
            }
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).background(SpiraColors.canvas).drawingGroup()
    }
}
#endif

#if DEBUG
/// One synthetic author/destination pair drives Canvas, native captures and exact candidate parity.
@MainActor struct LocalInputCanvasFixture {
    enum Scenario: String, CaseIterable { case staged, volume, shuttle, dial, modeSwitch, inheritance, reset }
    let scenario: Scenario
    let previous: SpiraConfiguration
    let prepared: PreparedConfiguration
    let destination: ConfigurationDestination
    let region: GestureStartRegion
    let profileID: String
    let definition: GestureSourceDefinition
    let unit: NativeContentPackage
    let definitions: [GestureSourceDefinition]
    let kit: GestureKitApplicationContext
    let choices: PackageConfigurationChoices
    let single: GestureApplicationContext
    var candidate: SpiraConfiguration { prepared.candidate }

    init(_ scenario: Scenario) throws {
        self.scenario = scenario
        let isDial = scenario == .dial
        let isResolve = [.shuttle, .modeSwitch, .reset].contains(scenario)
        let destination: ConfigurationDestination = isResolve ? .application("com.blackmagic-design.DaVinciResolve") :
            [.dial, .inheritance].contains(scenario) ? .application("com.apple.Safari") : .global
        let region: GestureStartRegion = isDial ? .center : [.volume,.inheritance].contains(scenario) ? .bottom : .top
        var configuration = SpiraConfiguration.demo
        func catalog(_ value: SpiraConfiguration) throws -> NativeContentCatalog {
            try .init(configuration:value, sources:.app, locale:LocalizationContext.locale.identifier, hostVersion:AuthoringCompatibility.minimumHostVersion)
        }
        func apply(_ commands:[GestureConfigurationCommand]) throws {
            configuration = try ConfigurationPlanner.prepare(commands,in:configuration,catalog:catalog).candidate
        }
        if isResolve { try apply([.storeOffer("app.spira.resolve")]) }
        let baseline: GestureSourceReference
        if scenario == .dial { baseline = AppPackageResources.gestureReference(packageID:"app.spira.starter",gestureID:"starter.basic") }
        else if [.shuttle,.reset].contains(scenario) { baseline = AppPackageResources.gestureReference(packageID:"app.spira.resolve",gestureID:"shuttle") }
        else if [.volume,.modeSwitch,.inheritance].contains(scenario) { baseline = AppPackageResources.gestureReference(packageID:"app.spira.values",gestureID:"volume") }
        else { baseline = AppPackageResources.gestureReference(packageID:"app.spira.windows",gestureID:"split") }
        let baselineDestination: ConfigurationDestination = scenario == .inheritance ? .global : destination
        try apply([.applyGesture(reference:baseline,destination:baselineDestination,placement:isDial ? .dial : .edge(region))])
        let baselineID = configuration.profiles.first { baselineDestination.matches($0) }!.id
        if isDial { try apply([.dial(profileID:baselineID,mutation:.haptic(false)),.dialEnabled(profileID:baselineID,enabled:false)]) }
        else {
            var parameters:[GestureParameterID:GestureParameterValue] = [.armingSeconds:.number(0.27),.hapticEnabled:.boolean(false),.freezePointer:.boolean(false)]
            let binding = configuration.effectiveGestures(for:configuration.profiles.first{$0.id==baselineID}!).first{$0.startRegion==region}!
            if binding.tuning != nil { parameters[.speed] = .number(1.5);parameters[.neutralDistance] = .number(0.18) }
            if scenario != .inheritance { parameters[.regionDepth] = .number(0.12);parameters[.regionSpan] = .number(0.25) }
            try apply([.patch(profileID:baselineID,edge:region,parameters:.init(values:parameters),presentation:nil,valueMapping:nil)])
            if scenario == .inheritance { try apply([.disable(profileID:baselineID,edge:region)]) }
        }
        var package = isDial ? AppPackageResources.starter : isResolve ? AppPackageResources.resolve :
            [.volume,.inheritance].contains(scenario) ? AppPackageResources.values : AppPackageResources.windows
        package.manifest.id = "org.example.canvas-input-" + scenario.rawValue.lowercased()
        let gestureID = isDial ? "starter.basic" : isResolve ? "shuttle" : [.volume,.inheritance].contains(scenario) ? "volume" : "quarters"
        package.manifest.configurations = [.init(id:"comparison",title:package.manifest.title,summary:package.manifest.summary ?? ["en":"Selected gesture"],
            edges:isDial ? [] : [.init(region:region.rawValue,gestureID:gestureID)],dialGestureID:isDial ? gestureID : nil)]
        try apply([.storePackage(package)])
        let source = try catalog(configuration).packages.first{$0.id==package.manifest.id}!
        let selected = source.gestures.first{$0.reference.gestureID==gestureID}!
        let configurationDefinition = source.application(for:source.configurations[0])
        let context = GestureKitApplicationContext(definition:configurationDefinition,previous:configuration,definitions:source.gestures,nativeSource:source)
        let selectedChoices = PackageConfigurationChoices(edges:isDial ? [] : [region],dial:isDial,destination:destination)
        func prepare(_ commands:[GestureConfigurationCommand]) throws -> PreparedConfiguration {
            var ordinal=0
            return try ConfigurationPlanner.prepare(commands,in:configuration,catalog:catalog,allocateID:{ordinal+=1;return "canvas.input.\(ordinal)"})
        }
        let reviewed: PreparedConfiguration
        if scenario == .reset {
            reviewed = try prepare([.patch(profileID:baselineID,edge:region,parameters:.init(values:[.speed:.number(2.2),.neutralDistance:.number(0.1)]),presentation:nil,valueMapping:nil)])
        } else {
            reviewed = try prepare([.applyGesture(reference:selected.reference,destination:destination,placement:isDial ? .dial : .edge(region))])
            let arranged = try prepare([.configuration(id:configurationDefinition.id,choices:selectedChoices,paths:[:])])
            guard reviewed.candidate == arranged.candidate else { throw ConfigurationOperationError.invalidFormat }
        }
        self.destination=destination;self.region=region
        self.previous=configuration;self.prepared=reviewed;self.unit=source;self.definition=selected;self.definitions=source.gestures
        self.kit=context;self.choices=selectedChoices
        self.single = .init(item:.template(selected.reference),previous:configuration,definitions:source.gestures,nativeSource:source)
        self.profileID = reviewed.candidate.profiles.first{destination.matches($0)}!.id
    }
    var templateReview: TemplateApplicationReview {
        let before = region == .center ? nil : try? ConfigurationResolver.resolve(previous,mode:.inspect(target:destination.inspectionTarget)).edges.first{$0.binding.startRegion==region}?.binding
        let after = region == .center ? nil : try? ConfigurationResolver.resolve(candidate,mode:.inspect(target:destination.inspectionTarget)).edges.first{$0.binding.startRegion==region}?.binding
        return .init(contextID:single.id,destination:destination,profileID:profileID,before:before,after:after,candidate:candidate,review:.init(handle:UUID(),prepared:prepared))
    }
    var kitReview: GestureKitApplicationReview {
        .init(contextID:kit.id,choices:choices,candidate:candidate,review:.init(handle:UUID(),prepared:prepared))
    }
    @ViewBuilder func editor(after: Bool) throws -> some View {
        let configuration = after ? candidate : previous
        if region == .center {
            let resolution = try ConfigurationResolver.resolve(configuration,mode:.inspect(target:destination.inspectionTarget))
            DialActionsEditorView(configuration:resolution.dial.configuration,actions:resolution.dial.actions,
                isInherited:resolution.dialOwnership == .global,canInherit:true,onEdit:{_ in},onAdd:{},onAssign:{_ in false},
                onRemove:{_ in},onMove:{_,_ in},onAddRaycast:{},
                applications:ApplicationActionCanvasFixture.catalog,onHapticChange:{_ in},
                isEnabled:.constant(resolution.dial.isEnabled))
        } else {
        let explanation = try GestureConfigurationDescription.make(target:destination.inspectionTarget,edge:region == .center ? .top : region,configuration:configuration)
        let binding = try ConfigurationResolver.resolve(configuration,mode:.inspect(target:destination.inspectionTarget)).edges.first{$0.binding.startRegion == (region == .center ? .top : region)}!.binding
        GestureEditorView(read:{binding},onUpdate:{_ in false},actions:configuration.actions,selectedStage:.constant(nil),embedded:true,
            definitions:definitions,commands:.preview,profileMode:destination == .global ? nil : explanation.description.profileGestureMode,sourceExplanation:explanation)
            .previewNavigationPath([])
        }
    }
    var singleView: GestureUseView {
        .init(context:single,error:nil,prepare:{_,_ in nil},save:{_ in false},finished:{_ in},close:{})
    }
    var kitView: GestureKitUseView {
        .init(context:kit,error:nil,prepare:{_,_ in nil},save:{_ in false},finished:{_ in},close:{})
    }
}

#Preview("Local input · volume editor and confirmation") {
    let fixture = try! LocalInputCanvasFixture(.volume)
    HStack(alignment:.top) {
        try! fixture.editor(after:true).frame(width:420,height:720)
        fixture.singleView.previewReview(fixture.templateReview)
    }.environment(\.settingsAppIcons,SettingsAppIconCanvasFixture.source)
}
#endif
