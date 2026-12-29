import SwiftUI

extension EnvironmentValues {
    @Entry var dialPreviewLifetime: FeedbackPreviewLifetime? = nil
}

/// A passive Dial opens at the projected 3D control anchor. It never executes Actions.
struct TrackpadDialPreview: View {
    @Environment(\.dialPreferences) private var preferences
    @Environment(\.dialPreviewLifetime) private var lifetime
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.trackpadReduceMotionOverride) private var reduceMotionOverride
    #if DEBUG
    @Environment(\.trackpadDialRenderingComparison) private var comparison
    #endif
    let actions: [SpiraAction]
    var selectAction: (String?) -> Void = { _ in }
    @State private var model = CommandRingModel()
    @State private var visible = false
    @State private var rotation = 0.0
    @State private var previousAngle: Double?

    private var handedness: DialHandedness { DialHandedness(rawValue: preferences.handedness.wrappedValue) ?? .right }
    private var reduced: Bool { reduceMotionOverride ?? reduceMotion }
    private var backdrop: FeedbackBackdropStyle {
        var value = FeedbackBackdropStyle.dial
        value.radius = preferences.backgroundBlurRadius.wrappedValue
        return value
    }
    private func refresh() {
        model.appearance = RingAppearance(rawValue: preferences.ringAppearance.wrappedValue) ?? .balanced
        let session = RingSession(dial: .init(configuration: .init(actionIDs: actions.map(\.id)), actions: actions),
            sensitivity: preferences.rotationSensitivity.wrappedValue, handedness: handedness)
        session.select(progress: rotation)
        model.presentation = .init(snapshot: session.snapshot)
    }
    private func select(_ position: Int) {
        let travel = Double(position) / Double(max(1, actions.count))
        rotation = position == 0 ? 0 : -handedness.rotationSign * (RotationSettings.activationRadians
            + travel * RotationSettings.referenceTravelRadians / RotationSettings.clamped(preferences.rotationSensitivity.wrappedValue))
        refresh()
        selectAction(position == 0 ? nil : actions[position - 1].id)
    }
    private var usesNativePanel: Bool {
        #if DEBUG
        comparison != .embedded
        #else
        true
        #endif
    }
    private var ringSurface: some View {
        // Match the selected native comparison: active glass without a focus backdrop.
        CommandRingView(model: model, backdropContext: .none, backdrop: backdrop)
            .environment(\.controlActiveState, .active)
    }
    var body: some View {
        let plan = model.plan(backdrop: backdrop)
        ZStack {
            if usesNativePanel {
                GeometryReader { geometry in
                    let frame = geometry.frame(in: .global)
                    FeedbackNativePreview(presented: visible, plan: plan,
                        anchorInContent: CGPoint(x: frame.midX, y: frame.midY),
                        dialLifetime: lifetime) { ringSurface }
                }
                .frame(width: plan.canvas.canvasSize.width, height: plan.canvas.canvasSize.height)
                .allowsHitTesting(false)
            } else { ringSurface }
            ForEach(0..<(model.presentation.items.count + 1), id: \.self) { position in
                Button { select(position) } label: {
                    Circle().fill(.clear).frame(width: model.appearance.bubbleDiameter, height: model.appearance.bubbleDiameter)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(position == 0 ? Text(L10n.Common.cancel)
                    : Text(verbatim: model.presentation.items[position - 1].action.displayName))
                .position(TrackpadDialPreviewLayout.slot(position, model: model, plan: plan))
            }
        }
        .frame(width: plan.canvas.canvasSize.width, height: plan.canvas.canvasSize.height)
        .opacity(visible ? 1 : 0)
        .allowsHitTesting(visible)
        .accessibilityHidden(!visible)
        // A recognized rotation drag takes precedence over the bubble buttons.
        .highPriorityGesture(DragGesture(minimumDistance: 3).onChanged { value in
            let center = TrackpadDialPreviewLayout.anchor(plan)
            let dx = value.location.x - center.x, dy = value.location.y - center.y
            guard hypot(dx, dy) > 20 else { previousAngle = nil; return }
            let angle = atan2(dy, dx)
            if let previousAngle {
                rotation -= TrackpadDialPreviewLayout.angleDelta(from: previousAngle, to: angle)
                refresh()
            }
            previousAngle = angle
        }.onEnded { _ in previousAngle = nil })
        .onChange(of: actions) { _, _ in refresh() }
        .onChange(of: preferences.handedness.wrappedValue) { _, _ in
            // Keep the same logical selection when comparing both hands.
            rotation *= -1; previousAngle = nil; refresh()
        }
        .onChange(of: preferences.ringAppearance.wrappedValue) { _, _ in refresh() }
        .onChange(of: preferences.rotationSensitivity.wrappedValue) { _, _ in refresh() }
        .task {
            refresh()
            model.reveal = 0
            visible = true
            do { try await Task.sleep(for: .seconds(RingMotion.revealDelay)) } catch { return }
            withAnimation(reduced ? nil : .spring(response: RingMotion.springResponse, dampingFraction: RingMotion.springDamping)) {
                model.reveal = 1
            }
        }
    }
}

/// Screen-space controls stay upright and anchored to the perspective-projected pivot.
enum TrackpadDialPreviewLayout {
    static func anchor(_ plan: FeedbackPresentationPlan) -> CGPoint {
        CGPoint(x: plan.canvas.contentOrigin.x + plan.component.interactionAnchor.x,
                y: plan.canvas.contentOrigin.y + plan.component.interactionAnchor.y)
    }
    @MainActor static func slot(_ position: Int, model: CommandRingModel, plan: FeedbackPresentationPlan) -> CGPoint {
        let point = BubbleLayout.point(for: Double(position), reveal: model.reveal, appearance: model.appearance,
            actionCount: model.presentation.items.count, handedness: model.presentation.handedness)
        return CGPoint(x: point.x + plan.canvas.contentOrigin.x, y: point.y + plan.canvas.contentOrigin.y)
    }
    static func angleDelta(from previous: Double, to current: Double) -> Double {
        atan2(sin(current - previous), cos(current - previous))
    }
}

#if DEBUG
/// Debug-only hosting comparison; nil uses the selected native-panel composition.
enum TrackpadDialRenderingMode: String, CaseIterable, Identifiable {
    case embedded, nativePanel
    var id: Self { self }
}
private struct TrackpadDialRenderingComparisonKey: EnvironmentKey {
    static let defaultValue: TrackpadDialRenderingMode? = nil
}
extension EnvironmentValues {
    var trackpadDialRenderingComparison: TrackpadDialRenderingMode? {
        get { self[TrackpadDialRenderingComparisonKey.self] }
        set { self[TrackpadDialRenderingComparisonKey.self] = newValue }
    }
}

/// One persistent scene keeps model, camera, size and pivot identical when switching hosts.
struct TrackpadDialRenderingComparison: View {
    @State private var rendering: TrackpadDialRenderingMode
    static let size = CGSize(width: 900, height: 760)
    init(rendering: TrackpadDialRenderingMode = .embedded) {
        _rendering = State(initialValue: rendering)
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(verbatim: "Dial glass · same scene / same size / no backdrop")
                    .font(.headline)
                Spacer()
                Picker(selection: $rendering) {
                    Text(verbatim: "A · Embedded").tag(TrackpadDialRenderingMode.embedded)
                    Text(verbatim: "B · Native panel").tag(TrackpadDialRenderingMode.nativePanel)
                } label: { Text(verbatim: "Render host") }
                    .pickerStyle(.segmented).frame(width: 280)
            }.padding(20)
            Spacer(minLength: 0)
            TrackpadConfigurationView(gestures: SpiraConfiguration.demo.defaultProfile.gestureBindings,
                selection: nil, stage: nil, select: { _ in },
                dialActions: SpiraConfiguration.demo.resolvedDial(for: nil).actions, isDialSelected: true)
                .environment(\.trackpadDialRenderingComparison, rendering)
                .environment(\.trackpadReduceMotionOverride, true)
                .frame(width: 800, height: 650)
            Spacer(minLength: 0)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(SpiraColors.canvas)
    }
}

#Preview("Dial · Embedded vs native · Same 3D scene") {
    TrackpadDialRenderingComparison()
}

#Preview("Dial · 3D scene · Expanded") {
    TrackpadConfigurationView(gestures: SpiraConfiguration.demo.defaultProfile.gestureBindings,
        selection: nil, stage: nil, select: { _ in },
        dialActions: SpiraConfiguration.demo.resolvedDial(for: nil).actions, isDialSelected: true)
        .frame(width: 800, height: 650).background(SpiraColors.canvas)
}
#endif
