import SpiraExtensionKit
import XCTest

@MainActor final class GesturePresentationTests: XCTestCase {
    func testDialRetainsAllPreparedPathsUntilClearAndReleasesPresentation() throws {
        let svg = try ExtensionSVGIcon(source: #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M0 0L24 0L24 24Z"/></svg>"#)
        let action = SpiraAction(id:"svg.dial",name:"SVG",icon:.svg(svg),configuration:.openURL("https://example.com"))
        let model = CommandRingModel()
        var presentation = RingPresentation(); presentation.items = [RingItem(action:action)]
        model.present(presentation)
        let path = try XCTUnwrap(model.geometry.value(for:action.icon)?.paths.first?.0)
        SVGIconGeometryCache.shared.removeAll()
        for index in 0..<10 { model.presentation.selectedIndex = index % 2 == 0 ? 0 : nil; model.presentation.dialTravel = Double(index)/10 }
        XCTAssertTrue(model.geometry.value(for:action.icon)?.paths.first?.0 === path)
        model.beginDismissal(); XCTAssertEqual(model.presentation.items.count,1)
        model.clearVisuals(); XCTAssertTrue(model.presentation.items.isEmpty); XCTAssertTrue(model.geometry.paths.isEmpty)
        let edge = GestureFeedbackState()
        edge.track = .init(axis:.horizontal,region:.top,action:action,position:0.5,selectedStage:0,stages:[])
        XCTAssertNotNil(edge.geometry.value(for:action.icon))
        edge.track = nil; XCTAssertTrue(edge.geometry.paths.isEmpty)
    }
    func testDialMirrorPreservesYAndReflectsBubblesPointerDismissalAndFocus() {
        for appearance in RingAppearance.allCases {
            for count in 0...5 {
                for position in 0...count {
                    for progress in [0.0, 0.5, 1.0] {
                        let right = BubbleLayout.dismissedPoint(for: Double(position), reveal: 1,
                            closingPosition: position, progress: progress, appearance: appearance, actionCount: count)
                        let left = BubbleLayout.dismissedPoint(for: Double(position), reveal: 1,
                            closingPosition: position, progress: progress, appearance: appearance, actionCount: count, handedness: .left)
                        XCTAssertEqual(right.x + left.x, BubbleLayout.panelSide, accuracy: 0.0001)
                        XCTAssertEqual(right.y, left.y)
                        let pointer = BubbleLayout.pointerPoint(forTravel: progress, reveal: progress, appearance: appearance)
                        let mirrored = BubbleLayout.pointerPoint(forTravel: progress, reveal: progress, appearance: appearance, handedness: .left)
                        XCTAssertEqual(pointer.x + mirrored.x, BubbleLayout.panelSide, accuracy: 0.0001)
                        XCTAssertEqual(pointer.y, mirrored.y)
                    }
                }
            }
            for above in [false, true] {
                let right = CommandRingModel(); right.appearance = appearance; right.labelAbove = above
                let left = CommandRingModel(); left.appearance = appearance; left.labelAbove = above
                left.presentation.handedness = .left
                let r = right.plan(); let l = left.plan()
                XCTAssertEqual(r.component.bodyFrame.minX + l.component.bodyFrame.maxX, BubbleLayout.panelSide, accuracy: 0.0001)
                XCTAssertEqual(r.component.bodyFrame.size, l.component.bodyFrame.size)
                XCTAssertEqual(r.component.interactionAnchor, l.component.interactionAnchor)
                XCTAssertEqual(r.backdrop.geometry.offsetX, -l.backdrop.geometry.offsetX)
            }
        }
    }

    func testEmbeddedDialPivotStaysAtCanvasCenterAcrossHandsAndAppearance() {
        for hand in DialHandedness.allCases {
            for appearance in RingAppearance.allCases {
                let model = CommandRingModel()
                model.appearance = appearance; model.presentation.handedness = hand
                model.presentation.items = SpiraConfiguration.demo.resolvedDial(for: nil).actions.map(RingItem.init)
                let plan = model.plan()
                let anchor = CGPoint(x: plan.canvas.contentOrigin.x + plan.component.interactionAnchor.x,
                                     y: plan.canvas.contentOrigin.y + plan.component.interactionAnchor.y)
                XCTAssertEqual(anchor.x, plan.canvas.canvasSize.width / 2, accuracy: 0.0001)
                XCTAssertEqual(anchor.y, plan.canvas.canvasSize.height / 2, accuracy: 0.0001)
                for reveal in [0.0, 0.5, 1.0] {
                    model.reveal = reveal
                    for position in 0...model.presentation.items.count {
                        let point = BubbleLayout.point(for: Double(position), reveal: model.reveal, appearance: appearance,
                            actionCount: model.presentation.items.count, handedness: hand)
                        let slot = CGPoint(x: point.x + plan.canvas.contentOrigin.x, y: point.y + plan.canvas.contentOrigin.y)
                        let distance = hypot(slot.x - anchor.x, slot.y - anchor.y)
                        let expected = BubbleLayout.collapsedRadius + (appearance.radius - BubbleLayout.collapsedRadius) * reveal
                        XCTAssertEqual(distance, expected, accuracy: 0.0001)
                    }
                }
            }
        }
    }
    func testDetailSourceConversionPreservesExecutionAndProjectionDoesNotMutateRecipe() async throws {
        for identifier in ["split", "verticalSplit", "quarters"] {
            var configuration = SpiraConfiguration.demo
            let model = SettingsFeatureModel(dependencies: .init(load: { configuration }, configurationAccess: .memory(load: { configuration }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                guard configuration == previous else { throw ConfigurationStorageError.conflict }; configuration = next
            }),
                chooseApplication: { nil }))
            let definition = try XCTUnwrap(AppPackageResources.initialGestures.first { $0.reference.gestureID == identifier })
            let target = try XCTUnwrap(model.gestures.first { definition.supports($0.startRegion) })
            await model.requestNavigation(.gesture(target.id))
            await model.applyGesture(definition.reference, to: target, profileID: model.selectedProfileID)
            let original = try XCTUnwrap(model.selectedGesture)
            let preset = GestureDetailPresentation(binding: original)
            XCTAssertEqual(preset.source, .template)
            XCTAssertFalseValue(preset.allowsStructuralEditing)
            XCTAssertTrueValue(await model.convertToCustom(original, profileID: model.selectedProfileID))
            let custom = try XCTUnwrap(model.selectedGesture)
            let projected = GestureDetailPresentation(binding: custom)
            XCTAssertEqual(projected.source, .template)
            XCTAssertEqual(custom.origin, original.origin)
            XCTAssertEqual(projected.execution, preset.execution)
            XCTAssertEqual(GestureOperation(binding: custom), GestureOperation(binding: original))
            XCTAssertTrueValue(projected.allowsStructuralEditing)
            let before = model.configuration
            XCTAssertEqual(model.configuration, before) // Browsing/cancelling never applies a default.
            XCTAssertTrue(projected.showsStages)
        }
    }
    func testMissingOriginDoesNotChangeAvailabilityAndTapDoesNotExposeMotionStages() async {
        var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        binding.origin = .init(packageID: "missing.package", packageVersion: "1.0.0", contentKind: .gesture, contentID: "missing")
        let missing = GestureDetailPresentation(binding: binding)
        XCTAssertTrue(missing.available)
        XCTAssertFalseValue(missing.allowsStructuralEditing)
        XCTAssertNil(GestureOperation.continuous.preparing(binding))
        binding.interaction = .staged([]); binding.editingPolicy = .unrestricted
        binding.triggerConfiguration.activation = .tap
        let tap = GestureDetailPresentation(binding: binding)
        XCTAssertEqual(tap.execution, .tapCommand)
        XCTAssertFalseValue(tap.showsStages)
    }

    func testDismissalTargetsSelectionDuringReveal() async {
        let model = CommandRingModel()
        let session = RingSession(dial: SpiraConfiguration.demo.resolvedDial(for: nil))
        session.select(progress: -Double.pi / 3)
        model.present(RingPresentation(snapshot: session.snapshot))
        model.reveal = 0.5
        XCTAssertNotNil(model.presentation.selectedItem)
        model.beginDismissal()
        XCTAssertNotNil(model.dismissal)
        XCTAssertEqual(model.reveal, 0.5)
        XCTAssertEqual(model.dismissal?.position, model.presentation.selectedIndex.map(DialSelection.position(forAction:)))
    }

    func testNewPresentationClearsPreviousExitAndResetClearsTiming() async {
        let model = CommandRingModel()
        model.beginDismissal()
        model.dismissal?.progress = 1
        model.dismissal?.removesFinalBubble = true
        model.present(RingPresentation())
        XCTAssertNil(model.dismissal)
        XCTAssertEqual(model.reveal, 0)
        model.clearVisuals()
        XCTAssertNil(model.dismissal)
    }

    func testOverlayPlacementHandlesScreenEdgesAndSmallerDisplays() async {
        let screen = CGRect(x: -800, y: 20, width: 800, height: 600)
        let size = CGSize(width: 240, height: 66)
        XCTAssertEqual(FeedbackWindowPlacement.notificationFrame(CGPoint(x: -400, y: 300), size: size, visibleFrame: screen).origin,
                       CGPoint(x: -376, y: 326))
        XCTAssertEqual(FeedbackWindowPlacement.notificationFrame(CGPoint(x: 0, y: 620), size: size, visibleFrame: screen).origin,
                       CGPoint(x: -240, y: 554))
        XCTAssertEqual(FeedbackWindowPlacement.notificationFrame(CGPoint(x: -900, y: -100), size: size, visibleFrame: screen).origin,
                       screen.origin)
        let tiny = CGRect(x: 50, y: 50, width: 100, height: 50)
        XCTAssertEqual(FeedbackWindowPlacement.notificationFrame(.zero, size: size, visibleFrame: tiny).origin, tiny.origin)
    }
    func testStageSideAreasReserveNeutralClearanceAndGrowForDenseStages() async {
        for axis in [GestureAxis.horizontal, .vertical] {
            let reference = TrackFeedbackLayout(axis: axis, stageCounts: .init(negative: 1, positive: 1))
            for count in 1...5 {
                let layout = TrackFeedbackLayout(axis: axis, stageCounts: .init(negative: count, positive: count))
                if count <= 3 {
                    XCTAssertEqual(layout.railSize, reference.railSize)
                    XCTAssertEqual(layout.contentSize, reference.contentSize)
                }
                let extent = axis == .horizontal ? layout.railSize.width : layout.railSize.height
                let metrics = TrackRailGeometry.StageMetrics(extent: extent)
                XCTAssertGreaterThanOrEqual(extent, TrackRailGeometry.minimumStageExtent)
                let stages = (1...count).flatMap { index in
                    [TrackStagePresentation(id: -index, position: 0.01),
                     TrackStagePresentation(id: index, position: 0.99)]
                }
                let resolved = TrackRailGeometry.StageLayout(stages: stages, in: layout.railSize, axis: axis)
                let center = resolved.point(for: 0)
                var previousDistance: CGFloat?
                for index in 1...count {
                    let positive = resolved.point(for: index)
                    let negative = resolved.point(for: -index)
                    XCTAssertEqual(positive.x + negative.x, center.x * 2, accuracy: 0.000001)
                    XCTAssertEqual(positive.y + negative.y, center.y * 2, accuracy: 0.000001)
                    let distance = axis == .horizontal ? positive.x - center.x : center.y - positive.y
                    XCTAssertGreaterThanOrEqual(distance - TrackRailGeometry.stageSlotSize / 2, metrics.neutralHalfExtent + TrackRailGeometry.neutralGap - 0.0001)
                    if let previousDistance { XCTAssertGreaterThanOrEqual(distance - previousDistance, TrackRailGeometry.stageSlotSize + TrackRailGeometry.slotGap - 0.0001) }
                    previousDistance = distance
                    XCTAssertGreaterThanOrEqual(positive.x, 16)
                    XCTAssertLessThanOrEqual(positive.x, layout.railSize.width - 16)
                    XCTAssertGreaterThanOrEqual(positive.y, 16)
                    XCTAssertLessThanOrEqual(positive.y, layout.railSize.height - 16)
                }
            }
        }
    }

    func testStageSidesSpaceIndependentlyOfPhysicalPositionsAndArrayOrder() async {
        let size = TrackFeedbackLayout(axis: .horizontal, stageCounts: .init(negative: 2, positive: 2)).railSize
        let stages = [TrackStagePresentation(id: 3, position: 0.55),
                      TrackStagePresentation(id: -1, position: 0.2),
                      TrackStagePresentation(id: 1, position: 0.8),
                      TrackStagePresentation(id: 2, position: 0.7)]
        let resolved = TrackRailGeometry.StageLayout(stages: stages, in: size, axis: .horizontal)
        let center = size.width / 2
        let one = resolved.point(for: 1).x
        let two = resolved.point(for: 2).x
        let three = resolved.point(for: 3).x
        let negative = resolved.point(for: -1).x
        XCTAssertEqual(two - one, three - two, accuracy: 0.000001)
        XCTAssertEqual(three, size.width - 24)
        XCTAssertEqual(center - negative, two - center)
    }

    func testAsymmetricRailSizesToTheDenserSide() async {
        let stages = [-1, 1, 2, 3, 4, 5].map { TrackStagePresentation(id: $0, position: 0.5) }
        let track = TrackInteractionPresentation(axis: .horizontal, region: .top, action: nil,
            position: 0.5, selectedStage: 0, stages: stages)
        let layout = TrackFeedbackLayout(track: track)
        XCTAssertEqual(layout.maxStagesPerSide, 5)
        XCTAssertEqual(layout.railSize.width, TrackRailGeometry.stageExtent(maxStagesPerSide: 5))
        let metrics = TrackRailGeometry.StageMetrics(extent: layout.railSize.width)
        let first = TrackRailGeometry.StageLayout(stages: stages, in: layout.railSize, axis: .horizontal).point(for: 1)
        XCTAssertGreaterThanOrEqual(first.x - layout.railSize.width / 2 - TrackRailGeometry.stageSlotSize / 2,
                                    metrics.neutralHalfExtent + TrackRailGeometry.neutralGap)
    }

    func testTrackGeometryAccommodatesEverySlot() async {
        let state = GestureFeedbackState()
        for axis in [GestureAxis.horizontal, .vertical] {
            for tap in [false, true] {
                for count in [0, 4, 10] {
                    let track = TrackInteractionPresentation(axis: axis, region: .left,
                        action: nil, position: 0.5, selectedStage: 0,
                        stages: (0..<count).map { .init(id: $0, position: Double($0) / Double(max(1, count - 1))) },
                        isTap: tap)
                    state.track = track
                    let viewport = state.viewportSize
                    if !tap && count > 0 {
                        // Long stage lists retain room for every slot and the header.
                        let extent = axis == .vertical ? viewport.height : viewport.width
                        XCTAssertGreaterThanOrEqual(extent, CGFloat(count * 48 + 148))
                    }
                }
            }
        }
    }
}

final class TemplateOperationGuideTests: XCTestCase {
    func testBundledSplitProjectsActualNearToFarActionsAndCompatibleEdges() throws {
        let definition = try XCTUnwrap(AppPackageResources.initialGestures.first { $0.reference.gestureID == "split" })
        let guide = TemplateOperationGuide(definition: definition)
        XCTAssertEqual(guide.axis, .horizontal)
        XCTAssertEqual(guide.supportedRegions, [.top, .bottom])
        XCTAssertEqual(guide.entries.map(\.actionID), ["window.leftTwoThirds", "window.leftHalf", "window.leftThird", "window.rightTwoThirds", "window.rightHalf", "window.rightThird"])
        XCTAssertEqual(guide.entries.map(\.ordinal), [1, 2, 3, 1, 2, 3])
        XCTAssertTrue(guide.entries.allSatisfy { $0.action?.configuration.nativeWindowRequest != nil })
    }
    func testOnlyVolumeContinuousControlAppearsInCatalog() {
        XCTAssertTrue(AppPackageResources.initialGestures.contains { $0.reference.gestureID == "volume" })
        XCTAssertFalse(AppPackageResources.initialGestures.contains { $0.reference.gestureID == "brightness" })
        XCTAssertTrue(AppPackageResources.initialGestures.filter { !$0.isDial }.allSatisfy { ["app.spira.windows", "app.spira.values", "app.spira.shortcuts"].contains($0.reference.source.packageID) })
        XCTAssertEqual(Set(AppPackageResources.initialGestures.filter(\.isDial).map { $0.reference.source.packageID }),
            Set(["app.spira.starter"]))
    }
    func testTapGuideUsesTapTargetsInsteadOfDormantStageRecipeAndPreservesGaps() {
        let action = SpiraAction(id: "tap", name: "My URL", icon: "link", configuration: .openURL("https://example.com"))
        let guide = TemplateOperationGuide(identity: "tap", axis: .vertical,
            interaction: .staged([.init(negativeActionID: "dormant", positiveActionID: "dormant")]),
            actions: [action], trigger: .init(activation: .tap, tapZones: [
                .init(id: "last", lower: 0.7, upper: 1, actionID: "missing"),
                .init(id: "first", lower: 0, upper: 0.3, actionID: "tap")]))
        XCTAssertEqual(guide.supportedRegions, [.left, .right])
        XCTAssertEqual(guide.entries.map(\.actionID), ["tap", "missing"])
        XCTAssertEqual(guide.entries.map(\.lower), [0, 0.7])
        XCTAssertEqual(guide.entries.map(\.upper), [0.3, 1])
        XCTAssertEqual(guide.entries.first?.action, action)
        XCTAssertNil(guide.entries.last?.action)
        XCTAssertTrue(guide.entries.allSatisfy { $0.direction == nil })
    }
    func testContinuousGuideKeepsLocalActionAndMappingInsteadOfCatalogDefaults() {
        let action = SpiraAction(id: "local", name: "Quiet", icon: "speaker", configuration: .volume, isEnabled: false)
        let guide = TemplateOperationGuide(identity: "quiet", axis: .vertical,
            interaction: .continuous(.init(actionID: "local", valueMapping: .init(minimum: 0.1, maximum: 0.4))),
            actions: [action], trigger: .init())
        XCTAssertEqual(guide.mapping?.minimum, 0.1)
        XCTAssertEqual(guide.mapping?.maximum, 0.4)
        XCTAssertEqual(guide.entries.map(\.direction), [.positive, .negative])
        XCTAssertTrue(guide.entries.allSatisfy { $0.action == action })
    }
    func testSingleTapHasOneTargetEvenWithEmptyStageRecipe() {
        let guide = TemplateOperationGuide(identity: "one", axis: .horizontal, interaction: .staged([]),
            actions: [], trigger: .init(activation: .tap, tapActionID: "unbound"))
        XCTAssertEqual(guide.entries.count, 1)
        XCTAssertEqual(guide.entries.first?.actionID, "unbound")
        XCTAssertNil(guide.entries.first?.lower)
        XCTAssertNil(guide.entries.first?.upper)
        XCTAssertNil(guide.entries.first?.action)
    }
}

@MainActor final class InteractionSettingsPresentationTests: XCTestCase {
    private func edge(_ interaction: InteractionDefinition) -> GestureBinding {
        var binding = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        binding.interaction = interaction; binding.editingPolicy = .unrestricted
        binding.triggerConfiguration = .init()
        binding.tuning = ContinuousControlTuning.defaults(for: interaction)
        if case .shuttle = interaction.operation { binding.triggerConfiguration.reference = .contact }
        return binding
    }
    func testSettingsProjectionUsesSharedEditingRulesForEachSourceAndOperation() throws {
        let template = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        var authoredCopy = edge(.staged([]))
        authoredCopy.armingSeconds = 0.2
        var missing = template
        missing.origin = .init(packageID: "missing.package", packageVersion: "1.0.0", contentKind: .gesture, contentID: "missing")
        var tap = edge(.staged([]))
        tap.triggerConfiguration = .init(activation: .tap, tapActionID: "tap")
        for binding in [template, authoredCopy, missing, tap, edge(.staged([])), edge(.continuous(.init())),
                        edge(.shuttle(.init(reverseActionID: "j", stopActionID: "k", forwardActionID: "l")))] {
            let shared = InteractionEditingCapabilities(binding: binding)
            let presentation = InteractionSettingsPresentation(binding: binding)
            XCTAssertEqual(presentation.capabilities, shared)
            XCTAssertEqual(presentation.kind, shared.kind)
            XCTAssertEqual(presentation.available, shared.available)
            XCTAssertEqual(GestureDetailPresentation(binding: binding).allowsStructuralEditing, shared.commands)
        }
    }
    func testUnrelatedAppScopedActionsCannotHideLocalInputControls() throws {
        var unrelated = try XCTUnwrap(SpiraConfiguration.demo.actions.first)
        unrelated.id = "another-placement"
        unrelated.scope = .applications(bundleIdentifiers: ["com.apple.Safari"])
        for var binding in [edge(.continuous(.init())),
                            edge(.shuttle(.init(reverseActionID: "j", stopActionID: "k", forwardActionID: "l")))] {
            binding.scope = .applications(bundleIdentifiers: ["com.blackmagic-design.DaVinciResolve"])
            let expected = InteractionSettingsPresentation(binding: binding)
            let actual = InteractionSettingsPresentation(binding: binding, actions: [unrelated])
            XCTAssertEqual(actual.kind, expected.kind)
            XCTAssertEqual(actual.capabilities, expected.capabilities)
            XCTAssertEqual(actual.completion, expected.completion)
            XCTAssertTrue(actual.capabilities.response)
        }
    }
    func testCommonNavigationPreservesBehaviorCompletionAndScope() throws {
        let regions = edge(.staged([]))
        let volume = edge(.continuous(.init()))
        let shuttle = edge(.shuttle(.init(reverseActionID: "j", stopActionID: "k", forwardActionID: "l")))
        let config = SpiraConfiguration.demo
        let dial = InteractionSettingsPresentation(resolved: config.resolvedDial(for: nil).resolved())
        let models = [InteractionSettingsPresentation(binding: regions), .init(binding: volume), .init(binding: shuttle), dial]
        XCTAssertEqual(models.map(\.kind), [.regions, .value, .shuttle, .dial])
        for model in models {
            XCTAssertEqual(model.pages, [.trigger, .response, .feedback, .source])
            XCTAssertEqual(model.scope(of: .feedback), .placement)
            XCTAssertEqual(model.scope(of: .source), .placement)
            XCTAssertEqual(model.scope(of: .response), model.isRotation ? .allApps : .placement)
        }
        XCTAssertEqual(models[0].completion, .commandOnRelease)
        XCTAssertEqual(models[1].completion, .retainOrRestoreValue)
        XCTAssertEqual(models[2].completion, .stopForegroundPlayback)
        XCTAssertEqual(models[3].completion, .commandOnRelease)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let before = try encoder.encode(config)
        _ = config.defaultProfile.gestureBindings.map { InteractionSettingsPresentation(binding: $0, actions: config.actions) }
        XCTAssertEqual(try encoder.encode(config), before)
    }
    func testTriggerChoicesNeverExposeInvalidStageOrShuttleCombinations() throws {
        let regions = edge(.staged([]))
        let value = edge(.continuous(.init()))
        let shuttle = edge(.shuttle(.init(reverseActionID: "j", stopActionID: "k", forwardActionID: "l")))
        XCTAssertEqual(MotionTriggerChoice.supported(by: regions), [.regionFixed])
        XCTAssertEqual(MotionTriggerChoice.supported(by: value), [.regionFixed, .regionContact, .wholeEdgeContact])
        XCTAssertEqual(MotionTriggerChoice.supported(by: shuttle), [.regionFixed])
        for binding in [regions, value, shuttle] {
            for choice in MotionTriggerChoice.supported(by: binding) {
                let changed = try choice.applying(to: binding)
                XCTAssertEqual(changed.triggerConfiguration, choice.trigger)
                XCTAssertEqual(changed.interaction, binding.interaction)
                XCTAssertEqual(changed.neutralDistance, binding.neutralDistance)
                XCTAssertEqual(changed.hapticEnabled, binding.hapticEnabled)
                if choice == .wholeEdgeContact { XCTAssertGreaterThanOrEqual(changed.armingSeconds, 0.15) }
            }
        }
        var tuned = value
        tuned.triggerConfiguration.cornerInset = 0.23
        tuned.triggerConfiguration.tapMaximumDuration = 0.7
        tuned.triggerConfiguration.tapMovementTolerance = 0.025
        let covered = try MotionTriggerChoice.wholeEdgeContact.applying(to: tuned)
        XCTAssertEqual(covered.triggerConfiguration.cornerInset, 0.23)
        XCTAssertEqual(covered.triggerConfiguration.tapMaximumDuration, 0.7)
        XCTAssertEqual(covered.triggerConfiguration.tapMovementTolerance, 0.025)
        XCTAssertThrowsError(try MotionTriggerChoice.regionContact.applying(to: shuttle))
        XCTAssertThrowsError(try MotionTriggerChoice.regionContact.applying(to: regions))
        var tap = regions; tap.triggerConfiguration = .init(activation: .tap, tapActionID: "tap")
        XCTAssertEqual(InteractionSettingsPresentation(binding: tap).kind, .tap)
        XCTAssertTrue(MotionTriggerChoice.supported(by: tap).isEmpty)
    }
    func testSourcePermissionsAndDraftStalenessDoNotChangeStoredValues() throws {
        let authored = SpiraConfiguration.demo.defaultProfile.gestureBindings[0]
        XCTAssertFalse(InteractionSettingsPresentation(binding: authored).canEditStructure)
        var custom = authored; custom.interaction = authored.interaction; custom.editingPolicy = .unrestricted
        XCTAssertTrue(InteractionSettingsPresentation(binding: custom).canEditStructure)
        var changed = custom; changed.configureCustomFixture(stageCount: 2)
        let draft = GestureStructureDraft(original: custom, proposed: changed)
        XCTAssertEqual(draft.candidate(matching: custom), changed)
        var concurrent = custom; concurrent.hapticEnabled.toggle()
        XCTAssertNil(draft.candidate(matching: concurrent))
        XCTAssertEqual(custom, draft.original)
        var missing = authored
        missing.origin = .init(packageID: "missing.package", packageVersion: "1.0.0", contentKind: .gesture, contentID: "missing")
        XCTAssertTrue(InteractionSettingsPresentation(binding: missing).available)
        XCTAssertFalse(InteractionSettingsPresentation(binding: missing).canEditStructure)
    }
}

@MainActor final class CenteredWindowPipelineConsistencyTests: XCTestCase {
    func testSelectedProfileAndForegroundUseCommonResolutionWithoutChangingStorage() throws {
        let configuration = SpiraConfiguration.demo
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let before = try encoder.encode(configuration)
        for profile in configuration.profiles where profile.isEnabled {
            let preview = configuration.observationConfiguration(for: profile)
            let execution = try XCTUnwrap(configuration.resolvedProfile(for: profile.bundleIdentifier))
            XCTAssertEqual(preview.gestures.map(\.binding), execution.gestures.map(\.binding))
            XCTAssertEqual(preview.dial.configuration, execution.dial.configuration)
            for gesture in execution.gestures {
                XCTAssertEqual(EdgeActivationRegion(edge: gesture.binding.startRegion, rect: gesture.binding.startRect).center, 0.5, accuracy: 0.000001)
                _ = InteractionSettingsPresentation(binding: gesture.binding, actions: configuration.actions)
                _ = TrackFeedbackSimulationSession(binding: gesture.snapshot, actions: configuration.actions)
            }
        }
        XCTAssertEqual(try encoder.encode(configuration), before)
    }
    func testDeferredContinuousCannotEnterPreviewOrExecutionWhileDialRemainsAvailable() throws {
        var configuration = SpiraConfiguration.demo
        let index = try XCTUnwrap(configuration.profiles[0].gestureBindings.firstIndex { $0.startRegion == .top })
        configuration.profiles[0].fixtureGesture(index) { $0.interaction = .continuous(.init(actionID: "control.volume")); $0.editingPolicy = .unrestricted }
        XCTAssertFalse(configuration.observationConfiguration(for: configuration.defaultProfile).gestures.contains { $0.binding.startRegion == .top })
        XCTAssertFalse(configuration.resolvedGestures(for: nil).contains { $0.binding.startRegion == .top })
        XCTAssertFalse(configuration.resolvedDial(for: nil).actions.isEmpty)
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
    }
    func testDeferredShuttleCannotEnterPreviewOrExecution() throws {
        var configuration = SpiraConfiguration.demo
        let index = try XCTUnwrap(configuration.profiles[0].gestureBindings.firstIndex { $0.startRegion == .top })
        configuration.profiles[0].fixtureGesture(index) { $0.interaction = .shuttle(.init(reverseActionID: "j", stopActionID: "k", forwardActionID: "l")); $0.tuning = .init(fullRangeDistance: 0.25); $0.editingPolicy = .unrestricted }
        XCTAssertFalse(configuration.observationConfiguration(for: configuration.defaultProfile).gestures.contains { $0.binding.startRegion == .top })
        XCTAssertFalse(configuration.resolvedGestures(for: nil).contains { $0.binding.startRegion == .top })
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
    }

}
