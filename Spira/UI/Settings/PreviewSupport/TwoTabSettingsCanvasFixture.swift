#if DEBUG
import Observation
import SwiftUI

// Capture scenario names are independent of the production navigation state.
enum TwoTabCanvasTab: CaseIterable { case gestures, details }
enum TwoTabCanvasRoute: String, CaseIterable {
    case general, permissions, windows, library
    static let packageRoutes: [Self] = [.windows]
}

/// Canvas only creates memory dependencies; the shared model owns all navigation and edits.
@MainActor @Observable final class TwoTabSettingsCanvasFixture {
    let initialTab: TwoTabCanvasTab
    let route: TwoTabCanvasRoute
    var general = GeneralSettingsCanvasState()
    let model: SettingsFeatureModel
    private var prepared = false
    private let memory: SpiraPreviewMemory
    var tab: TwoTabCanvasTab { model.primaryPage == .gestures ? .gestures : .details }
    init(tab: TwoTabCanvasTab = .details, route: TwoTabCanvasRoute = .windows) {
        initialTab = tab; self.route = route
        let state = GestureDetailPreviewScenario.windowSplit.workspaceState()
        let configuration = route == .library
            ? try! PackageSourceLifecycle.storing(SettingsAuthorCanvasFixtures.windowPackage(), in: state.configuration)
            : state.configuration
        memory = SpiraPreviewMemory(configuration)
        model = SettingsFeatureModel(dependencies: memory.dependencies)
    }
    func prepare() async {
        guard !prepared else { return }; prepared = true
        switch route {
        case .windows:
            await model.requestNavigation(.content(.package("app.spira.windows")))
        case .library: await model.requestNavigation(.content(nil))
        case .general: await model.requestNavigation(.detail(.general))
        case .permissions: await model.requestNavigation(.detail(.permissions))
        }
        if initialTab == .gestures { await openGesture(resolve: false) }
    }
    func openGesture(resolve: Bool, dial: Bool = false) async {
        await prepare()
        let profileID = AppProfile.defaultID
        await model.requestNavigation(.primary(.gestures))
        await model.requestNavigation(.profile(profileID))
        if dial { await model.requestNavigation(.mode(.dial)) }
        else { await model.requestNavigation(.gesture(resolve ? "top" : "bottom")) }
    }
}
#endif
