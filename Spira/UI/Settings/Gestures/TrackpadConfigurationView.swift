import SwiftUI

struct TrackpadConfigurationView: View {
    let gestures: [GestureBinding]
    let selection: GestureBinding?
    let stage: GestureStageSelection?
    let select: (GestureBinding) -> Void
    var dialActions: [SpiraAction] = []
    var isDialSelected = false
    var isDialEnabled = true
    var selectStage: (GestureStageSelection?) -> Void = { _ in }
    var selectDial: () -> Void = {}
    var actions: [SpiraAction] = []
    var selectDialAction: (String?) -> Void = { _ in }

    var body: some View {
        TrackpadSurfaceView(snapshot: .init(gestures: gestures, selection: selection, stage: stage,
            dialActions: dialActions, isDialSelected: isDialSelected, isDialEnabled: isDialEnabled, actions: actions), selectStage: selectStage, choose: { choice in
                switch choice {
                case .edge(let id): if let binding = gestures.first(where: { $0.id == id }) { select(binding) }
                case .dial: selectDial()
                }
            }, selectDialAction: selectDialAction)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}


#if DEBUG
#Preview("Trackpad · Stage 2") {
    let profile = SettingsCanvasFixtures.profile
    TrackpadConfigurationView(gestures: profile.gestureBindings,
        selection: profile.gestureBindings.first, stage: .init(index: 1, negative: false), select: { _ in })
        .padding(32).frame(width: 600, height: 460)
        .background(SpiraColors.canvas)
}

/// Memory-only controls for adjusting the selection reveal and edge placement in Canvas.
private struct TrackpadGestureStylePreview: View {
    @State private var selectedID: String?
    @State private var stage: GestureStageSelection?
    @State private var dialSelected = false
    @State private var tuning = TrackpadPresentationTuning.standard
    @State private var reduceMotion = false
    @State private var depth = EdgeActivationRegion.standardDepth
    @State private var length = 0.20
    @State private var mode = GestureMode.discrete
    private let configuration = SpiraConfiguration.demo

    private var gestures: [GestureBinding] {
        configuration.defaultProfile.gestureBindings.map { original in
            var binding = original
            binding.triggerSize = .init(depth: depth, length: length)
            if binding.mode != mode {
                binding.interaction = mode == .continuous ? .continuous(.init()) : .staged([])
                binding.editingPolicy = .unrestricted
                binding.tuning = ContinuousControlTuning.defaults(for: binding.interaction)
            }
            if mode == .discrete && binding.stageCount == 0 {
                binding = try! GestureCustomMutation.settingStageCount(3, in: binding)
            }
            return binding
        }
    }
    private var selected: GestureBinding? { gestures.first { $0.id == selectedID } }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                ForEach(gestures) { binding in
                    Button { select(binding.id) } label: { Text(binding.startRegion.title) }
                }
                Button { select(nil) } label: { Image(systemName: "xmark.circle") }
                    .help(Text(L10n.Settings.clearSelection))
                Spacer()
                if let selected, selected.mode == .discrete {
                    SpiraSettingsMenu(title: L10n.Settings.previewStage, options: Array(0..<selected.stageCount),
                        selected: stage?.index, optionLabel: { Text(L10n.Settings.zoneNumber($0 + 1)) },
                        choose: { stage = .init(index: $0, negative: false) })
                }
            }
            HStack {
                SpiraSettingsMenu(title: L10n.Settings.triggerDepth, options: EdgeActivationRegion.depthOptions,
                    selected: depth, optionLabel: { Text($0, format: .percent) }, choose: { depth = $0 })
                SpiraSettingsMenu(title: L10n.Settings.triggerLength, options: EdgeActivationRegion.spanOptions,
                    selected: length, optionLabel: { Text($0, format: .percent) }, choose: { length = $0 })
                SpiraSettingsSelectRow(title: L10n.Settings.mode, systemImage: "hand.draw",
                    options: [GestureMode.discrete, .continuous], selected: mode,
                    optionTitle: { $0 == .discrete ? L10n.Settings.zones : L10n.Settings.continuous }, choose: { mode = $0 })
            }
            HStack {
                Text(L10n.Settings.edgeInset)
                SpiraSlider(title: L10n.Settings.edgeInset, value: $tuning.edgeInsetMillimeters, bounds: 0...3, step: 0.25)
                    .frame(width: 180)
                Text(tuning.edgeInsetMillimeters, format: .number.precision(.fractionLength(2)))
                    .monospacedDigit()
                Spacer()
                Toggle(isOn: $reduceMotion) { Text(L10n.Settings.previewReduceMotion) }
            }.font(.caption)
            TrackpadConfigurationView(gestures: gestures, selection: selected, stage: stage,
                select: { select($0.id) }, dialActions: configuration.resolvedDial(for: nil).actions,
                isDialSelected: dialSelected, selectStage: { stage = $0 }, selectDial: { selectedID = nil; dialSelected = true })
                .environment(\.trackpadPresentationTuning, tuning)
                .environment(\.trackpadReduceMotionOverride, reduceMotion)
        }
        .padding(16).frame(width: 800, height: 600)
        .background(SpiraColors.canvas).foregroundStyle(SpiraColors.contentPrimary)
    }

    private func select(_ id: String?) {
        selectedID = id
        stage = nil
        dialSelected = false
    }
}

#Preview("Trackpad · Geometry & Selection · Light") {
    TrackpadGestureStylePreview().preferredColorScheme(.light)
}

#Preview("Trackpad · Geometry & Selection · Dark") {
    TrackpadGestureStylePreview().preferredColorScheme(.dark)
}
#endif
