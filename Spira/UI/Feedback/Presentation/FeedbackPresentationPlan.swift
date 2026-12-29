import Foundation

/// Immutable projection consumed by rendering, sampling, previews and window hosting.
struct FeedbackPresentationPlan: Equatable {
    let component: FeedbackComponentLayout
    let backdrop: FeedbackBackdropStyle
    let canvas: FeedbackCanvasLayout

    init(component: FeedbackComponentLayout, backdrop: FeedbackBackdropStyle = .standard) {
        self.component = component
        self.backdrop = backdrop
        canvas = FeedbackCanvasLayout.resolve(component: component, geometry: backdrop.geometry)
    }
}
