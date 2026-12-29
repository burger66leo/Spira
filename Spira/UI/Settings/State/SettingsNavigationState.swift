import Foundation
import Observation

/// UI selection only. Navigation never persists configuration or opens platform dialogs.
@MainActor @Observable final class SettingsNavigationState {
    enum GestureSelection: Equatable { case edge(GestureStartRegion), dial }
    enum Section: String, CaseIterable { case dial, library, gestures, settings }
    enum Primary: Equatable { case gestures, details }
    enum Detail: Equatable { case general, permissions }
    enum Intent: Equatable { case page(Section), mode(Section), profile(String), gesture(String?), primary(Primary), detail(Detail), content(TemplateLibraryItem?) }
    private(set) var detail = Detail.general
    private var rememberedDetail = Section.settings
    var primary: Primary { [.gestures, .dial].contains(section) ? .gestures : .details }
    private(set) var selectedProfileID = AppProfile.defaultID
    private var page = Section.gestures
    var section: Section { page == .gestures && gestureSelection == .dial ? .dial : page }
    private(set) var librarySelection: TemplateLibraryItem?
    var templateCenterSection = TemplateCenterSection.appConfigurations
    var templateCenterQuery = ""
    var templateCenterPath: [TemplateCenterRoute] = []
    private(set) var gestureSelection: GestureSelection?
    private(set) var previewStage: GestureStageSelection?
    private(set) var previewStageToken: UUID?
    private(set) var previewDialActionID: String?
    private(set) var previewDialActionToken: UUID?
    let dialPreviewLifetime = FeedbackPreviewLifetime()
    func navigate(_ intent: Intent, configuration: SpiraConfiguration) {
        previewDialActionID = nil; previewDialActionToken = nil
        switch intent {
        case .primary(let destination):
            if primary == .details { rememberedDetail = page }
            page = destination == .gestures ? .gestures : rememberedDetail
        case .content(let item):
            librarySelection = item; page = .library; rememberedDetail = .library
        case .detail(let destination):
            detail = destination; page = .settings; rememberedDetail = .settings
        case .page(let destination):
            gestureSelection = nil; previewStage = nil; previewStageToken = nil
            page = destination == .dial ? .gestures : destination
        case .mode(let mode):
            guard [.gestures, .dial].contains(mode) else { return }
            gestureSelection = mode == .dial ? .dial : nil; page = .gestures
            previewStage = nil; previewStageToken = nil
        case .profile(let id):
            guard id != selectedProfileID, configuration.profiles.contains(where: { $0.id == id }) else { return }
            selectedProfileID = id; previewStageToken = nil
        case .gesture(let id):
            let next = id.flatMap { id in configuration.effectiveGestures(for: configuration.profiles.first { $0.id == selectedProfileID } ?? configuration.defaultProfile).first { $0.id == id }.map { GestureSelection.edge($0.startRegion) } }
            if gestureSelection != next { previewStage = nil; previewStageToken = nil }
            gestureSelection = next
        }
        if primary == .details { rememberedDetail = page }
        reconcile(configuration)
        dialPreviewLifetime.setActive(section == .dial)
    }
    func selectTemplateLibraryItem(_ item: TemplateLibraryItem?) { librarySelection = item }
    func selectLibraryTemplate(_ reference: GestureSourceReference) { librarySelection = .template(reference) }
    func selectDialAction(_ id: String?, configuration: SpiraConfiguration) {
        let profile = configuration.profiles.first { $0.id == selectedProfileID } ?? configuration.defaultProfile
        guard gestureSelection == .dial else { return }
        guard let id else { previewDialActionID = nil; previewDialActionToken = nil; return }
        guard configuration.dialPreview(for: profile).actions.contains(where: { $0.id == id }) else { return }
        previewDialActionID = id
        previewDialActionToken = UUID()
    }
    func selectStage(_ stage: GestureStageSelection?, configuration: SpiraConfiguration) {
        previewStage = stage
        previewStageToken = UUID()
        reconcile(configuration)
    }
    func reconcile(_ configuration: SpiraConfiguration) {
        if !configuration.profiles.contains(where: { $0.id == selectedProfileID }) { selectedProfileID = AppProfile.defaultID }
        let profile = configuration.profiles.first { $0.id == selectedProfileID } ?? configuration.defaultProfile
        let gestures = configuration.effectiveGestures(for: profile)
        let selectedGesture = gestures.first { binding in
            guard case .edge(let region) = gestureSelection else { return false }; return binding.startRegion == region
        }
        let dialActions = configuration.dialPreview(for: profile).actions
        if let id = previewDialActionID, gestureSelection != .dial || !dialActions.contains(where: { $0.id == id }) {
            previewDialActionID = nil; previewDialActionToken = nil
        }
        if case .edge = gestureSelection, selectedGesture == nil { gestureSelection = nil }
        guard let binding = selectedGesture, binding.stageCount > 0 else { previewStage = nil; return }
        if let selected = previewStage {
            previewStage = .init(index: min(binding.stageCount - 1, max(0, selected.index)), negative: selected.negative)
        }
    }
}
