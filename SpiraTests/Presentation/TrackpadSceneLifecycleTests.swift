import XCTest
import AppKit
import RealityKit
import SwiftUI

final class TrackpadSceneLifecycleTests: XCTestCase {
    @MainActor func testSwiftUICompositionPassesTheFittedStageSizeToRealityKit() async throws {
        for size in [CGSize(width: 624, height: 600), CGSize(width: 1020, height: 800), CGSize(width: 624, height: 900)] {
            let surface = GeometryReader { geometry in
                let stage = TrackpadCanvasLayout.size(in: geometry.size)
                TrackpadReadinessTestSurface(bundle: Bundle(for: Self.self), reduceMotion: true)
                    .frame(width: stage.width, height: stage.height)
                    // A projected decoration can have larger layout bounds than its visible content.
                    .overlay(alignment: .topLeading) { Color.clear.frame(width: 1000, height: 720) }
                    .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            }
            let hosting = NSHostingView(rootView: surface)
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size),
                styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false; window.contentView = hosting; window.orderFrontRegardless()
            defer { window.contentView = nil; window.close() }
            func find(in view: NSView) -> TrackpadHostView? {
                if let host = view as? TrackpadHostView { return host }
                return view.subviews.lazy.compactMap { find(in: $0) }.first
            }
            var renderer: TrackpadHostView?
            for _ in 0..<500 {
                hosting.layoutSubtreeIfNeeded(); renderer = find(in: hosting)
                if renderer?.hasLoadedSurface == true { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            let loaded = try XCTUnwrap(renderer)
            XCTAssertTrue(loaded.hasLoadedSurface, loaded.renderingDiagnostics.description)
            let reality = try XCTUnwrap(loaded.reality)
            let expected = TrackpadCanvasLayout.size(in: size)
            // AppKit rounds the proposed frame to backing pixels.
            XCTAssertEqual(reality.bounds.width, expected.width, accuracy: 1)
            XCTAssertEqual(reality.bounds.height, expected.height, accuracy: 1)
            let asset = try XCTUnwrap(reality.scene.findEntity(named: "TrackpadAssetRoot"))
            let pose = try XCTUnwrap(asset.parent)
            for uv in [CGPoint.zero, CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)] {
                let point = try XCTUnwrap(reality.project(pose.convert(position: TrackpadSurfaceCalibration.magicTrackpad.point(uv), to: nil)))
                XCTAssertTrue(reality.bounds.contains(point), "Full SwiftUI composition must contain the model: \(point), \(reality.bounds)")
            }
            loaded.dispose()
        }
    }

    @MainActor func testNativeModelProjectionGrowsWithTheSwiftUIStageWithoutReloading() async throws {
        let controller = TrackpadSceneController()
        let view = ARView(frame: CGRect(origin: .zero, size: TrackpadCanvasLayout.size(in: CGSize(width: 624, height: 600))))
        controller.attach(view, bundle: Bundle(for: Self.self))
        defer { controller.dispose() }
        try await waitForLoad(controller)
        controller.submit(.init(gestures: [], selection: nil, stage: nil, dialActions: [], isDialSelected: false,
            isDialEnabled: true), dark: false, reduceMotion: true)
        controller.layout()
        func projectedWidth() throws -> CGFloat {
            let corners = controller.projection.surfaceCorners
            XCTAssertEqual(corners.count, 4)
            return try XCTUnwrap(corners.map(\.x).max()) - XCTUnwrap(corners.map(\.x).min())
        }
        let small = try projectedWidth()
        let oldSize = view.bounds.size
        view.frame.size = TrackpadCanvasLayout.size(in: CGSize(width: 1020, height: 800))
        controller.layout()
        let large = try projectedWidth()
        XCTAssertGreaterThan(large, small * 1.5)
        XCTAssertEqual(large / small, view.bounds.width / oldSize.width, accuracy: 0.02)
        XCTAssertEqual(controller.assetLoadCount, 1)
        for point in controller.projection.surfaceCorners {
            XCTAssertTrue(view.bounds.contains(point), "Projected model must stay within its SwiftUI stage")
        }
    }

    @MainActor func testSwiftUISurfaceRevealsLoadedModelWithoutAnotherSettingsChange() async throws {
        for reduceMotion in [true, false] {
            let root = TrackpadReadinessTestSurface(bundle: Bundle(for: Self.self), reduceMotion: reduceMotion)
            let hosting = NSHostingView(rootView: root)
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 520, height: 360),
                styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = hosting
            window.orderFrontRegardless()
            defer { window.contentView = nil; window.close() }
            func surface(in view: NSView) -> TrackpadHostView? {
                if let surface = view as? TrackpadHostView { return surface }
                return view.subviews.lazy.compactMap { surface(in: $0) }.first
            }
            var renderer: TrackpadHostView?
            for _ in 0..<500 {
                hosting.layoutSubtreeIfNeeded()
                renderer = surface(in: hosting)
                if renderer?.hasLoadedSurface == true { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            let loaded = try XCTUnwrap(renderer)
            XCTAssertTrue(loaded.hasLoadedSurface,
                "A load completion must reveal ARView without a selection/layout change: \(loaded.renderingDiagnostics)")
            XCTAssertEqual(loaded.reality?.alphaValue ?? 0, 1, accuracy: 0.01)
            loaded.dispose()
        }
    }

    @MainActor func testTwentyCloseReopenCyclesReleaseScenesAndModels() async throws {
        let controller = TrackpadSceneController()
        let bundle = Bundle(for: Self.self)
        let host = TrackpadHostView(controller: controller, preview: true, bundle: bundle)
        controller.attach(try XCTUnwrap(host.reality), bundle: bundle)
        for cycle in 0..<20 {
            let transparent = cycle.isMultiple(of: 2)
            host.schedule(snapshot: .init(gestures: [], selection: nil, stage: nil,
                dialActions: [], isDialSelected: false, isDialEnabled: true),
                dark: false, reduceMotion: true, tuning: .standard, transparentBackground: transparent)
            host.viewDidMoveToWindow()
            try await waitForLoad(controller)
            XCTAssertEqual(controller.state, .ready)
            XCTAssertEqual(controller.assetLoadCount, cycle + 1)
            XCTAssertEqual(controller.transparentBackground, transparent,
                "The explicit background must survive renderer reopen")
            weak var asset = host.reality?.scene.findEntity(named: "TrackpadAssetRoot")?.children.first
            weak var renderer = host.reality
            host.releaseForClose()
            for _ in 0..<100 where renderer != nil {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertNil(host.reality)
            XCTAssertNil(renderer, "Closing a retained host must release its ARView")
            XCTAssertNil(asset)
        }
        host.dispose()
    }

    @MainActor func testCanvasOffscreenHostKeepsRendererAttached() {
        let canvas = TrackpadHostView(controller: TrackpadSceneController(), preview: true)
        canvas.viewDidMoveToWindow()
        XCTAssertTrue(canvas.reality?.superview === canvas)
        canvas.dispose()
        let live = TrackpadHostView(controller: TrackpadSceneController(), preview: false)
        live.viewDidMoveToWindow()
        XCTAssertNil(live.reality?.superview)
        live.dispose()
    }
    @MainActor func testContactFeedbackReusesMarkersAndFadesWithoutATrail() throws {
        let markers = TrackpadContactEntities()
        var snapshot = TrackpadObservationSnapshot()
        snapshot.fingers = [Finger(id: 1, x: 0.2, y: 0.3)]
        try markers.update(snapshot, dark: false, reduceMotion: false)
        let original = try XCTUnwrap(markers.root.children.first)
        markers.advance(seconds: 0.1)
        snapshot.fingers = [Finger(id: 1, x: 0.7, y: 0.8)]
        try markers.update(snapshot, dark: false, reduceMotion: false)
        XCTAssertTrue(markers.root.children.first === original)
        XCTAssertEqual(markers.root.children.count, 1)
        XCTAssertEqual(original.children.count, 2) // Halo and center, no historical positions.
        snapshot.fingers = []
        try markers.update(snapshot, dark: false, reduceMotion: false)
        XCTAssertEqual(markers.root.children.count, 1)
        markers.advance(seconds: 0.1)
        markers.advance(seconds: 0.1)
        XCTAssertEqual(markers.root.children.count, 0)
        snapshot.fingers = [Finger(id: 2, x: 0.3, y: 0.5)]
        try markers.update(snapshot, dark: false, reduceMotion: true)
        snapshot.fingers = []
        try markers.update(snapshot, dark: false, reduceMotion: true)
        XCTAssertTrue(markers.root.children.isEmpty)
    }
    @MainActor func testIllustrationContactsUseLargerInkCoresAndStillReuseEntities() throws {
        let markers = TrackpadContactEntities()
        var snapshot = TrackpadObservationSnapshot(fingers: [Finger(id: 1, x: 0.4, y: 0.5)])
        try markers.update(snapshot, dark: false, reduceMotion: true)
        let subtle = try XCTUnwrap(markers.root.children.first)
        let subtleSize = subtle.visualBounds(relativeTo: subtle).extents.x
        try markers.update(snapshot, dark: false, reduceMotion: true, style: .illustration)
        let illustrated = try XCTUnwrap(markers.root.children.first)
        XCTAssertGreaterThan(illustrated.visualBounds(relativeTo: illustrated).extents.x, subtleSize)
        let core = try XCTUnwrap(illustrated.children[1] as? ModelEntity)
        let material = try XCTUnwrap(core.model?.materials.first as? UnlitMaterial)
        let color = try XCTUnwrap(material.color.tint.usingColorSpace(.sRGB))
        XCTAssertLessThan(color.brightnessComponent, 0.5, "Ink must remain clear over the white model")
        snapshot.fingers = [Finger(id: 1, x: 0.6, y: 0.7)]
        try markers.update(snapshot, dark: true, reduceMotion: true, style: .illustration)
        XCTAssertTrue(markers.root.children.first === illustrated)
        markers.clear()
        XCTAssertTrue(markers.root.children.isEmpty)
    }

    @MainActor private func waitForLoad(_ controller: TrackpadSceneController) async throws {
        for _ in 0..<200 {
            if controller.state != .loading { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("Scene load did not complete")
    }
    @MainActor func testMissingResourceFailsAndDisposeRejectsLatePublication() async throws {
        let temporary = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString + ".bundle")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let empty = try XCTUnwrap(Bundle(path: temporary.path))
        let failed = TrackpadSceneController()
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 400, height: 280))
        failed.attach(view, bundle: empty)
        try await waitForLoad(failed)
        XCTAssertEqual(failed.state, .failed)
        XCTAssertNotNil(failed.failure)
        failed.dispose()
        let cancelled = TrackpadSceneController()
        cancelled.attach(view, bundle: empty)
        cancelled.dispose()
        try await Task.sleep(nanoseconds: 30_000_000)
        XCTAssertEqual(cancelled.state, .loading)
        XCTAssertNil(cancelled.failure)
    }
    @MainActor func testCloseReleasesModelAndRetainedHostLoadsAgain() async throws {
        let controller = TrackpadSceneController()
        let bundle = Bundle(for: Self.self)
        let host = TrackpadHostView(controller: controller, preview: true, bundle: bundle)
        controller.attach(try XCTUnwrap(host.reality), bundle: bundle)
        host.viewDidMoveToWindow()
        try await waitForLoad(controller)
        XCTAssertEqual(controller.state, .ready)
        weak var model = host.reality?.scene.findEntity(named: "TrackpadAssetRoot")?.children.first
        weak var renderer = host.reality
        XCTAssertNotNil(model)
        var visible = true
        host.onVisibility = { visible = $0 }
        host.viewDidMoveToWindow() // Queue a stale visible notification before close.
        host.releaseForClose()
        for _ in 0..<100 where renderer != nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNil(renderer)
        XCTAssertEqual(controller.assetLoadCount, 1)
        XCTAssertFalse(visible)
        XCTAssertNil(host.reality)
        XCTAssertNil(model)
        XCTAssertTrue(controller.projection.controls.isEmpty)
        XCTAssertEqual(controller.state, .loading)
        // Mimic reopening a framework-owned Settings window that kept its host tree.
        host.viewDidMoveToWindow()
        try await waitForLoad(controller)
        XCTAssertEqual(controller.state, .ready)
        XCTAssertEqual(controller.assetLoadCount, 2)
        XCTAssertEqual(host.reality?.scene.anchors.count, 1)
        host.dispose()
        host.dispose()
        host.viewDidMoveToWindow()
        await Task.yield()
        XCTAssertEqual(controller.assetLoadCount, 2)
        XCTAssertNil(host.reality)
    }
    @MainActor func testRetryReplacesFailedSceneAndPreservesSingleAnchor() async throws {
        let temporary = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString + ".bundle")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let empty = try XCTUnwrap(Bundle(path: temporary.path))
        let controller = TrackpadSceneController()
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 400, height: 280))
        controller.attach(view, bundle: empty)
        try await waitForLoad(controller)
        XCTAssertEqual(controller.state, .failed)
        controller.retry(bundle: Bundle(for: Self.self))
        XCTAssertEqual(controller.state, .loading)
        XCTAssertNil(controller.failure)
        try await waitForLoad(controller)
        XCTAssertEqual(controller.state, .ready)
        XCTAssertEqual(view.scene.anchors.count, 1)
        controller.dispose()
        XCTAssertTrue(view.scene.anchors.isEmpty)
    }
    @MainActor func testSelectionAndAppearanceUpdatesDoNotReloadModel() async throws {
        let controller = TrackpadSceneController()
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 400, height: 280))
        controller.attach(view, bundle: Bundle(for: Self.self))
        defer { controller.dispose() }
        try await waitForLoad(controller)
        XCTAssertEqual(controller.state, .ready)
        let gestures = SpiraConfiguration.demo.defaultProfile.gestureBindings
        for (index, gesture) in gestures.enumerated() {
            controller.submit(.init(gestures: gestures, selection: gesture, stage: nil, dialActions: [],
                isDialSelected: false, isDialEnabled: true), dark: index % 2 == 0, reduceMotion: true)
        }
        let centerBeforeTuning = try XCTUnwrap(controller.projection.controls["dial"])
        var tuning = TrackpadPresentationTuning.standard
        tuning.offsetXMillimeters = 3
        controller.submit(.init(gestures: gestures, selection: nil, stage: nil, dialActions: [],
            isDialSelected: true, isDialEnabled: true), dark: true, reduceMotion: true, tuning: tuning)
        XCTAssertGreaterThan(try XCTUnwrap(controller.projection.controls["dial"]).x, centerBeforeTuning.x)
        XCTAssertEqual(controller.assetLoadCount, 1)
        XCTAssertEqual(controller.state, .ready)
        XCTAssertEqual(controller.projection.controls.count, 5)
        // The transformed SwiftUI surface must agree with RealityKit's interior projection.
        let matrix = try XCTUnwrap(TrackpadSurfaceProjection.transform(size: CGSize(width: 1000, height: 700),
            corners: controller.projection.surfaceCorners))
        for uv in [CGPoint(x: 0.2, y: 0.3), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.8, y: 0.7)] {
            let x = uv.x * 1000, y = (1 - uv.y) * 700
            let w = x * matrix.m14 + y * matrix.m24 + matrix.m44
            let pixel = CGPoint(x: (x * matrix.m11 + y * matrix.m21 + matrix.m41) / w,
                                y: (x * matrix.m12 + y * matrix.m22 + matrix.m42) / w)
            let point = try XCTUnwrap(controller.touchPoint(pixel))
            XCTAssertEqual(point.x, uv.x, accuracy: 0.005)
            XCTAssertEqual(point.y, uv.y, accuracy: 0.005)
        }
        for binding in gestures {
            let projected = try XCTUnwrap(controller.projection.controls[binding.id])
            let point = try XCTUnwrap(controller.touchPoint(projected))
            let rect = TrackpadSurfaceGeometry.edgeBandRect(binding.startRect, edge: binding.startRegion, insetMillimeters: tuning.edgeInsetMillimeters)
            let expected = CGPoint(x: rect.midX, y: rect.midY)
            XCTAssertEqual(point.x, expected.x, accuracy: 0.005)
            XCTAssertEqual(point.y, expected.y, accuracy: 0.005)
        }
        XCTAssertLessThan(try XCTUnwrap(controller.projection.controls["top"]).y,
                          try XCTUnwrap(controller.projection.controls["bottom"]).y)
        for point in controller.projection.controls.values {
            XCTAssertTrue((17...383).contains(point.x))
            XCTAssertTrue((17...263).contains(point.y))
        }
    }
}

/// Exercise the production representable with only the observable loading input changing.
@MainActor private struct TrackpadReadinessTestSurface: View {
    let bundle: Bundle
    let reduceMotion: Bool
    @State private var controller = TrackpadSceneController()
    var body: some View {
        TrackpadRealityHost(controller: controller, modelReady: controller.state == .ready,
            snapshot: .init(gestures: [], selection: nil, stage: nil, dialActions: [],
                isDialSelected: false, isDialEnabled: true), bundle: bundle, preview: true,
            dark: false, reduceMotion: reduceMotion, tuning: .standard)
    }
}
