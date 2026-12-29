import SwiftUI

private struct TrackpadTouchDisplayKey: EnvironmentKey { static let defaultValue: TrackpadTouchDisplayModel? = nil }
extension EnvironmentValues {
    var trackpadTouchDisplayModel: TrackpadTouchDisplayModel? {
        get { self[TrackpadTouchDisplayKey.self] }
        set { self[TrackpadTouchDisplayKey.self] = newValue }
    }
}


private struct TrackpadResourceBundleKey: EnvironmentKey {
    static let defaultValue = Bundle.main
}
private struct TrackpadPreviewRenderingKey: EnvironmentKey {
    static let defaultValue = RuntimeEnvironment.isPreviewHost
}
private struct TrackpadTuningKey: EnvironmentKey {
    static let defaultValue = TrackpadPresentationTuning.standard
}
private struct TrackpadReduceMotionOverrideKey: EnvironmentKey {
    static let defaultValue: Bool? = nil
}
extension EnvironmentValues {
    var trackpadPreviewRendering: Bool {
        get { self[TrackpadPreviewRenderingKey.self] }
        set { self[TrackpadPreviewRenderingKey.self] = newValue }
    }
    var trackpadPresentationTuning: TrackpadPresentationTuning {
        get { self[TrackpadTuningKey.self] }
        set { self[TrackpadTuningKey.self] = newValue }
    }
    var trackpadReduceMotionOverride: Bool? {
        get { self[TrackpadReduceMotionOverrideKey.self] }
        set { self[TrackpadReduceMotionOverrideKey.self] = newValue }
    }
    var trackpadResourceBundle: Bundle {
        get { self[TrackpadResourceBundleKey.self] }
        set { self[TrackpadResourceBundleKey.self] = newValue }
    }
}

struct TrackpadSurfaceView: View {
    @Environment(\.trackpadDisplayOptions) private var displayOptions
    @Environment(\.trackpadTouchDisplayModel) private var touchDisplayModel
    @Environment(\.trackpadPresentationTuning) private var tuning
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.trackpadReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.trackpadResourceBundle) private var bundle
    @Environment(\.trackpadPreviewRendering) private var previewRendering
    @State private var controller = TrackpadSceneController()
    let snapshot: TrackpadPresentationSnapshot
    @State private var highlightedZoneID: String?
    @State private var highlightVisible = false
    @State private var highlightToken: UUID?
    var selectStage: (GestureStageSelection?) -> Void = { _ in }
    let choose: (TrackpadSelection) -> Void
    var selectDialAction: (String?) -> Void = { _ in }
    var contactConfirmed = false
    var confirmationOpacity = 0.4

    private var displaySnapshot: TrackpadPresentationSnapshot {
        let diagnostic = displayOptions.diagnosticSnapshot
            ?? (touchDisplayModel?.isObserving == true ? touchDisplayModel?.snapshot : nil)
        var value = snapshot.resolvedForDisplay(diagnostic: diagnostic,
            showContacts: displayOptions.showContacts, showRegions: displayOptions.showRegions,
            showStages: displayOptions.showStages)
        value.contactConfirmed = contactConfirmed
        value.confirmationOpacity = confirmationOpacity
        return value
    }
    var body: some View {
        GeometryReader { geometry in
            let stageSize = TrackpadCanvasLayout.size(in: geometry.size)
            TrackpadRealityHost(controller: controller, modelReady: controller.state == .ready,
                    snapshot: displaySnapshot, bundle: bundle, preview: previewRendering,
                    dark: colorScheme == .dark, reduceMotion: (reduceMotionOverride ?? reduceMotion), tuning: tuning, transparentBackground: displayOptions.transparentBackground, onVisibility: { touchDisplayModel?.setVisible($0) })
                .allowsHitTesting(false).accessibilityHidden(true)
                .frame(width: stageSize.width, height: stageSize.height)
                .overlay(alignment: .topLeading) {
                if controller.state == .ready {
                    ZStack(alignment: .topLeading) {
                        TrackpadBandsOverlay(projection: controller.projection, highlightedZoneID: highlightedZoneID, highlightOpacity: highlightVisible ? 1 : 0)
                            .allowsHitTesting(false).accessibilityHidden(true)
                        if displayOptions.showControls {
                            TrackpadZoneInteractionOverlay(projection: controller.projection) { zone in
                                highlightedZoneID = zone.id; highlightVisible = true; highlightToken = UUID()
                                if let selection = zone.stageSelection { selectStage(selection) }
                            }
                            TrackpadControlsOverlay(snapshot: displaySnapshot, projection: controller.projection, choose: choose, selectDialAction: selectDialAction)
                                .environment(\.colorScheme, .dark)
                        }
                    }
                    .transition(.opacity)
                } else if controller.state == .loading {
                    TrackpadLoadingView()
                        .frame(width: stageSize.width, height: stageSize.height)
                        .transition(.opacity)
                } else {
                    ContentUnavailableView {
                        Label(L10n.Settings.modelLoadFailed, systemImage: "cube.transparent")
                    } actions: {
                        Button(L10n.Settings.retryModel) { controller.retry(bundle: bundle) }
                    }
                    .frame(width: stageSize.width, height: stageSize.height)
                }
            }
            // Projected decoration must not size the native stage: its flat glass plane is 1000 pt.
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            .animation((reduceMotionOverride ?? reduceMotion) ? nil : .easeInOut(duration: 0.35), value: controller.state == .ready)
            .contentShape(Rectangle())
            .clipped()
            .simultaneousGesture(DragGesture(minimumDistance: 4)
                .onChanged { value in
                    guard !snapshot.isDialSelected, geometry.size.width > 0, geometry.size.height > 0 else { return }
                    // Passive touch observation does not own this pointer drag.
                    controller.pointer(CGPoint(x: value.translation.width / (geometry.size.width * 0.25),
                                               y: value.translation.height / (geometry.size.height * 0.25)))
                }
                .onEnded { _ in
                    controller.pointer(nil)
                })
        }
        .onChange(of: snapshot.isDialSelected) { _, selected in if selected { controller.pointer(nil) } }
        .task(id: highlightToken) {
            guard highlightToken != nil else { return }
            do { try await Task.sleep(for: .milliseconds(280)) } catch { return }
            withAnimation((reduceMotionOverride ?? reduceMotion) ? nil : .easeOut(duration: 0.32)) { highlightVisible = false }
        }
        .onChange(of: snapshot.selection) { _, _ in highlightedZoneID = nil; highlightVisible = false; highlightToken = nil }
    }
}

/// Shared passive contact presentation, including the editor's bounded pointer tilt.
/// The caller owns input observation and confirmation; this component only renders values.
struct TrackpadContactSurface: View {
    let fingers: [Finger]
    var confirmed = false
    var confirmationOpacity = 0.4
    var body: some View {
        TrackpadSurfaceView(snapshot: .init(gestures: [], selection: nil, stage: nil,
            dialActions: [], isDialSelected: false, isDialEnabled: false,
            debug: .init(fingers: fingers, hasLiveContact: !fingers.isEmpty),
            contactStyle: .illustration), choose: { _ in }, contactConfirmed: confirmed, confirmationOpacity: confirmationOpacity)
            .environment(\.trackpadDisplayOptions, .init(showControls: false, transparentBackground: true,
                showContacts: true, showRegions: false, showStages: false))
            .environment(\.trackpadTouchDisplayModel, nil)
            .environment(\.trackpadResourceBundle, LocalizationContext.bundle)
            .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Trackpad · Fit · Right") {
    SettingsCanvasPreview(state: GestureDetailPreviewScenario.windowSize.workspaceState())
}
#Preview("Trackpad · Fit · Left") {
    SettingsCanvasPreview(state: GestureDetailPreviewScenario.windowVerticalSplit.workspaceState())
}
#Preview("Trackpad · Fit · Bottom") {
    SettingsCanvasPreview(state: SpiraPreviewState(selectedGestureID: "bottom"))
}
#Preview("Trackpad · Finger Touch Points") {
    @Previewable @State var showContacts = AppPreference.showFingerTouches.defaultBool
    let gestures = SpiraConfiguration.demo.defaultProfile.gestureBindings
    let diagnostic = TrackpadObservationSnapshot(fingers: [
        Finger(id: 1, x: 0.35, y: 0.55), Finger(id: 2, x: 0.65, y: 0.55)
    ])
    VStack {
        Toggle(L10n.Settings.showFingerTouches, isOn: $showContacts)
        TrackpadSurfaceView(snapshot: .init(gestures: gestures, selection: gestures.first,
            stage: nil, dialActions: [], isDialSelected: false, isDialEnabled: true), choose: { _ in })
            .environment(\.trackpadDisplayOptions, .init(showContacts: showContacts, diagnosticSnapshot: diagnostic))
    }
    .padding(20).frame(width: 800, height: 600)
    .background(SpiraColors.canvas)
}
#endif
