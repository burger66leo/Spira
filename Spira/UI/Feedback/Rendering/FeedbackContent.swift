import SwiftUI

/// Callers supply semantic content; all axis placement comes from the shared layout.
struct FeedbackContent<Title: View, Readout: View, Control: View, Accessory: View>: View {
    let layout: FeedbackContentLayout
    @ViewBuilder var title: () -> Title
    @ViewBuilder var readout: () -> Readout
    @ViewBuilder var control: () -> Control
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        ZStack {
            control().feedbackFrame(layout.controlFrame)
            if let frame = layout.titleFrame {
                title().frame(maxWidth: .infinity, alignment: layout.arrangement == .inline ? .leading : .center)
                    .feedbackFrame(frame)
            }
            if let frame = layout.readoutFrame {
                readout().frame(maxWidth: .infinity, alignment: layout.arrangement == .inline ? .trailing : .center)
                    .feedbackFrame(frame)
            }
            if let frame = layout.accessoryFrame { accessory().feedbackFrame(frame) }
        }
        .frame(width: layout.contentSize.width, height: layout.contentSize.height)
    }
}
