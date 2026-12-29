import AppKit
import SwiftUI

/// Native slider with explicit quantization and no decorative tick marks.
struct SpiraSlider: NSViewRepresentable {
    let title: LocalizedStringResource
    @Binding var value: Double
    var bounds: ClosedRange<Double> = 0...1
    var step: Double? = nil
    var fillColor: Color? = nil
    @Environment(\.isEnabled) private var isEnabled

    func makeNSView(context: Context) -> NativeSlider { NativeSlider() }

    func updateNSView(_ slider: NativeSlider, context: Context) {
        slider.minValue = bounds.lowerBound
        slider.maxValue = bounds.upperBound
        slider.step = step
        slider.trackFillColor = fillColor.map { NSColor($0) }
        slider.doubleValue = value
        slider.isEnabled = isEnabled
        let accessibilityTitle = String(localized: title)
        slider.setAccessibilityLabel(accessibilityTitle)
        slider.changed = { value = $0 }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NativeSlider, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 160, height: 28)
    }

    static func dismantleNSView(_ slider: NativeSlider, coordinator: ()) { slider.changed = { _ in } }

    final class NativeSlider: NSSlider {
        var step: Double?
        var changed: (Double) -> Void = { _ in }

        init() {
            super.init(frame: .zero)
            sliderType = .linear
            numberOfTickMarks = 0
            isContinuous = true
            target = self
            action = #selector(commitValue)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        @objc func commitValue() {
            guard isEnabled else { return }
            var next = doubleValue
            if let step, step.isFinite, step > 0 {
                next = minValue + ((next - minValue) / step).rounded() * step
            }
            doubleValue = min(maxValue, max(minValue, next))
            changed(doubleValue)
        }

        private func adjust(_ direction: Double) -> Bool {
            guard isEnabled else { return false }
            doubleValue += direction * (step ?? (maxValue - minValue) / 100)
            commitValue()
            return true
        }
        override func keyDown(with event: NSEvent) {
            guard isEnabled else { return }
            switch event.keyCode {
            case 123, 125: _ = adjust(-1)
            case 124, 126: _ = adjust(1)
            default: super.keyDown(with: event)
            }
        }
        override func accessibilityPerformIncrement() -> Bool { adjust(1) }
        override func accessibilityPerformDecrement() -> Bool { adjust(-1) }
    }
}


#if DEBUG
#Preview("Slider · Continuous and signed steps") {
    @Previewable @State var progress = 0.4
    @Previewable @State var travel = -0.25
    VStack(spacing: 16) {
        HStack {
            SpiraSlider(title: L10n.Settings.simulatedTravel, value: $progress,
                        fillColor: SpiraColors.contentSecondary)
            Text(progress, format: .percent).monospacedDigit().frame(width: 44)
        }
        SpiraSlider(title: L10n.Settings.simulatedTravel, value: $travel, bounds: -1...1, step: 0.01)
        SpiraSlider(title: L10n.Settings.simulatedTravel, value: $progress).disabled(true)
    }.padding(20).frame(width: 360).background(SpiraColors.canvas)
}
#endif
