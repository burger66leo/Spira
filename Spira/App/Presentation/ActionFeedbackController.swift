import AppKit
import SwiftUI

@MainActor
final class ActionFeedbackController {
    private let host = FeedbackPanelHost()
    private var geometry = PreparedIconGeometry()

    func show(_ subject: ActionFeedbackSubject, detail: String? = nil) {
        geometry.prepare([subject.icon])
        let size = detail == nil ? CGSize(width: 240, height: 66) : CGSize(width: 360, height: 132)
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        let component = FeedbackComponentLayout(contentSize: size, bodyFrame: CGRect(origin: .zero, size: size),
            interactionAnchor: .zero, focusReference: nil)
        host.show(plan: .init(component: component), anchor: .notification(pointer), visibleFrame: visible,
                  content: AnyView(AppAppearanceScope { ActionFeedbackView(subject: subject, detail: detail, geometry: geometry) }))
    }

    func hide() { host.hide(); geometry = .init() }
}
