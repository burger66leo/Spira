import Foundation

/// Sampling capability is explicit; system material has no configurable Gaussian radius.
enum FeedbackSampling {
    case window, systemMaterial, none
}
