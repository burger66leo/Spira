import Foundation
import SpiraExtensionKit

struct RingItem: Identifiable {
    let icon: ExtensionIcon
    let action: SpiraAction
    var id: String { action.id }

    init(action: SpiraAction) {
        icon = action.icon
        self.action = action
    }
}

struct RingSnapshot {
    let items: [RingItem]
    let dialTravel: Double
    let selectedIndex: Int?
    var handedness: DialHandedness = .right
}
