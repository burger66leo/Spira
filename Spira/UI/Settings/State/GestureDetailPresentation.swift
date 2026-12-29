import Foundation
import SpiraExtensionKit

/// Read-only projection; source ownership and execution route are independent.
struct GestureDetailPresentation {
    enum Source: CaseIterable, Hashable { case template, custom }
    let source: Source
    let available: Bool
    let settings: InteractionSettingsPresentation
    init(binding: GestureBinding) {
        settings = .init(binding: binding)
        source = binding.origin == nil ? .custom : .template
        available = binding.isBehaviorAvailable
    }
    var execution: GestureBehaviorContract.Route {
        switch settings.kind {
        case .regions, .dial: .stageCommand
        case .tap: .tapCommand
        case .value: .continuousValue
        case .shuttle: .shuttleControl
        }
    }
    var allowsStructuralEditing: Bool { settings.canEditStructure }
    var showsStages: Bool { settings.kind == .regions }
    var executionTitle: LocalizedStringResource {
        switch execution {
        case .stageCommand: L10n.Settings.zones
        case .shuttleControl: L10n.Settings.shuttleOperation
        case .continuousValue: L10n.Settings.continuous
        case .tapCommand: L10n.Settings.triggerTap
        }
    }

}

extension GestureRegionSize {
    var title: LocalizedStringResource {
        switch self {
        case .small: L10n.Settings.regionSmall
        case .medium: L10n.Settings.regionMedium
        case .large: L10n.Settings.regionLarge
        }
    }
}

extension GestureOperation {
    var title: LocalizedStringResource {
        switch self {
        case .stages: L10n.Settings.operationStages
        case .tap: L10n.Settings.operationTap
        case .shuttle: L10n.Settings.shuttleOperation
        case .continuous: L10n.Settings.operationContinuous
        }
    }
    var help: LocalizedStringResource {
        switch self {
        case .stages: L10n.Settings.operationStagesHelp
        case .tap: L10n.Settings.operationTapHelp
        case .shuttle: L10n.Settings.shuttleOperationHelp
        case .continuous: L10n.Settings.operationContinuousHelp
        }
    }
}

/// Settings-only projection of the runtime model plus authoring permissions and scope.
/// It neither persists the resolved snapshot nor promotes shared preferences to Profile fields.
struct InteractionSettingsPresentation {
    typealias Kind = InteractionEditingCapabilities.Kind
    enum Page: Hashable, CaseIterable {
        case trigger, response, feedback, source
        var title: LocalizedStringResource {
            switch self {
            case .trigger: L10n.Settings.inputSettings
            case .response: L10n.Settings.responseSettings
            case .feedback: L10n.Settings.gestureFeedback
            case .source: L10n.Settings.gestureRecipeSource
            }
        }
        var icon: String {
            switch self {
            case .trigger: "hand.point.up.left"
            case .response: "slider.horizontal.3"
            case .feedback: "waveform"
            case .source: "square.stack"
            }
        }
    }
    enum Scope: Equatable { case placement, allApps }
    var kind: Kind { capabilities.kind }
    let completion: CompiledInteraction.CompletionPolicy
    let capabilities: InteractionEditingCapabilities
    var canEditStructure: Bool { capabilities.commands }
    var available: Bool { capabilities.available }
    let isRotation: Bool

    private init(capabilities: InteractionEditingCapabilities, completion: CompiledInteraction.CompletionPolicy,
                 isRotation: Bool) {
        self.capabilities = capabilities; self.completion = completion; self.isRotation = isRotation
    }
    init(resolved: CompiledInteraction, available: Bool = true, custom: Bool = true) {
        let rotation: Bool
        switch resolved.input { case .rotation: rotation = true; case .edgeContact: rotation = false }
        self.init(capabilities: .init(kind: InteractionEditingCapabilities.kind(of: resolved.behavior),
                                     available: available, custom: custom),
                  completion: resolved.completionPolicy, isRotation: rotation)
    }
    init(binding: GestureBinding, actions: [SpiraAction] = []) {
        // Other placements may belong to disjoint Apps; they do not participate in this projection.
        let references = Set(binding.referencedActionIDs)
        let resolved = binding.resolvedGesture(actions: actions.filter { references.contains($0.id) })?.resolved
        // An unavailable recipe remains display-only through the shared editing projection.
        self.init(capabilities: .init(binding: binding, resolved: resolved),
                  completion: resolved?.completionPolicy ?? .commandOnRelease, isRotation: false)
    }

    var title: LocalizedStringResource {
        switch kind {
        case .regions: L10n.Settings.operationStages
        case .tap: L10n.Settings.operationTap
        case .value: L10n.Settings.operationContinuous
        case .shuttle: L10n.Settings.shuttleOperation
        case .dial: L10n.Settings.dial
        }
    }
    var inputTitle: LocalizedStringResource { isRotation ? L10n.Settings.inputRotation : L10n.Settings.inputEdge }
    func title(for page: Page) -> LocalizedStringResource {
        isRotation && page == .source ? L10n.Settings.configurationScope : page.title
    }
    var pages: [Page] { Page.allCases }
    func scope(of page: Page) -> Scope { isRotation && (page == .trigger || page == .response) ? .allApps : .placement }
}

/// A structural review captures its base. Back/cancel drops this value; stale reviews cannot overwrite edits.
struct GestureStructureDraft {
    let original: GestureBinding
    let proposed: GestureBinding
    func candidate(matching current: GestureBinding) -> GestureBinding? { current == original ? proposed : nil }
}

/// Confirmation captures both the destination and the reusable content being reviewed.
/// Opening/cancelling this draft performs no mutation or Action allocation.
struct GestureSourceChangeDraft: Identifiable {
    enum Content: Equatable {
        case template(GestureSourceDefinition)
        case customCopy
    }
    let id = UUID()
    let original: GestureBinding
    let content: Content
    var title: LocalizedStringResource {
        if case .customCopy = content { return L10n.Settings.customGestureConfirmation }
        return L10n.Settings.replaceGestureFunction
    }
    var confirmTitle: LocalizedStringResource {
        if case .customCopy = content { return L10n.Settings.convertToCustomGesture }
        return L10n.Settings.confirmConfigurationApply
    }
    var help: LocalizedStringResource {
        if case .customCopy = content { return L10n.Settings.editableCopyReviewHelp }
        return L10n.Settings.replaceGestureReviewHelp
    }
    var contentTitle: String {
        switch content {
        case .template(let definition): definition.displayTitle
        case .customCopy: String(localized: L10n.Settings.customGesture)
        }
    }
    func matches(_ current: GestureBinding) -> Bool { original == current }
}

extension GestureContentCategory {
    var displayName: String {
        if case .plugin(_, let name, _) = self { return name }
        return String(localized: title)
    }
    var title: LocalizedStringResource {
        switch self {
        case .windows: L10n.Settings.categoryWindows
        case .volume: L10n.Settings.categoryVolume
        case .brightness: L10n.Settings.categoryBrightness
        case .automation: L10n.Settings.categoryAutomation
        case .plugin: L10n.Settings.categoryCatalog
        }
    }
    var icon: String {
        switch self {
        case .windows: "macwindow"
        case .volume: "speaker.wave.2"
        case .brightness: "sun.max"
        case .automation: "bolt"
        case .plugin(_, _, let icon): icon
        }
    }
}
