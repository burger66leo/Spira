import SwiftUI
import AppKit

/// An injected phase freezes the same production shader for comparable Preview frames.
private struct OnboardingVisualTimeKey: EnvironmentKey {
    static let defaultValue: TimeInterval? = nil
}
private struct OnboardingReduceMotionKey: EnvironmentKey {
    static let defaultValue: Bool? = nil
}
extension EnvironmentValues {
    var onboardingReduceMotionOverride: Bool? {
        get { self[OnboardingReduceMotionKey.self] }
        set { self[OnboardingReduceMotionKey.self] = newValue }
    }
    var onboardingVisualTime: TimeInterval? {
        get { self[OnboardingVisualTimeKey.self] }
        set { self[OnboardingVisualTimeKey.self] = newValue }
    }
}

/// One GPU field behind native, accessible content. No renderer, timer or input owner
/// survives the view; scheduling follows the native window rather than an absent SwiftUI Scene.
struct OnboardingVisualStage<Content: View>: View {
    let step: OnboardingPlan.Step
    var settled = false
    var blocked = false
    @ViewBuilder var content: (Double) -> Content
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.onboardingReduceMotionOverride) private var reduceMotionOverride
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }
    @Environment(\.trackpadPreviewRendering) private var previewRendering
    @Environment(\.onboardingVisualTime) private var fixedTime
    @State private var visible = false
    @State private var origin = Date()

    var body: some View {
        // Resolve once per view/appearance update, outside the frame callback.
        let palette = [SpiraColors.canvas, SpiraColors.surfaceElevated,
                       blocked ? SpiraColors.warningFill : SpiraColors.accentFill,
                       blocked ? SpiraColors.warningContainer : SpiraColors.accentContainer,
                       blocked ? SpiraColors.warningContainer : SpiraColors.successContainer,
                       SpiraColors.warningContainer].map {
            Color(nsColor: SpiraColors.resolved($0, dark: colorScheme == .dark))
        }
        return TimelineView(.animation(minimumInterval: 1 / 30,
            paused: !visible || reduceMotion || fixedTime != nil)) { context in
            let time = reduceMotion ? 0 : (fixedTime ?? context.date.timeIntervalSince(origin))
            let phase = reduceMotion ? 0 : time
            GeometryReader { geometry in
                ZStack {
                    Rectangle().fill(.white)
                        .colorEffect(ShaderLibrary.bundle(LocalizationContext.bundle).spiraOnboardingAtmosphere(
                            .float2(geometry.size), .float(Float(time)),
                            .float(Float(OnboardingPlan.Step.allCases.firstIndex(of: step) ?? 0)),
                            .float(colorScheme == .dark ? 1 : 0),
                            .float(settled ? 1 : 0), .float(blocked ? 1 : 0),
                            .color(palette[0]), .color(palette[1]), .color(palette[2]),
                            .color(palette[3]), .color(palette[4]), .color(palette[5])))
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: step)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: settled)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: blocked)
                        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
                    content(phase)
                }
            }
        }
        .background {
            if !previewRendering {
                OnboardingWindowVisibility { visible = $0 }
                    .frame(width: 0, height: 0)
            }
        }
        .onAppear { origin = Date(); if previewRendering { visible = true } }
        .onDisappear { visible = false }
    }
}

/// NSHostingView windows do not necessarily publish an active SwiftUI scene phase.
/// Observe their actual rendering visibility; Canvas/captures use the injected preview policy.
private struct OnboardingWindowVisibility: NSViewRepresentable {
    let changed: (Bool) -> Void
    func makeNSView(context: Context) -> VisibilityView { VisibilityView(changed: changed) }
    func updateNSView(_ view: VisibilityView, context: Context) { view.changed = changed }
    static func dismantleNSView(_ view: VisibilityView, coordinator: ()) { view.dispose() }

    final class VisibilityView: NSView {
        var changed: (Bool) -> Void
        private var observers: [NSObjectProtocol] = []
        init(changed: @escaping (Bool) -> Void) { self.changed = changed; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            if let window {
                observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                    object: window, queue: .main) { [weak self] _ in self?.publish() })
                observers.append(NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                    object: window, queue: .main) { [weak self] _ in self?.publish(closing: true) })
            }
            publish()
        }
        private func publish(closing: Bool = false) {
            let visible = !closing && TrackpadRenderingVisibility.shouldRender(preview: false,
                hasWindow: window != nil, windowVisible: window?.occlusionState.contains(.visible) == true,
                hidden: isHiddenOrHasHiddenAncestor)
            DispatchQueue.main.async { [weak self] in self?.changed(visible) }
        }
        func dispose() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []; changed = { _ in }
        }
    }
}

/// Presentation-only onboarding composition over the same model and Dial as Settings.
struct OnboardingGestureIllustration: View {
    let time: Double
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.onboardingReduceMotionOverride) private var reduceMotionOverride
    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    var body: some View {
        let demonstration = OnboardingDialDemonstration(time: time, reducedMotion: reduceMotion)
        return VStack(spacing: 0) {
            GeometryReader { geometry in
                let width = min(geometry.size.width, 620)
                ZStack {
                    TrackpadSurfaceView(snapshot: .init(gestures: [], selection: nil, stage: nil,
                        dialActions: [], isDialSelected: false, isDialEnabled: true,
                        debug: .init(fingers: demonstration.fingers, hasLiveContact: false),
                        contactStyle: .illustration), choose: { _ in })
                        .environment(\.trackpadDisplayOptions, .init(showControls: false, transparentBackground: true,
                            showContacts: true, showRegions: false, showStages: false))
                        .environment(\.trackpadTouchDisplayModel, nil)
                        .environment(\.trackpadResourceBundle, LocalizationContext.bundle)
                        .environment(\.trackpadReduceMotionOverride, reduceMotion)
                        .frame(width: width * 0.95, height: 350)
                        .position(x: width * 0.40, y: 182)
                    CommandRingInlineView(model: demonstration.ring)
                        .opacity(demonstration.frame.visibility)
                        .position(x: width * 0.78, y: 116)
                }
                .frame(width: width, height: geometry.size.height)
                .frame(maxWidth: .infinity)
            }
            .frame(height: 350)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(L10n.Onboarding.dialPreview))
        .accessibilityValue(Text(L10n.Onboarding.illustration))
    }
}

/// Reuses menu navigation without constructing a recognizer, provider or live configuration.
@MainActor struct OnboardingDialDemonstration {
    private static let dial = SpiraConfiguration.demo.resolvedDial(for: nil)
    let ring: CommandRingModel
    let frame: OnboardingDialFrame

    init(time: Double, reducedMotion: Bool = false) {
        frame = OnboardingDialFrame(time: time, reducedMotion: reducedMotion)
        let session = RingSession(dial: Self.dial)
        session.select(progress: frame.rotation)
        let ring = CommandRingModel()
        ring.presentation = RingPresentation(snapshot: session.snapshot)
        ring.reveal = frame.visibility
        self.ring = ring
    }

    var fingers: [Finger] {
        guard frame.visibility > 0 else { return [] }
        let calibration = TrackpadSurfaceCalibration.magicTrackpad
        let radius = 0.021
        let x = cos(frame.rotation + 0.35) * radius / Double(calibration.width)
        let y = sin(frame.rotation + 0.35) * radius / Double(calibration.depth)
        return [Finger(id: 1, x: 0.46 + x, y: 0.50 + y),
                Finger(id: 2, x: 0.46 - x, y: 0.50 - y)]
    }


}

struct OnboardingPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .padding(.horizontal, 22).padding(.vertical, 12)
            .foregroundStyle(enabled ? SpiraColors.onAccentFill : SpiraColors.contentSecondary)
            .background(enabled ? SpiraColors.accentFill : SpiraColors.surfaceMuted, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
