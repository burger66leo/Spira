import SwiftUI
import SpiraExtensionKit

private struct ValueMappingRangeSettingsView: View {
    let mapping: ExtensionValueMapping
    let policy: ExtensionValueMappingPolicy
    let apply: (ExtensionValueMapping) -> Void

    private func change(_ edit: (inout ExtensionValueMapping) -> Void) {
        var next = mapping; edit(&next)
        apply(next)
    }
    private var editing: ValueMappingEditingDescription {
        GesturePreferenceRegistry.mapping(mapping, policy: policy)
    }
    private func rangeRow(_ title: LocalizedStringResource, key: WritableKeyPath<ExtensionValueMapping, Double>) -> some View {
        SpiraSettingsControlRow(title, systemImage: key == \.minimum ? "minus.circle" : "plus.circle") {
            Text(mapping[keyPath: key], format: .percent.precision(.fractionLength(0)))
                .monospacedDigit().foregroundStyle(SpiraColors.contentSecondary)
        } control: {
            let lower = editing.allowedMinimum
            let upper = editing.allowedMaximum
            SpiraSlider(title: title, value: Binding(get: { mapping[keyPath: key] }, set: { value in change { $0[keyPath: key] = value } }),
                bounds: lower...upper, step: 0.01)
        }.disabled(!editing.range.canEdit)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: GestureDetailMetrics.contentSpacing) {
            rangeRow(L10n.Settings.valueMinimum, key: \.minimum)
            rangeRow(L10n.Settings.valueMaximum, key: \.maximum)
            if let constraints = policy.constraints {
                HStack {
                    Text(L10n.Settings.allowedValueRange)
                    Text(constraints.minimum ?? 0, format: .percent.precision(.fractionLength(0...2)))
                    Text(verbatim: "–")
                    Text(constraints.maximum ?? 1, format: .percent.precision(.fractionLength(0...2)))
                }.font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            }
            if !editing.range.canEdit { Text(editing.range.reason.resource).font(.caption).foregroundStyle(SpiraColors.contentSecondary) }
        }
    }
}

/// One destination for smooth control bounds and author recommendations.
struct ValueMappingSettingsView: View {
    let mapping: ExtensionValueMapping
    let policy: ExtensionValueMappingPolicy
    let apply: (ExtensionValueMapping) async -> Bool
    var presets: [ExtensionValueMappingPreset] = []
    var templateDefault: ExtensionValueMapping?
    @State private var rejection: LocalizedStringResource?
    @State private var submission = SettingsSubmissionLifecycle()

    private func applyCandidate(_ candidate: ExtensionValueMapping) {
        let state = GesturePreferenceRegistry.mappingState(from: mapping, to: candidate, policy: policy)
        guard state.canEdit else { rejection = state.reason.resource; return }
        rejection = nil
        submission.submit(apply: { await apply(candidate) }, finished: {})
    }

    var body: some View {
        SpiraSettingsSection {
            VStack(alignment: .leading, spacing: GestureDetailMetrics.contentSpacing) {
                if !presets.isEmpty {
                    SpiraSettingsRow(L10n.Settings.valueRecommendations, systemImage: "sparkles") {
                        SpiraSettingsMenu(title: L10n.Settings.valueRecommendations,
                            options: Array(presets.indices), selected: presets.firstIndex { $0.valueMapping == mapping },
                            optionLabel: { index in
                                Text(verbatim: GestureSourceAdapter.localized(presets[index].title,
                                    locale: LocalizationContext.locale.identifier))
                            }, isOptionEnabled: { index in
                                GesturePreferenceRegistry.mappingState(from: mapping,
                                    to: presets[index].valueMapping, policy: policy).canEdit
                            }) { index in applyCandidate(presets[index].valueMapping) }
                    }
                }
                ValueMappingRangeSettingsView(mapping: mapping, policy: policy, apply: applyCandidate)
                if let templateDefault, templateDefault != mapping {
                    Button(L10n.Settings.valueMappingReset) { applyCandidate(templateDefault) }
                        .disabled(!GesturePreferenceRegistry.mapping(mapping, defaultValue: templateDefault,
                            policy: policy, presets: presets).reset.canEdit)
                }
                if let rejection { Text(rejection).font(.caption).foregroundStyle(SpiraColors.warningContent) }
                else if submission.rejected { Text(L10n.Settings.rejectedChange).font(.caption).foregroundStyle(SpiraColors.warningContent) }
            }
        }
        .onAppear { submission.enter() }
        .onDisappear { submission.leave() }
    }
}


#if DEBUG
#Preview("Value range") {
    @Previewable @State var mapping = ExtensionValueMapping(minimum: 0.2, maximum: 0.6)
    ValueMappingSettingsView(mapping: mapping, policy: .init(), apply: {
        guard $0.diagnostics().isEmpty else { return false }; mapping = $0; return true
    }).padding(20).frame(width: 370)
}
#endif

// SDK reasons remain semantic codes; only presentation resolves localized resources.
extension GesturePreferenceEditReason {
    var resource: LocalizedStringResource {
        switch self {
        case .editable: L10n.Settings.preferenceEditable
        case .templateFixed: L10n.Settings.valueMappingLocked
        case .constrained: L10n.Settings.preferenceConstrained
        case .invalidValue: L10n.Settings.valueMappingRejected
        case .notApplicable: L10n.Settings.preferenceNotApplicable
        }
    }
}
