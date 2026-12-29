import SwiftUI
import SpiraExtensionKit

/// Trigger controls edit the same validated contract exposed to developer clients.
struct GestureTriggerSettingsView: View {
    let binding: GestureBinding
    let actions: [SpiraAction]
    var editableBehavior = true
    enum Scope { case all, zones, effects, activation }
    var scope: Scope = .all
    var chooseAction: (String?) -> Void = { _ in }
    var prepareTap: (GestureBinding) -> Void = { _ in }
    let apply: (GestureTriggerConfiguration, Double) -> Void
    private enum Style: Hashable { case tap, partitioned }
    private var trigger: GestureTriggerConfiguration { binding.triggerConfiguration }
    private var style: Style { trigger.tapZones == nil ? .tap : .partitioned }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if scope == .all {
                if trigger.activation == .motion { motionRows }
                else { styleRow(options: [.tap, .partitioned]) }
            } else if scope == .zones && trigger.activation == .tap {
                styleRow(options: [.tap, .partitioned])
            } else if scope == .activation && trigger.activation == .motion {
                motionRows
            }
            if trigger.activation == .tap {
                if scope == .all || scope == .activation { coverageRow }
                if scope == .all || scope == .zones, let zones = trigger.tapZones {
                    if editableBehavior {
                        SpiraSettingsSelectRow(title: L10n.Settings.triggerTapZoneCount, systemImage: "rectangle.split.3x1",
                            options: [1, 2, 3, 4, 5], selected: zones.count, optionTitle: { L10n.Settings.zoneCount($0) }) { count in
                                var next = trigger; next.tapZones = makeZones(count: count, trigger: next, actionID: zones[0].actionID)
                                apply(next, binding.armingSeconds)
                            }
                    } else {
                        SpiraSettingsRow(L10n.Settings.triggerTapZoneCount, systemImage: "rectangle.split.3x1") {
                            Text(L10n.Settings.zoneCount(zones.count)).foregroundStyle(SpiraColors.contentSecondary)
                        }
                    }
                }
                if scope == .all || scope == .effects {
                    if let zones = trigger.tapZones {
                        ForEach(zones.indices, id: \.self) { index in
                            actionRow(title: L10n.Settings.zoneNumber(index + 1), actionID: zones[index].actionID, zoneID: zones[index].id) { id in
                                var next = trigger; next.tapZones?[index].actionID = id; apply(next, binding.armingSeconds)
                            }
                        }
                    } else {
                        actionRow(title: L10n.Settings.triggerTapAction, actionID: trigger.tapActionID) { id in
                            var next = trigger; next.tapActionID = id; apply(next, binding.armingSeconds)
                        }
                    }
                    Text(L10n.Settings.triggerTapHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                }
            } else if trigger.reference == .contact && (scope == .all || scope == .activation) {
                Text(L10n.Settings.triggerMotionHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            }
        }
    }
    private var motionRows: some View {
        let current = MotionTriggerChoice(trigger: trigger)
        let choices = MotionTriggerChoice.supported(by: binding)
        let coverageOptions = Array(Set(choices.map { $0.trigger.coverage.rawValue })).sorted()
        let originOptions = choices.filter { $0.trigger.coverage == trigger.coverage }
        return VStack(alignment: .leading, spacing: 12) {
            SpiraSettingsRow(L10n.Settings.inputSettings, systemImage: "hand.draw") {
                Text(L10n.Settings.inputEdge).foregroundStyle(SpiraColors.contentSecondary)
            }
            if editableBehavior && coverageOptions.count > 1 {
                SpiraSettingsSelectRow(title: L10n.Settings.triggerCoverage, systemImage: "rectangle.dashed",
                    options: coverageOptions, selected: trigger.coverage.rawValue,
                    optionTitle: { $0 == "region" ? L10n.Settings.triggerSelectedRegion : L10n.Settings.triggerEntireEdge }) { raw in
                        guard let choice = choices.first(where: { $0.trigger.coverage.rawValue == raw && $0.trigger.reference == trigger.reference })
                            ?? choices.first(where: { $0.trigger.coverage.rawValue == raw }) else { return }
                        selectMotion(choice)
                    }
            } else {
                SpiraSettingsRow(L10n.Settings.triggerCoverage, systemImage: "rectangle.dashed") {
                    Text(trigger.coverage == .region ? L10n.Settings.triggerSelectedRegion : L10n.Settings.triggerEntireEdge)
                        .foregroundStyle(SpiraColors.contentSecondary)
                }
            }
            if editableBehavior && originOptions.count > 1 {
                SpiraSettingsSelectRow(title: L10n.Settings.motionOrigin, systemImage: "dot.scope",
                    options: originOptions, selected: current,
                    optionTitle: { $0 == .regionFixed ? L10n.Settings.originFixed : L10n.Settings.originContact }, choose: selectMotion)
            } else {
                SpiraSettingsRow(L10n.Settings.motionOrigin, systemImage: "dot.scope") {
                    Text(trigger.reference == .fixed ? L10n.Settings.originFixed : L10n.Settings.originContact)
                        .foregroundStyle(SpiraColors.contentSecondary)
                }
            }
        }
    }
    private func selectMotion(_ choice: MotionTriggerChoice) {
        guard let next = try? choice.applying(to: binding) else { return }
        apply(next.triggerConfiguration, next.armingSeconds)
    }
    @ViewBuilder private func styleRow(options: [Style]) -> some View {
        if editableBehavior {
            SpiraSettingsSelectRow(title: L10n.Settings.tapZoneLayout, systemImage: "hand.point.up.left",
                options: options, selected: style, optionTitle: { $0 == .tap ? L10n.Settings.singleTapZone : L10n.Settings.multipleTapZones }, choose: select)
        } else {
            SpiraSettingsRow(L10n.Settings.tapZoneLayout, systemImage: "hand.point.up.left") {
                Text(style == .tap ? L10n.Settings.singleTapZone : L10n.Settings.multipleTapZones).foregroundStyle(SpiraColors.contentSecondary)
            }
        }
    }
    @ViewBuilder private var coverageRow: some View {
        if editableBehavior {
            SpiraSettingsSelectRow(title: L10n.Settings.triggerCoverage, systemImage: "rectangle.dashed",
                options: [GestureTriggerConfiguration.Coverage.region, .wholeEdge], selected: trigger.coverage,
                optionTitle: { $0 == .region ? L10n.Settings.triggerSelectedRegion : L10n.Settings.triggerEntireEdge }) { coverage in
                    var next = trigger; next.coverage = coverage
                    if let zones = next.tapZones { next.tapZones = makeZones(count: zones.count, trigger: next, actionID: zones[0].actionID) }
                    apply(next, binding.armingSeconds)
                }
        } else {
            SpiraSettingsRow(L10n.Settings.triggerCoverage, systemImage: "rectangle.dashed") {
                Text(trigger.coverage == .region ? L10n.Settings.triggerSelectedRegion : L10n.Settings.triggerEntireEdge)
                    .foregroundStyle(SpiraColors.contentSecondary)
            }
        }
    }
    private func select(_ style: Style) {
        guard style != self.style else { return }
        var next = trigger; next.tapActionID = nil; next.tapZones = nil
        let id = trigger.tapActionID ?? trigger.tapZones?.first?.actionID ?? "pending.tap"
        next.activation = .tap
        if style == .tap { next.tapActionID = id }
        else { next.tapZones = makeZones(count: 3, trigger: next, actionID: id) }
        var prepared = binding; prepared.triggerConfiguration = next
        prepared.armingSeconds = min(binding.armingSeconds, next.tapMaximumDuration)
        prepareTap(prepared)
    }
    private func makeZones(count: Int, trigger: GestureTriggerConfiguration, actionID: String) -> [GestureTriggerZone] {
        var candidate = binding; candidate.triggerConfiguration = trigger
        let rect = candidate.activationRect
        let lower = binding.axis == .horizontal ? rect.x : rect.y
        let span = binding.axis == .horizontal ? rect.width : rect.height
        return (0..<count).map { index in
            .init(id: "tap-\(index + 1)", lower: lower + span * Double(index) / Double(count),
                  upper: lower + span * Double(index + 1) / Double(count), actionID: actionID)
        }
    }
    private func actionRow(title: LocalizedStringResource, actionID: String?, zoneID: String? = nil, select: @escaping (String) -> Void) -> some View {
        SpiraSettingsRow(title, systemImage: "hand.tap") {
            if editableBehavior {
            Button { chooseAction(zoneID) } label: {
                SpiraSettingsSelectionLabel {
                    if let action = actions.first(where: { $0.id == actionID }) { SpiraNameText(action) }
                    else { Text(L10n.Settings.chooseActionEffect) }
                }
            }.buttonStyle(.plain).help(L10n.Settings.editActionSettings)
            } else if let action = actions.first(where: { $0.id == actionID }) {
                SpiraNameText(action).foregroundStyle(SpiraColors.contentSecondary)
            } else { Text(L10n.Settings.notConfigured) }
        }
    }
}

#if DEBUG
private struct GestureTriggerCanvasPreview: View {
    @State private var binding: GestureBinding = {
        var value = SpiraConfiguration.demo.defaultProfile.gestureBindings.last!
        value.triggerConfiguration = .init(coverage: .wholeEdge, reference: .contact)
        value.armingSeconds = 0.15
        return value
    }()
    var body: some View {
        GestureTriggerSettingsView(binding: binding, actions: SpiraConfiguration.demo.actions) { trigger, arming in
            var next = binding; next.armingSeconds = arming
            if let edited = try? GestureParameterMutation.applyingTrigger(trigger, to: next) { binding = edited }
        }.padding(20).frame(width: 430).background(SpiraColors.surface)
    }
}
#Preview("Trigger choices · Memory only") { GestureTriggerCanvasPreview() }
#endif

#if DEBUG
#Preview("Region choices · Detail width") {
    @Previewable @State var size = GestureRegionSize.medium
    SpiraSettingsSelectRow(title: L10n.Settings.triggerDepth, systemImage: "hand.point.up.left",
        options: GestureRegionSize.allCases, selected: size, optionTitle: { $0.title }) { size = $0 }
        .padding(20).frame(width: 330).background(SpiraColors.surface)
}
#endif

/// Both edge and Dial details use the same navigation order and explicit scope labels.
struct InteractionSettingsNavigation: View {
    let presentation: InteractionSettingsPresentation
    let select: (InteractionSettingsPresentation.Page) -> Void
    var body: some View {
        SpiraSettingsSection(style: .navigation) {
            VStack(spacing: 0) {
                ForEach(presentation.pages, id: \.self) { page in
                    SpiraSettingsNavigationRow(presentation.title(for: page),
                        subtitle: presentation.scope(of: page) == .allApps ? L10n.Settings.dialSharedPreferences : nil,
                        systemImage: page.icon) { select(page) }
                }
            }
        }
    }
}

struct InteractionSettingsOperationSummary: View {
    let presentation: InteractionSettingsPresentation
    var body: some View {
        SpiraSettingsRow(L10n.Settings.operationMethod, systemImage: "hand.draw") {
            Text(presentation.title).foregroundStyle(SpiraColors.contentSecondary)
        }
    }
}

/// Structural edits stay local until an acknowledged save; rejection keeps the review open.
struct OperationChangeReview: View {
    let binding: GestureBinding
    let actions: [SpiraAction]
    private var presentation: InteractionSettingsPresentation { .init(binding: binding, actions: actions) }
    let apply: () async -> Bool
    let close: () -> Void
    @State private var submission = SettingsSubmissionLifecycle()
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(L10n.Settings.operationReview).font(.headline)
            InteractionSettingsOperationSummary(presentation: presentation)
            if presentation.kind == .regions || presentation.kind == .tap {
                SpiraSettingsRow(L10n.Settings.zones, systemImage: "rectangle.split.3x1") {
                    Text(L10n.Settings.zoneCount(presentation.kind == .regions ? binding.stageCount : binding.triggerConfiguration.tapZones?.count ?? 1))
                }
            }
            SpiraSettingsRow(L10n.Settings.triggerCoverage, systemImage: "rectangle.dashed") {
                Text(binding.triggerConfiguration.coverage == .region ? L10n.Settings.triggerSelectedRegion : L10n.Settings.triggerEntireEdge)
            }
            Text(L10n.Settings.operationReviewHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            if submission.rejected { Text(L10n.Settings.rejectedChange).foregroundStyle(SpiraColors.warningContent) }
            HStack {
                Button(L10n.Common.cancel, action: close)
                Spacer()
                Button(L10n.Common.save) { submission.submit(apply: apply, finished: close) }.keyboardShortcut(.defaultAction)
            }.disabled(submission.isSaving)
        }.padding(24).frame(width: 430)
        .interactiveDismissDisabled(submission.isSaving)
        .onAppear { submission.enter() }.onDisappear { submission.leave() }
    }
}

#if DEBUG
private struct SharedInteractionSettingsCanvas: View {
    @State private var selected = 0
    private var presentations: [InteractionSettingsPresentation] {
        let config = SpiraConfiguration.demo
        var binding = config.defaultProfile.gestureBindings[0]
        let regions = InteractionSettingsPresentation(binding: binding, actions: config.actions)
        binding.interaction = .continuous(.init()); binding.editingPolicy = .unrestricted
        let value = InteractionSettingsPresentation(binding: binding)
        binding.interaction = .shuttle(.init(reverseActionID: "reverse", stopActionID: "stop", forwardActionID: "forward")); binding.editingPolicy = .unrestricted
        binding.triggerConfiguration = .init(coverage: .wholeEdge, reference: .contact)
        return [regions, value, .init(binding: binding), .init(resolved: config.resolvedDial(for: nil).resolved())]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Picker(selection: $selected) {
                ForEach(presentations.indices, id: \.self) { index in
                    Text(presentations[index].title).tag(index)
                }
            } label: { Text(L10n.Settings.operationMethod) }
            InteractionSettingsOperationSummary(presentation: presentations[selected])
            InteractionSettingsNavigation(presentation: presentations[selected], select: { _ in })
        }.padding(20).frame(width: 400).background(SpiraColors.canvas)
    }
}
#Preview("Shared settings · Four families · Memory only") { SharedInteractionSettingsCanvas() }
#endif
