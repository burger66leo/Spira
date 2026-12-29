import SwiftUI

/// The native desktop panel and inert Canvas share this quiet destination outline.
struct WindowDestinationOutline: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(.black.opacity(reduceTransparency ? 0.18 : 0.06))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.85), lineWidth: 2) }
            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(.black.opacity(0.45), lineWidth: 1).padding(2) }
            .padding(1)
            .allowsHitTesting(false)
    }
}

#if DEBUG
private struct WindowDestinationMotionPreview: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = CGRect(x: 20, y: 20, width: 210, height: 240)
    @State private var motion: WindowDestinationMotion?
    private let destinations = [CGRect(x: 20, y: 20, width: 210, height: 240),
                                CGRect(x: 230, y: 20, width: 210, height: 240),
                                CGRect(x: 20, y: 20, width: 420, height: 240)]
    var body: some View {
        VStack {
            TimelineView(.animation(minimumInterval: 1 / 60, paused: motion == nil)) { context in
                let now = ProcessInfo.processInfo.systemUptime
                let frame = motion?.frame(at: now) ?? settled
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(.gray.opacity(0.25))
                    WindowDestinationOutline().frame(width: frame.width, height: frame.height)
                        .offset(x: frame.minX, y: frame.minY)
                }.frame(width: 460, height: 280)
                    .onChange(of: context.date) { _, _ in
                        if let motion, motion.progress(at: now) >= 1 { settled = motion.to; self.motion = nil }
                    }
            }
            HStack {
                ForEach(destinations.indices, id: \.self) { index in
                    Button { retarget(destinations[index]) } label: { Text(verbatim: ["Left", "Right", "Fill"][index]) }
                }
            }
        }.padding()
    }
    private func retarget(_ destination: CGRect) {
        let now = ProcessInfo.processInfo.systemUptime
        let current = motion?.frame(at: now) ?? settled
        if reduceMotion { settled = destination; motion = nil }
        else { motion = .init(from: current, to: destination, startedAt: now) }
    }
}

#Preview("Destination · Interrupted 160 ms movement") { WindowDestinationMotionPreview() }
#endif
