import AppKit
import Combine
import Observation
import RealityKit
import OSLog

@Observable
@MainActor final class TrackpadSceneController {
    enum LoadState { case loading, ready, failed }
    private(set) var state = LoadState.loading
    private(set) var projection = TrackpadProjection()
    private(set) var failure: String?
    private(set) var assetLoadCount = 0
    private(set) var transparentBackground = false
    private let logger = Logger(subsystem: "tw.com.prizm.spira", category: "Trackpad3D")
    @ObservationIgnored private weak var view: ARView?
    private let scene = AnchorEntity(world: .zero)
    private let pose = Entity()
    private let assetRoot = Entity()
    private let camera = PerspectiveCamera()
    private var modelCorners: [SIMD3<Float>] = []
    private let debugMarkers = TrackpadContactEntities()
    private let calibration = TrackpadSurfaceCalibration.magicTrackpad
    @ObservationIgnored private var geometry = TrackpadSurfaceGeometry(snapshot: .init(gestures: [], selection: nil, stage: nil,
        dialActions: [], isDialSelected: false, isDialEnabled: true))
    @ObservationIgnored private var outgoingGeometry: TrackpadSurfaceGeometry?
    @ObservationIgnored private var snapshot: TrackpadPresentationSnapshot?
    @ObservationIgnored private var dark = false
    @ObservationIgnored private var expansion = TrackpadExpansionState()
    @ObservationIgnored private var motion = TrackpadMotionState()
    @ObservationIgnored private var updates: Cancellable?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var reduceMotion = false
    func attach(_ view: ARView, bundle: Bundle) {
        dispose()
        self.view = view
        assetLoadCount += 1
        scene.addChild(pose)
        pose.addChild(debugMarkers.root)
        assetRoot.name = "TrackpadAssetRoot"
        assetRoot.orientation = simd_quatf(angle: TrackpadSurfaceCalibration.assetYawCorrection, axis: [0, 1, 0])
        pose.addChild(assetRoot)
        camera.camera.fieldOfViewInDegrees = TrackpadPresentationTuning.fieldOfViewDegrees
        camera.camera.fieldOfViewOrientation = .vertical
        scene.addChild(camera)
        let key = DirectionalLight()
        key.light.intensity = 1800
        key.look(at: .zero, from: [-0.1, 0.3, 0.2], relativeTo: nil)
        scene.addChild(key)
        let fill = DirectionalLight()
        fill.light.intensity = 650
        fill.look(at: .zero, from: [0.2, 0.1, -0.2], relativeTo: nil)
        scene.addChild(fill)
        view.scene.addAnchor(scene)
        applyPose()
        generation += 1
        let current = generation
        loadTask = Task { [weak self] in
            do {
                let model = try await TrackpadAssetLoader(bundle: bundle).load()
                guard let self, !Task.isCancelled, self.generation == current else { return }
                self.loadTask = nil
                self.assetRoot.addChild(model)
                let bounds = self.assetRoot.visualBounds(relativeTo: self.pose)
                self.modelCorners = TrackpadCameraFit.corners(minimum: bounds.min, maximum: bounds.max)
                self.logger.notice("Trackpad model loaded")
                self.state = .ready
                self.layout()
            } catch {
                guard let self, !Task.isCancelled, self.generation == current else { return }
                self.logger.error("Trackpad model load failed: \(String(describing: error), privacy: .public)")
                self.loadTask = nil
                self.failure = String(describing: error)
                self.state = .failed
            }
        }
    }
    func submit(_ value: TrackpadPresentationSnapshot, dark: Bool, reduceMotion: Bool, tuning: TrackpadPresentationTuning = .standard, transparentBackground: Bool = false) {
        let geometryTuningChanged = motion.tuning.edgeInsetMillimeters != tuning.edgeInsetMillimeters
        let poseChanged = motion.tuning != tuning
        motion.tuning = tuning
        let debugChanged = snapshot?.debug?.fingers != value.debug?.fingers || snapshot?.contactStyle != value.contactStyle
            || snapshot?.contactConfirmed != value.contactConfirmed || snapshot?.confirmationOpacity != value.confirmationOpacity
            || self.dark != dark || self.reduceMotion != reduceMotion
        let changed = snapshot?.gestures != value.gestures || snapshot?.selection != value.selection ||
            snapshot?.stage != value.stage || snapshot?.showStages != value.showStages || snapshot?.regionVisibility != value.regionVisibility ||
            snapshot?.debug?.signedStage != value.debug?.signedStage || self.dark != dark || geometryTuningChanged
        if snapshot?.selection != nil && value.selection == nil { outgoingGeometry = geometry }
        if value.selection != nil { outgoingGeometry = nil }
        expansion.select(value.selection?.startRegion.rawValue, reduceMotion: reduceMotion)
        snapshot = value
        self.dark = dark
        self.transparentBackground = transparentBackground
        view?.environment.background = .color(self.transparentBackground ? .clear : SpiraColors.resolved(SpiraColors.canvas, dark: dark))
        if changed {
            snapshot = value
            geometry = TrackpadSurfaceGeometry(snapshot: value, tuning: tuning)
        }
        if debugChanged {
            do { try debugMarkers.update(value.debug, dark: dark, reduceMotion: reduceMotion, style: value.contactStyle,
                confirmed: value.contactConfirmed, confirmationOpacity: value.confirmationOpacity) }
            catch { failure = String(describing: error); state = .failed }
        }
        if self.reduceMotion != reduceMotion {
            self.reduceMotion = reduceMotion
            motion.point(nil, reduceMotion: reduceMotion)
            if reduceMotion { applyPose() }
        }
        if poseChanged { applyPose(); layout() }
        publishProjection()
        animate()
    }
    func retry(bundle: Bundle) {
        guard let view else { return }
        let saved = snapshot, dark = self.dark, reduceMotion = self.reduceMotion
        let tuning = motion.tuning, visible = self.visible
        attach(view, bundle: bundle)
        if let saved { submit(saved, dark: dark, reduceMotion: reduceMotion, tuning: tuning) }
        setVisible(visible)
    }
    func layout() {
        guard let view, view.bounds.width > 0, view.bounds.height > 0 else { return }
        let points = modelCorners.isEmpty ? [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0),
            CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)].map { calibration.point($0) } : modelCorners
        guard let distance = TrackpadCameraFit.distance(points: points, pivot: calibration.center,
            tuning: motion.tuning) else { return }
        camera.look(at: calibration.center, from: calibration.center + TrackpadCameraFit.cameraDirection * distance, relativeTo: nil)
        publishProjection()
    }
    func touchPoint(_ point: CGPoint) -> CGPoint? {
        guard state == .ready, let view,
              let ray = view.ray(through: CGPoint(x: point.x, y: view.bounds.height - point.y)) else { return nil }
        let center = pose.convert(position: calibration.center, to: nil)
        let normal = pose.convert(direction: calibration.normal, to: nil)
        let denominator = simd_dot(normal, ray.direction)
        guard abs(denominator) > 0.00001 else { return nil }
        let distance = simd_dot(center - ray.origin, normal) / denominator
        guard distance >= 0 else { return nil }
        let local = pose.convert(position: ray.origin + ray.direction * distance, from: nil)
        return calibration.normalizedPoint(local)
    }
    func pointer(_ point: CGPoint?) {
        motion.point(point, reduceMotion: reduceMotion)
        animate()
    }
    func setVisible(_ value: Bool) {
        visible = value
        if !value {
            updates?.cancel(); updates = nil
            motion.point(nil, reduceMotion: true)
        }
        applyPose()
        if value {
            if let snapshot {
                do { try debugMarkers.update(snapshot.debug, dark: dark, reduceMotion: reduceMotion,
                    style: snapshot.contactStyle, confirmed: snapshot.contactConfirmed,
                    confirmationOpacity: snapshot.confirmationOpacity) }
                catch { failure = String(describing: error); state = .failed }
            }
            layout(); animate()
        } else { debugMarkers.clear() }
    }
    func dispose() {
        generation += 1
        loadTask?.cancel(); loadTask = nil
        updates?.cancel(); updates = nil
        view?.scene.removeAnchor(scene)
        view = nil
        assetRoot.children.removeAll()
        modelCorners = []
        debugMarkers.clear()
        pose.children.removeAll()
        scene.children.removeAll()
        snapshot = nil
        outgoingGeometry = nil
        projection = .init()
        geometry = .init(snapshot: .init(gestures: [], selection: nil, stage: nil,
            dialActions: [], isDialSelected: false, isDialEnabled: true))
        motion.point(nil, reduceMotion: true)
        expansion = .init()
        visible = false
        transparentBackground = false
        failure = nil
        state = .loading
    }
    private func animate() {
        guard visible, updates == nil, let view else { return }
        updates = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            guard let self else { return }
            let moving = !self.reduceMotion && self.motion.advance(seconds: event.deltaTime)
            let expanding = self.expansion.advance(seconds: event.deltaTime)
            let touching = self.debugMarkers.advance(seconds: event.deltaTime)
            self.applyPose()
            if !moving && !expanding && !touching { self.updates?.cancel(); self.updates = nil }
        }
    }
    private func applyPose() {
        let center = calibration.center
        let rotation = simd_quatf(angle: motion.tuning.yaw, axis: [0, 1, 0])
            * simd_quatf(angle: motion.roll, axis: [0, 0, 1]) * simd_quatf(angle: motion.pitch, axis: [1, 0, 0])
        pose.orientation = rotation
        pose.position = center - rotation.act(center) + motion.translation + motion.tuning.offset
        publishProjection()
    }
    private func publishProjection() {
        guard state == .ready, let view, view.bounds.width > 0 else { return }
        func project(_ p: CGPoint) -> CGPoint? {
            let world = pose.convert(position: calibration.point(p, lift: 0.0005), to: nil)
            guard let result = view.project(world), result.x.isFinite, result.y.isFinite else { return nil }
            // macOS ARView projects into its bottom-left native viewport. SwiftUI is top-left.
            return CGPoint(x: result.x, y: view.bounds.height - result.y)
        }
        var next = TrackpadProjection()
        if expansion.progress == 0 { outgoingGeometry = nil }
        var displayed = outgoingGeometry ?? geometry
        displayed.inactiveLayers = geometry.inactiveLayers
        next.geometry = displayed
        next.zones = displayed.zones
        let corners = [CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 0)]
        next.surfaceCorners = corners.compactMap { project($0) }
        next.expansion = expansion.progress
        for (id, p) in geometry.anchors {
            next.controls[id] = project(p)
        }
        for zone in displayed.zones {
            next.labels[zone.id] = project(zone.center)
            next.zoneCorners[zone.id] = [
                CGPoint(x: zone.rect.minX, y: zone.rect.maxY), CGPoint(x: zone.rect.maxX, y: zone.rect.maxY),
                CGPoint(x: zone.rect.maxX, y: zone.rect.minY), CGPoint(x: zone.rect.minX, y: zone.rect.minY)
            ].compactMap { project($0) }
        }
        if projection != next { projection = next }
    }
}
