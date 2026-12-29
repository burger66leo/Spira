import SwiftUI
import SpiraExtensionKit

/// One native parameter surface for built-in, installed and personal continuous templates.
struct ContinuousControlSettingsView: View {
    @Binding var tuning: ContinuousControlTuning
    var calibration: GestureControlCalibration = .standard
    private var description: GestureTuningDescription { .init(calibration: calibration) }

    private var selectedPreset: ContinuousResponsePreset? { description.matching(speed: tuning.relativeSpeed) }
    private func title(_ preset: ContinuousResponsePreset) -> LocalizedStringResource {
        switch preset {
        case .slow: L10n.Settings.responseSlow
        case .standard: L10n.Settings.responseStandard
        case .fast: L10n.Settings.responseFast
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GestureDetailMetrics.contentSpacing) {
            SpiraSettingsSelectRow(title: L10n.Settings.controlResponse,
                systemImage: "slider.horizontal.3", options: ContinuousResponsePreset.allCases,
                selected: selectedPreset, optionTitle: { title($0) }) { preset in
                    tuning.fullRangeDistance = description.recommendation(preset).fullRangeDistance
                }
        }
    }
}

#if DEBUG
#Preview("Continuous response") {
    @Previewable @State var tuning = ContinuousControlTuning()
    ContinuousControlSettingsView(tuning: $tuning).padding(20).frame(width: 370)
}
#Preview("Volume response") {
    @Previewable @State var tuning = ContinuousResponsePreset.slow.applying(to: .init(), isVolume: true)
    ContinuousControlSettingsView(tuning: $tuning, calibration: .volume).padding(20).frame(width: 370)
}
#endif
