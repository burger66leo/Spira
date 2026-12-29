import XCTest
import SpiraExtensionKit

@MainActor final class GestureBehaviorTemplateTests: XCTestCase {
    private final class Memory {
        var configuration = SpiraConfiguration.demo
        var writes = 0
        var dependencies: SettingsDependencies {
            .init(load: { self.configuration }, configurationAccess: .memory(load: { self.configuration }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                guard self.configuration == previous else { throw ConfigurationStorageError.conflict }
                try ConfigurationValidator.validate(next); self.configuration = next; self.writes += 1
            }), chooseApplication: { nil }, contentCatalog: { config, locale, _ in try .fixture(configuration: config, locale: locale) })
        }
    }
    func testWindowTemplateReplacementPreservesTriggerSizeOverride() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("bottom"))
        var binding = try XCTUnwrap(model.selectedGesture)
        binding.triggerSize = .init(depth: 0.1, length: 0.4)
        XCTAssertTrueValue(await model.updateGesture(binding, profileID: model.selectedProfileID))
        let definition = try XCTUnwrap(AppPackageResources.initialGestures.first { $0.reference.gestureID == "quarters" })
        XCTAssertTrueValue(await model.applyGesture(definition.reference, to: try XCTUnwrap(model.selectedGesture), profileID: model.selectedProfileID))
        XCTAssertEqual(model.selectedGesture?.triggerSize, binding.triggerSize)
    }
    func testBundledTemplatesPersistIndependentExecutionAndEditingSnapshots() async throws {
        let memory = Memory()
        let model = SettingsFeatureModel(dependencies: memory.dependencies)
        for definition in AppPackageResources.initialGestures.filter({ !$0.isDial }) {
            let binding = try XCTUnwrap(model.gestures.first { definition.supports($0.startRegion) })
            await model.requestNavigation(.gesture(binding.id))
            XCTAssertTrueValue(await model.applyGesture(definition.reference, to: binding, profileID: model.selectedProfileID))
            let applied = try XCTUnwrap(model.selectedGesture)
            XCTAssertEqual(applied.origin, definition.origin)
            XCTAssertFalse(applied.editingPolicy.allowsStructuralChanges)
            XCTAssertEqual(applied.interaction, applied.interaction.editableCopy)
            XCTAssertNotNil(applied.resolvedGesture())
            let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(applied)) as? [String: Any])
            XCTAssertNotNil(encoded["interaction"])
            XCTAssertNotNil(encoded["editingPolicy"])
            XCTAssertNil(encoded["behavior"])

        }
        let reopened = try JSONDecoder().decode(SpiraConfiguration.self, from: JSONEncoder().encode(memory.configuration))
        XCTAssertEqual(reopened, memory.configuration)
        try ConfigurationValidator.validate(reopened)
    }

    func testAppliedWindowSnapshotKeepsSizeAndEditsOnReopen() async throws {
        let memory = Memory(), model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("bottom"))
        var edited = try XCTUnwrap(model.selectedGesture)
        edited.triggerSize = .init(depth: 0.1, length: 0.4)
        edited.armingSeconds = 0.4
        XCTAssertTrueValue(await model.updateGesture(edited, profileID: model.selectedProfileID))
        let reopened = try JSONDecoder().decode(SpiraConfiguration.self, from: JSONEncoder().encode(memory.configuration))
        memory.configuration = reopened; model.refresh()
        XCTAssertEqual(model.selectedGesture?.triggerSize, .init(depth: 0.1, length: 0.4))
        XCTAssertEqual(model.selectedGesture?.armingSeconds, 0.4)
        XCTAssertNotNil(model.selectedGesture?.authoredOrigin)
    }

    func testTemplatesHaveStableProviderIdentityAndRespectAxes() async {
        let definitions = AppPackageResources.initialGestures
        XCTAssertEqual(Set(definitions.map(\.reference)).count, definitions.count)
        let split = definitions.first { $0.reference.gestureID == "split" }!
        let size = definitions.first { $0.reference.gestureID == "size" }!
        XCTAssertTrueValue(split.supports(.top)); XCTAssertFalseValue(split.supports(.left))
        XCTAssertTrueValue(size.supports(.left)); XCTAssertFalseValue(size.supports(.bottom))
    }
    func testApplyingTemplateReplacesLocalValueRetainsDisabledAndPreservesTriggerSize() async throws {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("top"))
        var binding = model.selectedGesture!
        binding.isEnabled = false; binding.triggerSize = .init(depth: 0.1, length: 0.4)
        XCTAssertTrueValue(await model.updateGesture(binding, profileID: model.selectedProfileID))
        let template = AppPackageResources.initialGestures.first { $0.reference.gestureID == "quarters" }!
        await model.applyGesture(template.reference, to: binding, profileID: model.selectedProfileID)
        let result = model.selectedGesture!
        XCTAssertNotNil(result.authoredOrigin); XCTAssertEqual(result.mode, .discrete)
        XCTAssertFalse(result.isEnabled); XCTAssertEqual(result.triggerSize, binding.triggerSize)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(result)) as? [String: Any])
        XCTAssertNil(json["behavior"]); XCTAssertNotNil(json["interaction"]); XCTAssertNotNil(json["scope"]); XCTAssertNil(json["presetID"])
        await model.convertToCustom(result, profileID: model.selectedProfileID)
        XCTAssertNil(model.selectedGesture!.authoredOrigin)
        let expected = result.interaction
        let custom = model.selectedGesture!
        let mapping = Dictionary(zip(result.referencedActionIDs, custom.referencedActionIDs), uniquingKeysWith: { first, _ in first })
        XCTAssertEqual(custom.interaction, expected.remappingActions(mapping))
        XCTAssertTrueValue(Set(custom.referencedActionIDs).isDisjoint(with: Set(result.referencedActionIDs)))
    }
    func testIncompatibleTemplateDoesNotWriteOrChangeSelection() async {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("left"))
        let before = model.selectedGesture!
        await model.applyGesture(AppPackageResources.initialGestures.first { $0.reference.gestureID == "split" }!.reference, to: before, profileID: model.selectedProfileID)
        XCTAssertEqual(model.selectedGesture, before); XCTAssertEqual(memory.writes, 0)
    }
    func testCustomWindowActionsAreDetachedAndRoundTrip() async throws {
        let memory = Memory(); let model = SettingsFeatureModel(dependencies: memory.dependencies)
        await model.requestNavigation(.gesture("top"))
        let source = model.selectedGesture!
        let originalActions = memory.configuration.actions
        await model.convertToCustom(source, profileID: model.selectedProfileID)
        let custom = model.selectedGesture!
        XCTAssertTrueValue(Set(custom.referencedActionIDs).isDisjoint(with: Set(source.referencedActionIDs)))
        var action = try XCTUnwrap(model.configuration.action(custom.negativeActionIDs[0]))
        action.configuration = .windowLayout(.init(width: 0.65, height: 0.85, horizontal: .right, margin: 16))
        XCTAssertTrueValue(await model.updateAction(action))
        for original in originalActions where !source.referencedActionIDs.contains(original.id) {
            XCTAssertEqual(model.configuration.action(original.id), original)
        }
        XCTAssertTrue(source.referencedActionIDs.allSatisfy { model.configuration.action($0) == nil })
        let roundTrip = try JSONDecoder().decode(SpiraConfiguration.self, from: JSONEncoder().encode(model.configuration))
        XCTAssertEqual(roundTrip, model.configuration)
    }

    func testMissingSourceDoesNotChangeLocalExecutionOrEditingPolicy() throws {
        var configuration = SpiraConfiguration.demo
        configuration.sourceEntries = []
        try ConfigurationValidator.validate(configuration)
        XCTAssertFalse(configuration.resolvedGestures(for: nil).isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(SpiraConfiguration.self, from: JSONEncoder().encode(configuration)), configuration)
    }

    func testBuiltInTemplateCannotSilentlyRunAnUnrelatedMappedAction() async {
        var configuration = SpiraConfiguration.demo
        let top = configuration.defaultProfile.gestureBindings[0]
        let id = top.negativeActionIDs[0]
        let index = configuration.actions.firstIndex { $0.id == id }!
        configuration.fixtureAction(index) { $0.configuration = .shellCommand(command: "echo unexpected", workingDirectory: nil) }
        XCTAssertThrowsError(try ConfigurationValidator.validate(configuration))
    }

    func testTemplatesProduceValidResolvableBindings() async throws {
        let model = SettingsFeatureModel(dependencies: .init(load: { .demo }, configurationAccess: .memory(load: { .demo }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous

            }),
            chooseApplication: { nil }))
        for definition in AppPackageResources.initialGestures.filter({ !$0.isDial }) {
            let original = model.configuration.defaultProfile.gestureBindings.first { definition.supports($0.startRegion) }!
            await model.applyGesture(definition.reference, to: original, profileID: model.selectedProfileID)
            let binding = model.configuration.defaultProfile.gestureBindings.first { $0.id == original.id }!
            XCTAssertEqual(binding.id, original.id)
            XCTAssertEqual(binding.startRect, original.startRect)
            XCTAssertNotNil(binding.authoredOrigin)
            try ConfigurationValidator.validate(model.configuration)
        }
    }
}
