import SwiftUI

struct GestureFeedbackSurface: View {
    var body: some View {
        Color.clear
            .feedbackGlass(in: Capsule())
            .shadow(color: FloatingFeedbackStyle.shadow, radius: 7, y: 3)
    }
}
