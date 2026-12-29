import Foundation

/// Components describe their visible geometry; host and backdrop policies cannot infer it.
struct FeedbackComponentLayout: Equatable {
    let contentSize: CGSize
    let bodyFrame: CGRect
    let interactionAnchor: CGPoint
    let focusReference: CGRect?
}
