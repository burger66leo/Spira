import SwiftUI

#if DEBUG
#Preview("Spira · Debug Gestures") {
    var state = SpiraPreviewState()
    state.readinessStatus.actionsSuppressed = true
    return SettingsCanvasPreview(state: state)
}
#Preview("Spira · Debug Settings") {
    var state = SpiraPreviewState()
    state.section = .settings
    state.readinessStatus.actionsSuppressed = true
    return SettingsCanvasPreview(state: state)
}
#Preview("Spira · Debug and Permissions Missing") {
    var state = SpiraPreviewState()
    state.readinessStatus.actionsSuppressed = true
    state.readinessStatus.inputMonitoring = false
    return SettingsCanvasPreview(state: state)
}
#Preview("Spira · Light") {
    SettingsCanvasPreview().preferredColorScheme(.light)
}

#Preview("Spira · Dark") {
    SettingsCanvasPreview().preferredColorScheme(.dark)
}
#endif

#if DEBUG
#Preview("Spira · App Inheritance") {
    SettingsCanvasPreview(state: SettingsCanvasFixtures.appProfileState(.inherit))
}

#Preview("Spira · App Custom") {
    SettingsCanvasPreview(state: SettingsCanvasFixtures.appProfileState(.custom))
}
#Preview("Spira · App Disabled") {
    SettingsCanvasPreview(state: SettingsCanvasFixtures.appProfileState(.disabled))
}

#Preview("Spira · Detail · Windows") {
    SettingsCanvasPreview(state: GestureDetailPreviewScenario.windowSplit.workspaceState())
}
#Preview("Spira · Detail · Windows up-down") {
    SettingsCanvasPreview(state: GestureDetailPreviewScenario.windowVerticalSplit.workspaceState())
}

#Preview("Spira · Gesture Selected") {
    SettingsCanvasPreview(state: SpiraPreviewState(selectedGestureID: "top"))
}

#Preview("Spira · App Switching · Left Edge") {
    SettingsCanvasPreview(state: SpiraPreviewState(configuration: .withSampleAppDials, selectedGestureID: "left"))
}

#Preview("Spira · App Source · Editable copy") {
    SettingsCanvasPreview(state: SettingsCanvasFixtures.sourceExplanationState(.editableCopy, language: .traditionalChinese))
}
#Preview("Spira · App Source · Manual") {
    SettingsCanvasPreview(state: SettingsCanvasFixtures.sourceExplanationState(.manual, language: .german))
}
#Preview("Spira · App Dial · Inherited") {
    SettingsCanvasPreview(state: SettingsCanvasFixtures.appDialState(inherited: true))
}
#Preview("Spira · App Dial · Custom") {
    SettingsCanvasPreview(state: SettingsCanvasFixtures.appDialState(inherited: false))
}
#Preview("Spira · Dial · Empty menu") {
    var state = SpiraPreviewState(section: .dial)
    state.configuration.profiles[0].storeDial(.init(actionIDs: []))
    return SettingsCanvasPreview(state: state)
}
#Preview("Spira · Dial · Five actions · Long name") {
    var state = SpiraPreviewState(size: SpiraWorkspaceMetrics.minimumContentSize, section: .dial)
    var actions = Array(state.configuration.actions.filter { $0.capability == .oneShot }.prefix(5))
    for i in actions.indices { actions[i].id = "preview.dial.\(i)" }
    if !actions.isEmpty {
        actions[0].name = "Open the project workspace and its reference documents"
        actions[0].isEnabled = false
    }
    state.configuration.profiles[0].storeDial(.init(actionIDs: actions.map(\.id), localActions: actions))
    return SettingsCanvasPreview(state: state)
}
#Preview("Spira · Dial Settings · Left Hand") {
    SettingsCanvasPreview(state: SpiraPreviewState(section: .dial), handedness: .left)
}

#Preview("Spira · Dial Settings") {
    SettingsCanvasPreview(state: SpiraPreviewState(section: .dial))
}

#Preview("Spira · Action Library") {
    SettingsCanvasPreview(state: SpiraPreviewState(section: .library))
}

#Preview("Spira · Settings") {
    SettingsCanvasPreview(state: SpiraPreviewState(section: .settings))
}

#Preview("Spira · Settings · Minimum") {
    SettingsCanvasPreview(state: SpiraPreviewState(size: SpiraWorkspaceMetrics.minimumContentSize,
        section: .settings))
}

#Preview("Spira · Settings · Wide") {
    SettingsCanvasPreview(state: SpiraPreviewState(size: CGSize(width: 1440, height: 700),
        section: .settings))
}
#endif

#if DEBUG
#Preview("Spira · Minimum 1024 × 700") {
    SettingsCanvasPreview(state: SpiraPreviewState(size: SpiraWorkspaceMetrics.minimumContentSize))
}

#Preview("Spira · Short 1360 × 700") {
    SettingsCanvasPreview(state: SpiraPreviewState(size: CGSize(width: 1360, height: 700)))
}

#Preview("Spira · Wide 1440 × 900") {
    SettingsCanvasPreview(state: SpiraPreviewState(size: CGSize(width: 1440, height: 900)))
}
#endif

#if DEBUG
#Preview("Spira · Entry · Welcome") { OnboardingCanvasPreview() }
#Preview("Spira · Entry · Permissions") { OnboardingCanvasPreview(step: .permissions) }
#Preview("Spira · Entry · Touch") { OnboardingCanvasPreview(step: .verification) }
#Preview("Spira · Entry · Ready") { OnboardingCanvasPreview(scenario: .touchConfirmed) }

#Preview("Raised Detail · Dial · Light") {
    SettingsCanvasPreview(state: SettingsCanvasFixtures.appDialState(inherited: false))
        .preferredColorScheme(.light)
}
#Preview("Raised Detail · Dial · Dark") {
    SettingsCanvasPreview(state: SettingsCanvasFixtures.appDialState(inherited: false))
        .preferredColorScheme(.dark)
}
#Preview("Raised Detail · Stage · Light") {
    SettingsCanvasPreview(state: GestureDetailPreviewScenario.windowSplit.workspaceState())
        .preferredColorScheme(.light)
}
#Preview("Raised Detail · Stage · Dark") {
    SettingsCanvasPreview(state: GestureDetailPreviewScenario.windowSplit.workspaceState())
        .preferredColorScheme(.dark)
}
#endif

#if DEBUG
#Preview("Codex Dial · Add to Library") {
    SettingsTemplateWorkspace(model: SettingsAuthorCanvasFixtures.codexLibrary(installed: false))
        .frame(width: 760, height: 680)
}
#Preview("Codex Dial · Apply to App") {
    codexDialUsePreview()
}
#Preview("Codex Dial · Replace disabled Dial") {
    codexDialUsePreview(disabled: true)
}
@MainActor private func codexDialUsePreview(disabled: Bool = false) -> some View {
    let model = SettingsAuthorCanvasFixtures.codexLibrary(installed: true, disabledDial: disabled)
    let package = model.packageUnits.first { $0.id == AppPackageResources.codex.manifest.id }!
    model.beginTemplateUse(.template(package.gestures.first(where: \.isDial)!.reference))
    return SettingsSheetContent(model: model, sheet: model.presentedSheet!)
        .environment(\.settingsAppIcons, SettingsAppIconCanvasFixture.source)
        .foregroundStyle(SpiraColors.contentPrimary).tint(SpiraColors.accentContent)
}
#Preview("Content Library · Package content") {
    let memory = SpiraPreviewMemory(SettingsAuthorCanvasFixtures.authorConfiguration())
    let model = SettingsFeatureModel(dependencies: memory.dependencies)
    return SettingsPresentationView(model: model) { EmptyView() }
        .frame(width: 1024, height: 700)
        .task { await model.viewAuthorPackage("com.example.canvas") }
}
#Preview("App settings · Applied package content") {
    let memory = SpiraPreviewMemory(SettingsAuthorCanvasFixtures.authorConfiguration())
    let model = SettingsFeatureModel(dependencies: memory.dependencies)
    return SettingsPresentationView(model: model) { EmptyView() }
        .frame(width: 1024, height: 700)
        .task {
            await model.requestNavigation(.page(.gestures))
        }
}
#endif

#if DEBUG
#Preview("Two tabs · Windows") {
    TwoTabSettingsCanvas().frame(width: 1120, height: 780)
}
#Preview("Package units · Windows · Minimum size") {
    TwoTabSettingsCanvas(fixture: .init(route: .windows))
        .frame(width: SpiraWorkspaceMetrics.minimumContentSize.width, height: SpiraWorkspaceMetrics.minimumContentSize.height)
}
#Preview("Two tabs · Gesture Settings") {
    let fixture = TwoTabSettingsCanvasFixture(tab: .gestures)
    return TwoTabSettingsCanvas(fixture: fixture).frame(width: 1120, height: 780)
        .task { await fixture.openGesture(resolve: false) }
}
#endif

#if DEBUG
#Preview("Spira · Local package library") {
    SettingsCanvasPreview(state: SpiraPreviewState(section: .library))
}
#endif

#if DEBUG
#Preview("Finder · package titles · Français") {
    SettingsCanvasPreview(state: SpiraPreviewState(size: SpiraWorkspaceMetrics.minimumContentSize,
        configuration: .demo, selectedProfileID: "finder", section: .dial, languageMode: .french))
}

#endif

#if DEBUG
#Preview("Appearance · Authored values and fallbacks · Light") {
    AppearanceCanvasFixture().preferredColorScheme(.light)
}
#Preview("Appearance · Authored values and fallbacks · Dark") {
    AppearanceCanvasFixture().preferredColorScheme(.dark)
}
#endif
