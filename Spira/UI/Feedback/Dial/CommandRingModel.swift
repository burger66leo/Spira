import Observation
import Foundation

struct RingDismissalPresentation {
    let position: Int?
    var progress = 0.0
    var removesFinalBubble = false
}

struct RingPresentation {
    var items: [RingItem] = []
    var dialTravel = 0.0
    var selectedIndex: Int?
    var debugMode = false
    var handedness: DialHandedness = .right

    init() {}
    init(snapshot: RingSnapshot, debugMode: Bool = false) {
        handedness = snapshot.handedness
        items = snapshot.items; dialTravel = snapshot.dialTravel
        selectedIndex = snapshot.selectedIndex; self.debugMode = debugMode
    }
    func item(at index: Int?) -> RingItem? {
        guard let index, items.indices.contains(index) else { return nil }
        return items[index]
    }
    var selectedItem: RingItem? { item(at: selectedIndex) }
}

@MainActor @Observable
final class CommandRingModel {
    private(set) var geometry = PreparedIconGeometry()
    var presentation = RingPresentation() {
        didSet {
            if oldValue.items.map(\.icon) != presentation.items.map(\.icon) { geometry.prepare(presentation.items.map(\.icon)) }
        }
    }
    var labelAbove = false
    var reveal = 1.0
    var appearance: RingAppearance = .balanced
    func plan(backdrop: FeedbackBackdropStyle = .dial) -> FeedbackPresentationPlan {
        var backdrop = backdrop
        if presentation.handedness == .left { backdrop.geometry.offsetX *= -1 }
        return .init(component: DialFeedbackLayout.component(appearance: appearance, labelAbove: labelAbove,
            handedness: presentation.handedness), backdrop: backdrop)
    }
    var dismissal: RingDismissalPresentation?
    func present(_ value: RingPresentation) {
        presentation = value; dismissal = nil; reveal = 0
    }
    func beginDismissal() {
        let position = presentation.selectedIndex.map(DialSelection.position(forAction:))
        dismissal = .init(position: position)
    }
    func clearVisuals() {
        reveal = 0; dismissal = nil; presentation = RingPresentation(); geometry = .init()
    }
}
