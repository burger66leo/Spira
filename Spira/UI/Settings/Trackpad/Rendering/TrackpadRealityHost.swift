import AppKit
import SwiftUI
import RealityKit
import QuartzCore

struct TrackpadRealityHost: NSViewRepresentable {
    let controller: TrackpadSceneController
    /// A value input makes the asynchronous loading transition invalidate the representable.
    let modelReady: Bool
    let snapshot: TrackpadPresentationSnapshot
    let bundle: Bundle
    let preview: Bool
    let dark: Bool
    let reduceMotion: Bool
    let tuning: TrackpadPresentationTuning
    var transparentBackground = false
    var onVisibility: (Bool) -> Void = { _ in }

    func makeNSView(context: Context) -> TrackpadHostView {
        let host = TrackpadHostView(controller: controller, preview: preview, bundle: bundle)
        if let reality = host.reality { controller.attach(reality, bundle: bundle) }
        return host
    }
    func updateNSView(_ host: TrackpadHostView, context: Context) {
        // Publishing during a SwiftUI update is unsafe; submit on the next main-loop turn.
        host.onVisibility = onVisibility
        host.reportVisibility()
        host.schedule(snapshot: snapshot, dark: dark, reduceMotion: reduceMotion, tuning: tuning, transparentBackground: transparentBackground)
        host.setModelVisible(modelReady, reduceMotion: reduceMotion)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TrackpadHostView, context: Context) -> CGSize? {
        guard let width = proposal.width, let height = proposal.height,
              width.isFinite, height.isFinite else { return nil }
        return CGSize(width: max(0, width), height: max(0, height))
    }
    static func dismantleNSView(_ host: TrackpadHostView, coordinator: ()) { host.dispose() }
}

@MainActor final class TrackpadHostView: NSView {
    private(set) var reality: ARView? = ARView(frame: .zero)
    var onVisibility: (Bool) -> Void = { _ in }
    private let controller: TrackpadSceneController
    private var observer: NSObjectProtocol?
    private var closeObserver: NSObjectProtocol?
    private let bundle: Bundle
    private var released = false
    private(set) var isRendering = false
    var hasLoadedSurface: Bool {
        controller.state == .ready && (reality?.bounds.width ?? 0) > 0 && controller.projection.surfaceCorners.count == 4
            && reality?.superview === self && (reality?.alphaValue ?? 0) > 0.95 && isRendering
    }
    var renderingDiagnostics: [String: String] {
        ["state": String(describing: controller.state), "failure": controller.failure ?? "none",
         "transparentBackground": String(controller.transparentBackground),
         "loads": String(controller.assetLoadCount), "corners": String(controller.projection.surfaceCorners.count),
         "bounds": String(describing: reality?.bounds ?? .zero),
         "ready": String(controller.state == .ready), "attached": String(reality?.superview === self),
         "alpha": String(describing: reality?.alphaValue ?? -1), "rendering": String(isRendering),
         "hidden": String(isHiddenOrHasHiddenAncestor), "windowVisible": String(window?.occlusionState.contains(.visible) == true),
         "windowNumber": String(window?.windowNumber ?? -1), "isVisible": String(window?.isVisible == true)]
    }
    private var latest: (TrackpadPresentationSnapshot, Bool, Bool, TrackpadPresentationTuning, Bool)?
    private var pending: DispatchWorkItem?
    private var disposed = false
    private var visibilityGeneration = 0
    private var modelVisible = false
    private let preview: Bool
    override var isFlipped: Bool { true }

    init(controller: TrackpadSceneController, preview: Bool = RuntimeEnvironment.isPreviewHost, bundle: Bundle = .main) {
        self.controller = controller
#if SETTINGS_VALIDATION
        // Dedicated integration targets render offscreen like Canvas. Production still pauses occluded windows.
        self.preview = true
#else
        self.preview = preview
#endif
        self.bundle = bundle
        super.init(frame: .zero)
        reality?.alphaValue = 0
        if let reality { addSubview(reality) }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    /// Animate the native render surface itself so the first model appearance fades in.
    func setModelVisible(_ visible: Bool, reduceMotion: Bool) {
        guard modelVisible != visible else { return }
        modelVisible = visible
        NSAnimationContext.runAnimationGroup { context in
            context.duration = visible && !reduceMotion ? 0.35 : 0
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            reality?.animator().alphaValue = visible ? 1 : 0
        }
    }
    override func layout() {
        super.layout()
        reality?.frame = bounds
        scheduleLayout()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard !disposed else { return }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        if let window {
            observer = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                object: window, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in self?.visibility() }
                }
            closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                object: window, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in self?.releaseForClose() }
                }
        }
        visibility()
    }
    func schedule(snapshot: TrackpadPresentationSnapshot, dark: Bool, reduceMotion: Bool, tuning: TrackpadPresentationTuning, transparentBackground: Bool = false) {
        guard !disposed else { return }
        latest = (snapshot, dark, reduceMotion, tuning, transparentBackground)
        pending?.cancel()
        guard !released, !disposed else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.disposed, !self.released else { return }
            self.controller.submit(snapshot, dark: dark, reduceMotion: reduceMotion, tuning: tuning, transparentBackground: transparentBackground)
            self.controller.layout()
        }
        pending = item
        DispatchQueue.main.async(execute: item)
    }
    private func scheduleLayout() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.disposed, !self.released else { return }
            self.controller.layout()
        }
    }
    private func visibility() {
        visibilityGeneration += 1
        let current = visibilityGeneration
        let visible = TrackpadRenderingVisibility.shouldRender(preview: preview,
            hasWindow: window != nil, windowVisible: window?.occlusionState.contains(.visible) == true,
            hidden: isHiddenOrHasHiddenAncestor)
        if visible, let reality, reality.superview == nil { addSubview(reality); reality.frame = bounds }
        if !visible { reality?.removeFromSuperview() }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.disposed, self.visibilityGeneration == current else { return }
            if visible, self.released {
                self.released = false
                let reality = ARView(frame: self.bounds)
                reality.alphaValue = 0
                self.reality = reality
                self.modelVisible = false
                self.addSubview(reality)
                self.controller.attach(reality, bundle: self.bundle)
                if let (snapshot, dark, reduceMotion, tuning, transparentBackground) = self.latest {
                    self.controller.submit(snapshot, dark: dark, reduceMotion: reduceMotion, tuning: tuning, transparentBackground: transparentBackground)
                }
            }
            self.isRendering = visible
            self.controller.setVisible(visible)
            self.onVisibility(visible)
        }
    }
    /// Framework-owned Settings windows can retain their view tree after close.
    /// Release the renderer as well as the scene; a retained host recreates both on reopen.
    func releaseForClose() {
        guard !disposed else { return }
        visibilityGeneration += 1
        pending?.cancel(); pending = nil
        released = true; isRendering = false
        setModelVisible(false, reduceMotion: true)
        onVisibility(false)
        controller.dispose()
        reality?.removeFromSuperview()
        reality = nil
    }
    func reportVisibility() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.disposed else { return }
            self.onVisibility(self.isRendering)
        }
    }
    func dispose() {
        visibilityGeneration += 1
        disposed = true
        pending?.cancel(); pending = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        latest = nil
        isRendering = false
        onVisibility(false)
        onVisibility = { _ in }
        controller.dispose()
        reality?.removeFromSuperview()
        reality = nil
    }
}
