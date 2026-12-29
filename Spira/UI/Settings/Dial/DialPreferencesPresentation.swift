import SwiftUI

/// Dial preferences share their existing values across all application profiles.
struct DialPreferencesPresentation: View {
    @Environment(\.dialPreferences) private var preferences
    private var rotationSensitivity: Binding<Double> { preferences.rotationSensitivity }
    private var freezePointer: Binding<Bool> { preferences.freezePointer }
    private var ringAppearance: Binding<String> { preferences.ringAppearance }
    private var backgroundBlurRadius: Binding<Double> { preferences.backgroundBlurRadius }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(L10n.Settings.dialOperationAppearance).font(.headline)
            Text(L10n.Settings.dialPreferencesHelp).font(.caption)
                .foregroundStyle(SpiraColors.contentSecondary).padding(.horizontal, 16)
            DialHandednessPreferenceRow()
            behaviorSection
            appearanceSection
        }
    }

    private var behaviorSection: some View {
        SpiraSettingsSection(L10n.Settings.gestureBehavior, footer: L10n.Settings.rotationSensitivityHelp) {
            SpiraSettingsControlRow(L10n.Settings.rotationSensitivity, systemImage: "rotate.right") {
                Text(L10n.Settings.rotationSensitivitySummary(Int((rotationSensitivity.wrappedValue * 100).rounded())))
                    .font(.caption).monospacedDigit().foregroundStyle(SpiraColors.contentSecondary)
                    .multilineTextAlignment(.trailing)
            } control: {
                VStack(spacing: 6) {
                    SpiraSlider(title: L10n.Settings.rotationSensitivity, value: rotationSensitivity,
                        bounds: RotationSettings.minimumSensitivity...RotationSettings.maximumSensitivity)
                    HStack {
                        Text(L10n.Settings.precise)
                        Spacer()
                        Text(L10n.Settings.faster)
                    }.font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                }
            }
            SpiraSettingsToggleRow(title: L10n.Settings.freezeGestures,
                systemImage: "cursorarrow.motionlines", isOn: freezePointer)
        }
    }

    private var appearanceSection: some View {
        SpiraSettingsSection(L10n.Settings.appearance) {
            SpiraSettingsSelectRow(title: L10n.Settings.bubbleSpacing, subtitle: L10n.Settings.spacingHelp,
                systemImage: "circle.grid.2x2", options: RingAppearance.allCases,
                selected: RingAppearance(rawValue: ringAppearance.wrappedValue), optionTitle: { $0.title },
                choose: { ringAppearance.wrappedValue = $0.rawValue })
            SpiraSettingsControlRow(L10n.Settings.backgroundBlur, subtitle: L10n.Settings.blurHelp,
                systemImage: "drop.halffull") {
                Text(L10n.Settings.blurPoints(Int(backgroundBlurRadius.wrappedValue)))
                    .font(.caption).monospacedDigit().foregroundStyle(SpiraColors.contentSecondary)
            } control: {
                VStack(spacing: 6) {
                    SpiraSlider(title: L10n.Settings.backgroundBlur, value: backgroundBlurRadius,
                        bounds: 0...AppPreference.maximumBackgroundBlur, step: 2)
                    HStack {
                        Text(L10n.Common.off)
                        Spacer()
                        Text(L10n.Settings.stronger)
                    }.font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                }
            }
        }
    }

}

/// Shared hand preferences update the Dial preview in the 3D canvas.
struct DialHandednessPreferenceRow: View {
    @Environment(\.dialPreferences) private var preferences
    var body: some View {
        SpiraSettingsSelectRow(title: L10n.Settings.dialHandedness,
            subtitle: L10n.Settings.dialHandednessHelp, systemImage: "hand.draw",
            options: DialHandedness.allCases,
            selected: DialHandedness(rawValue: preferences.handedness.wrappedValue),
            optionTitle: { $0.title }, choose: { preferences.handedness.wrappedValue = $0.rawValue })
    }
}

extension DialHandedness {
    var title: LocalizedStringResource {
        self == .right ? L10n.Settings.dialRightHand : L10n.Settings.dialLeftHand
    }
    var directionHelp: LocalizedStringResource {
        self == .right ? L10n.Settings.dialClockwiseHelp : L10n.Settings.dialCounterclockwiseHelp
    }
    var rotationSymbol: String { self == .right ? "rotate.right" : "rotate.left" }
}
