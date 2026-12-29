import XCTest
import simd
import QuartzCore

final class TrackpadPresentationTests: XCTestCase {
    func testLabelContentUsesAuthoredIconsAndStageOrdinals() throws {
        let action = SpiraAction(id: "half", name: "Half", icon: "rectangle", configuration: .windowCommand(.leftHalf))
        var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        binding.configureCustomFixture(actionIDs: [action.id], negative: true)
        var state = snapshot(binding); state.actions = [action]
        let zone = TrackpadSurfaceGeometry.Zone(id: "negative", rect: .zero, title: .stage(.negative, 1), highlighted: false)
        let content = try XCTUnwrap(state.labelContents(for: [zone])[zone.id])
        XCTAssertEqual(content.icon, action.icon)
        XCTAssertEqual(content.value, .ordinal(1))
        XCTAssertEqual(content.tone, .band)
        let missing = TrackpadSurfaceGeometry.Zone(id: "positive", rect: .zero, title: .stage(.positive, 10), highlighted: false)
        XCTAssertEqual(state.labelContents(for: [missing])[missing.id]?.value, .ordinal(10))
    }
    func testStageLabelsKeepOrdinalAndContinuousLabelsUseOnlyIcon() {
        let action = SpiraAction(name: "Restore", icon: "rectangle", configuration: .windowCommand(.restore))
        let stage = TrackpadSurfaceGeometry.Zone(id: "restore", rect: .zero, title: .stage(.positive, 1), highlighted: false)
        XCTAssertEqual(TrackpadZoneLabelContent(zone: stage, action: action).value, .ordinal(1))
        let continuous = TrackpadSurfaceGeometry.Zone(id: "value", rect: .zero, title: .continuous(.vertical), highlighted: false)
        XCTAssertEqual(TrackpadZoneLabelContent(zone: continuous, action: action).tone, .trigger)
        XCTAssertNil(TrackpadZoneLabelContent(zone: continuous, action: action).value)
    }
    private func labelCorners(width: CGFloat, height: CGFloat) -> [CGPoint] {
        [.zero, CGPoint(x: width, y: 0), CGPoint(x: width, y: height), CGPoint(x: 0, y: height)]
    }
    func testHorizontalLabelReservesScreenSpaceForOneLine() throws {
        let layout = try XCTUnwrap(TrackpadZoneLabelLayout(corners: labelCorners(width: 100, height: 30), axis: .horizontal))
        XCTAssertEqual(layout.size, CGSize(width: 92, height: 18))
    }
    func testVerticalLabelUsesItsLongDimensionForStackedContent() throws {
        let layout = try XCTUnwrap(TrackpadZoneLabelLayout(corners: labelCorners(width: 45, height: 120), axis: .vertical))
        XCTAssertEqual(layout.size, CGSize(width: 37, height: 34))
    }
    func testVerticalLabelCapsWidthToAvoidSpreadingAcrossTheDevice() throws {
        let layout = try XCTUnwrap(TrackpadZoneLabelLayout(corners: labelCorners(width: 200, height: 120), axis: .vertical))
        XCTAssertEqual(layout.size.width, 64)
    }
    func testLabelSuppressesUnusableGeometryInsteadOfShrinkingGlyphs() {
        XCTAssertNil(TrackpadZoneLabelLayout(corners: labelCorners(width: 15, height: 30), axis: .horizontal))
        XCTAssertNil(TrackpadZoneLabelLayout(corners: [], axis: .vertical))
        XCTAssertNil(TrackpadZoneLabelLayout(corners: [CGPoint(x: CGFloat.infinity, y: 0)] + labelCorners(width: 30, height: 30).dropFirst(), axis: .vertical))
    }
    private func snapshot(_ binding: GestureBinding?) -> TrackpadPresentationSnapshot {
        .init(gestures: SpiraConfiguration.demo.defaultProfile.gestureBindings, selection: binding,
              stage: .init(index: 1, negative: false), dialActions: [], isDialSelected: false, isDialEnabled: true)
    }
    func testDiagnosticSelectionRetainsSignAndNeutralClearsStage() throws {
        let binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        var diagnostic = TrackpadObservationSnapshot()
        diagnostic.binding = binding
        diagnostic.signedStage = -2
        let selected = snapshot(binding).resolvedForDisplay(diagnostic: diagnostic,
            showContacts: false, showRegions: false, showStages: true)
        XCTAssertEqual(selected.stage, .init(index: 1, negative: true))
        XCTAssertEqual(TrackpadSurfaceGeometry(snapshot: selected).zones.filter(\.highlighted).compactMap(\.stageSelection),
            [.init(index: 1, negative: true)])
        diagnostic.signedStage = 0
        let neutral = selected.resolvedForDisplay(diagnostic: diagnostic,
            showContacts: false, showRegions: false, showStages: true)
        XCTAssertNil(neutral.stage)
        XCTAssertTrue(TrackpadSurfaceGeometry(snapshot: neutral).zones.filter(\.highlighted).allSatisfy { $0.stageSelection == nil })
    }
    func testNormalEditorDefaultsToSelectedFeedbackOnlyAcrossSelections() {
        XCTAssertEqual(TrackpadRegionVisibility.defaultValue, .selectedOnly)
        XCTAssertFalse(TrackpadRegionVisibility.defaultValue.showsUnselectedRegions)
        let bindings = SpiraConfiguration.demo.defaultProfile.gestureBindings
        for selection in [nil] + bindings.map(Optional.some) {
            var value = snapshot(selection)
            for dialSelected in [false, true] {
                value.isDialSelected = dialSelected
                let geometry = TrackpadSurfaceGeometry(snapshot: value)
                XCTAssertTrue(geometry.inactiveLayers.isEmpty)
                XCTAssertTrue(geometry.allRegions.isEmpty)
                XCTAssertEqual(geometry.selectedRegion != nil, selection != nil)
                XCTAssertEqual(geometry.layers.isEmpty, selection == nil)
                XCTAssertEqual(geometry.anchors.count, 5)
            }
        }
    }

    func testExplicitRegionPreferenceResolvesToOverviewPolicy() {
        XCTAssertEqual(TrackpadRegionVisibility(showRegions: false), .selectedOnly)
        XCTAssertEqual(TrackpadRegionVisibility(showRegions: true), .allEnabled)
    }

    func testFingerVisibilityFiltersContactsWithoutChangingSelectedBandsOrDiagnostics() {
        let binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        let contact = Finger(id: 1, x: 0.5, y: 0.9)
        var diagnostic = TrackpadObservationSnapshot()
        diagnostic.fingers = [contact]
        diagnostic.binding = binding
        diagnostic.signedStage = 2
        diagnostic.candidateActionID = "candidate"
        let source = snapshot(binding)
        let shown = source.resolvedForDisplay(diagnostic: diagnostic, showContacts: true,
            showRegions: false, showStages: true)
        let hidden = source.resolvedForDisplay(diagnostic: diagnostic, showContacts: false,
            showRegions: false, showStages: true)
        XCTAssertEqual(shown.debug?.fingers, [contact])
        XCTAssertTrue(hidden.debug!.fingers.isEmpty)
        XCTAssertEqual(hidden.debug?.binding, diagnostic.binding)
        XCTAssertEqual(hidden.debug?.candidateActionID, diagnostic.candidateActionID)
        XCTAssertEqual(hidden.stage, shown.stage)
        XCTAssertEqual(TrackpadSurfaceGeometry(snapshot: hidden), TrackpadSurfaceGeometry(snapshot: shown))
        XCTAssertEqual(diagnostic.fingers, [contact])
        var preview = shown
        preview = preview.resolvedForDisplay(diagnostic: nil, showContacts: false,
            showRegions: true, showStages: false)
        XCTAssertTrue(preview.debug!.fingers.isEmpty)
        XCTAssertFalse(TrackpadSurfaceGeometry(snapshot: preview).inactiveLayers.isEmpty)
        XCTAssertTrue(TrackpadSurfaceGeometry(snapshot: preview).zones.isEmpty)
        XCTAssertNotEqual(AppPreference.showFingerTouches.key, "showGestureRegions.v1")
    }

    func testGestureRegionsTogglePreservesSelectedEditingGeometry() {
        var bindings = SpiraConfiguration.demo.defaultProfile.gestureBindings
        bindings[1].isEnabled = false
        var value = TrackpadPresentationSnapshot(gestures: bindings, selection: bindings[0],
            stage: .init(index: 1, negative: false), dialActions: [], isDialSelected: false, isDialEnabled: true)
        let hidden = TrackpadSurfaceGeometry(snapshot: value)
        XCTAssertTrue(hidden.inactiveLayers.isEmpty)
        value.regionVisibility = .allEnabled
        let shown = TrackpadSurfaceGeometry(snapshot: value)
        let expected = bindings.filter { $0.isEnabled && $0.id != bindings[0].id }.map {
            CGRect(x: $0.activationRect.x, y: $0.activationRect.y,
                   width: $0.activationRect.width, height: $0.activationRect.height)
        }
        XCTAssertEqual(shown.allRegions, expected)
        XCTAssertEqual(shown.layers, hidden.layers)
        XCTAssertEqual(shown.zones, hidden.zones)
        value.selection = nil
        let overview = TrackpadSurfaceGeometry(snapshot: value)
        XCTAssertEqual(overview.allRegions.count, bindings.filter(\.isEnabled).count)
        value.regionVisibility = .selectedOnly
        XCTAssertTrue(TrackpadSurfaceGeometry(snapshot: value).allRegions.isEmpty)
    }

    func testStageRegionsRespectDomainThresholdsAndRemainInBounds() {
        let bindings = SpiraConfiguration.demo.defaultProfile.gestureBindings
        for binding in bindings {
            let geometry = TrackpadSurfaceGeometry(snapshot: snapshot(binding))
            XCTAssertEqual(geometry.anchors.count, 5)
            for zone in geometry.zones {
                XCTAssertGreaterThanOrEqual(zone.rect.minX, 0)
                XCTAssertGreaterThanOrEqual(zone.rect.minY, 0)
                XCTAssertLessThanOrEqual(zone.rect.maxX, 1.000001)
                XCTAssertLessThanOrEqual(zone.rect.maxY, 1.000001)
                XCTAssertGreaterThanOrEqual(zone.rect.width, 0)
                XCTAssertGreaterThanOrEqual(zone.rect.height, 0)
            }
            if binding.mode == .discrete {
                let coordinate = binding.axis == .horizontal ? TrackpadSurfaceGeometry.center(binding.startRect).x : TrackpadSurfaceGeometry.center(binding.startRect).y
                let thresholds = binding.stageThresholds(negative: false)
                for (i, threshold) in thresholds.enumerated() {
                    let zone = geometry.zones.first { $0.id == "false-\(i)" }!
                    let lower = binding.axis == .horizontal ? zone.rect.minX : zone.rect.minY
                    XCTAssertEqual(lower, coordinate + threshold, accuracy: 0.000001)
                }
            }
        }
        XCTAssertTrue(TrackpadSurfaceGeometry(snapshot: snapshot(nil)).zones.isEmpty)
    }
    func testEdgeSizesAndAllLayersShareConfiguredDepthAndRimGap() {
        let surface = TrackpadSurfaceCalibration.magicTrackpad
        for var binding in SpiraConfiguration.demo.defaultProfile.gestureBindings {
            for depth in EdgeActivationRegion.depthOptions {
                var region = EdgeActivationRegion(edge: binding.startRegion, rect: binding.startRect)
                region.depth = depth
                binding.triggerSize = .init(depth: region.depth, length: region.length)
                let saved = binding.activationRect
                let geometry = TrackpadSurfaceGeometry(snapshot: snapshot(binding))
                let shown = geometry.selectedRegion!
                let vertical = binding.axis == .vertical
                let extent = Double(vertical ? surface.width : surface.depth)
                XCTAssertEqual(vertical ? shown.width : shown.height, depth, accuracy: 0.000001)
                let gap: Double
                switch binding.startRegion {
                case .left: gap = shown.minX
                case .right: gap = 1 - shown.maxX
                case .top: gap = 1 - shown.maxY
                case .bottom: gap = shown.minY
                case .center: continue
                }
                XCTAssertEqual(gap * extent, 0.0005, accuracy: 0.000001)
                for layer in geometry.layers {
                    XCTAssertEqual(vertical ? layer.rect.width : layer.rect.height, depth, accuracy: 0.000001)

                }
                let anchor = geometry.anchors[binding.id]!
                XCTAssertEqual(anchor, CGPoint(x: shown.midX, y: shown.midY))
                XCTAssertEqual(saved, binding.activationRect)
                XCTAssertEqual(vertical ? shown.minY : shown.minX, vertical ? saved.y : saved.x, accuracy: 0.000001)
            }
        }
    }
    func testContinuousEnvelopeUsesControlDistanceAndKeepsCentralAnchor() {
        var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        binding.configureCustomFixture(mode: .continuous)
        binding.tuning = .init(fullRangeDistance: 0.3)
        let geometry = TrackpadSurfaceGeometry(snapshot: snapshot(binding))
        let zone = geometry.zones.first!
        XCTAssertEqual(zone.rect.minX, 0.2, accuracy: 0.000001)
        XCTAssertEqual(zone.rect.maxX, 0.8, accuracy: 0.000001)
        XCTAssertEqual(zone.center.x, 0.5, accuracy: 0.000001)
        XCTAssertEqual(zone.center, geometry.anchors[binding.id])
        binding.tuning = .init(fullRangeDistance: 0.1)
        XCTAssertEqual(TrackpadSurfaceGeometry(snapshot: snapshot(binding)).zones.first!.rect.width, 0.2, accuracy: 0.000001)
    }
    func testMeasuredGlassBoundaryRoundTrips() {
        let surface = TrackpadSurfaceCalibration.magicTrackpad
        XCTAssertEqual(surface.width / 2, 0.0798327, accuracy: 0.000001)
        XCTAssertEqual(surface.depth / 2, 0.057378285, accuracy: 0.000001)
        for point in [CGPoint(x: 0.1, y: 0.2), CGPoint(x: 0.9, y: 0.8)] {
            let result = surface.normalizedPoint(surface.point(point, lift: 0))!
            XCTAssertEqual(result.x, point.x, accuracy: 0.000001)
            XCTAssertEqual(result.y, point.y, accuracy: 0.000001)
        }

    }
    func testGradientProfilesFadeOutwardAndContinuousBandIsSymmetric() {
        XCTAssertEqual(TrackpadBandFill.fadeNegative.opacity(at: 0), 0)
        XCTAssertEqual(TrackpadBandFill.fadeNegative.opacity(at: 1), 1)
        XCTAssertEqual(TrackpadBandFill.fadePositive.opacity(at: 0), 1)
        XCTAssertEqual(TrackpadBandFill.fadePositive.opacity(at: 1), 0)
        XCTAssertEqual(TrackpadBandFill.continuous.opacity(at: 0.5), 1)
        XCTAssertEqual(TrackpadBandFill.continuous.opacity(at: 0), 0)
        XCTAssertEqual(TrackpadBandFill.continuous.opacity(at: 1), 0)
        for i in 0...100 {
            let t = Double(i) / 100
            XCTAssertEqual(TrackpadBandFill.fadeNegative.opacity(at: t),
                TrackpadBandFill.fadePositive.opacity(at: 1 - t), accuracy: 0.000001)
            XCTAssertEqual(TrackpadBandFill.continuous.opacity(at: t),
                TrackpadBandFill.continuous.opacity(at: 1 - t), accuracy: 0.000001)
        }
    }

    func testStageBandsOnlyFadeAtTheirOuterEndsAndKeepTheTriggerRegion() {
        let binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        let geometry = TrackpadSurfaceGeometry(snapshot: snapshot(binding))
        XCTAssertNotNil(geometry.selectedRegion)
        XCTAssertFalse(geometry.isContinuous)
        XCTAssertEqual(geometry.layers.count, 2)
        XCTAssertEqual(geometry.layers.first?.rect, geometry.bandBounds)
        XCTAssertEqual(geometry.layers.last?.rect, geometry.selectedRegion)
        for negative in [true, false] {
            let stages = geometry.zones.filter { $0.id.hasPrefix("\(negative)-") }
            XCTAssertEqual(stages.count, binding.stageCount)
            XCTAssertTrue(stages.dropLast().allSatisfy { $0.fill == .solid })
            XCTAssertEqual(stages.last?.fill, negative ? .fadeNegative : .fadePositive)
            XCTAssertGreaterThan(stages.first!.intensity, stages.last!.intensity)
        }
        var continuous = SpiraConfiguration.demo.defaultProfile.gestureBindings[3]
        continuous.interaction = .continuous(.init(actionID: "control.volume")); continuous.editingPolicy = .unrestricted
        continuous.tuning = ContinuousControlTuning.defaults(for: continuous.interaction)
        let continuousGeometry = TrackpadSurfaceGeometry(snapshot: snapshot(continuous))
        XCTAssertTrue(continuousGeometry.isContinuous)
        XCTAssertEqual(continuousGeometry.layers.count, 2)
        XCTAssertEqual(continuousGeometry.zones.first?.fill, .continuous)
        XCTAssertNotNil(continuousGeometry.selectedRegion)
    }

    func testBandEndsFitInsideGlassCornersAtEveryStandardDepth() {
        let surface = TrackpadSurfaceCalibration.magicTrackpad
        let width = Double(surface.width), height = Double(surface.depth)
        let radius = TrackpadSurfaceCalibration.glassCornerRadius
        for var binding in SpiraConfiguration.demo.defaultProfile.gestureBindings {
            binding.configureCustomFixture(mode: .discrete)
            binding.configureCustomFixture(stageCount: 3)
            for depth in EdgeActivationRegion.depthOptions {
                var region = EdgeActivationRegion(edge: binding.startRegion, rect: binding.startRect)
                region.depth = depth
                binding.triggerSize = .init(depth: region.depth, length: region.length)
                let geometry = TrackpadSurfaceGeometry(snapshot: snapshot(binding))
                let bounds = geometry.bandBounds!
                let x0 = bounds.minX * width, x1 = bounds.maxX * width
                let y0 = bounds.minY * height, y1 = bounds.maxY * height
                let r = min(x1 - x0, y1 - y0) / 2
                for corner in [(x0 + r, y0 + r), (x1 - r, y0 + r), (x1 - r, y1 - r), (x0 + r, y1 - r)] {
                    for step in 0...32 {
                        let angle = Double(step) * .pi * 2 / 32
                        let x = corner.0 + r * cos(angle), y = corner.1 + r * sin(angle)
                        let cx = min(width - radius, max(radius, x))
                        let cy = min(height - radius, max(radius, y))
                        XCTAssertLessThanOrEqual(hypot(x - cx, y - cy), radius + 0.000001)
                    }
                }
                XCTAssertEqual(geometry.layers.first?.rect, bounds)
            }
        }
    }
    func testSwiftUISurfaceProjectionMatchesCornersAndInteriorPerspective() throws {
        let size = CGSize(width: 1000, height: 700)
        func expected(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
            let w = 1 + 0.2 * u + 0.1 * v
            return CGPoint(x: (200 + 500 * u + 30 * v) / w, y: (70 + 20 * u + 400 * v) / w)
        }
        let corners = [expected(0, 0), expected(1, 0), expected(1, 1), expected(0, 1)]
        let matrix = try XCTUnwrap(TrackpadSurfaceProjection.transform(size: size, corners: corners))
        for uv in [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1),
                   CGPoint(x: 0, y: 1), CGPoint(x: 0.3, y: 0.7), CGPoint(x: 0.5, y: 0.5)] {
            let x = uv.x * size.width, y = uv.y * size.height
            let w = x * matrix.m14 + y * matrix.m24 + matrix.m44
            let point = CGPoint(x: (x * matrix.m11 + y * matrix.m21 + matrix.m41) / w,
                                y: (x * matrix.m12 + y * matrix.m22 + matrix.m42) / w)
            XCTAssertEqual(point.x, expected(uv.x, uv.y).x, accuracy: 0.000001)
            XCTAssertEqual(point.y, expected(uv.x, uv.y).y, accuracy: 0.000001)
        }
        XCTAssertNil(TrackpadSurfaceProjection.transform(size: size, corners: []))
        XCTAssertNil(TrackpadSurfaceProjection.transform(size: size, corners: Array(repeating: .zero, count: 4)))
    }
    func testTrackpadColorsResolveWithLocalAppearanceAndRetainTransparency() {
        let light = SpiraColors.resolved(SpiraColors.trackpadBackdrop, dark: false)
        let dark = SpiraColors.resolved(SpiraColors.trackpadBackdrop, dark: true)
        XCTAssertEqual(light.redComponent, 223.0 / 255, accuracy: 0.001)
        XCTAssertEqual(dark.redComponent, 42.0 / 255, accuracy: 0.001)
        XCTAssertEqual(SpiraColors.resolved(SpiraColors.trackpadSelected, dark: true).alphaComponent, 0.88, accuracy: 0.001)
    }
    func testStageDisplayTogglePreservesActualActivationRegion() {
        let binding = SpiraConfiguration.demo.defaultProfile.gestureBindings.first!
        var value = snapshot(binding)
        value.showStages = false
        let geometry = TrackpadSurfaceGeometry(snapshot: value)
        XCTAssertTrue(geometry.zones.isEmpty)
        XCTAssertNotNil(geometry.selectedRegion)
        XCTAssertNotNil(geometry.anchors[binding.id])
    }
}
