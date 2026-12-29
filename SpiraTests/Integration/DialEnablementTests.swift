import XCTest

@MainActor final class DialEnablementTests: XCTestCase {
    private func frame(_ degrees: Double, time: Double) -> TouchFrame {
        let angle = -degrees * .pi / 180
        let x = 0.12 * cos(angle), y = 0.12 * sin(angle)
        return TouchFrame(deviceID: 1, time: time, fingers: [
            Finger(id: 1, x: 0.5 - x, y: 0.5 - y),
            Finger(id: 2, x: 0.5 + x, y: 0.5 + y)
        ])
    }

    func testDisabledAppPreservesMenuAndOtherGestures() async {
        var config = SpiraConfiguration.withSampleAppDials
        let before = config.resolvedDial(for: "com.apple.Safari")
        let gestures = config.resolvedGestures(for: "com.apple.Safari")
        config.profiles[1].setDialEnabled(false)
        let after = config.resolvedDial(for: "com.apple.Safari")
        XCTAssertFalseValue(after.isEnabled)
        XCTAssertEqual(after.configuration, before.configuration)
        XCTAssertEqual(after.actions, before.actions)
        XCTAssertEqual(config.resolvedGestures(for: "com.apple.Safari").map(\.binding), gestures.map(\.binding))
        XCTAssertTrueValue(config.resolvedDial(for: "com.apple.finder").isEnabled)
        XCTAssertTrueValue(config.resolvedDial(for: "unconfigured.app").isEnabled)
    }

    func testDisabledRotationHasNoEffectsAndReenableWaitsForNextContact() async {
        let engine = InteractionEngine()
        var dial = SpiraConfiguration.demo.resolvedDial(for: nil)
        dial.isEnabled = false
        for i in 0...30 {
            if i == 10 { dial.isEnabled = true }
            XCTAssertTrueValue(engine.process(frame(Double(i), time: Double(i) * 0.01),
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [], dial: dial) }).isEmpty)
        }
        XCTAssertTrueValue(engine.process(TouchFrame(deviceID: 1, time: 0.31, fingers: []),
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [], dial: dial) }).isEmpty)
        var showed = false
        for i in 0...30 {
            let effects = engine.process(frame(Double(i), time: 0.4 + Double(i) * 0.01),
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [], dial: dial) })
            showed = showed || effects.contains { if case .show = $0 { return true }; return false }
        }
        XCTAssertTrueValue(showed)
    }

    func testExplicitDialStateRoundTripsAndMissingStateIsRejected() async throws {
        var profile = SpiraConfiguration.withSampleAppDials.profiles[1]
        profile.setDialEnabled(false)
        let encoded = try JSONEncoder().encode(profile)
        XCTAssertEqual(try JSONDecoder().decode(AppProfile.self, from: encoded), profile)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "dial")
        let legacy = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(try JSONDecoder().decode(AppProfile.self, from: legacy))
    }

    func testDisablingDuringActiveRotationAppliesAfterLift() async {
        let engine = InteractionEngine()
        var dial = SpiraConfiguration.demo.resolvedDial(for: nil)
        var showed = false
        for i in 0...25 {
            if i == 15 { dial.isEnabled = false }
            let effects = engine.process(frame(Double(i), time: Double(i) * 0.01),
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [], dial: dial) })
            showed = showed || effects.contains { if case .show = $0 { return true }; return false }
        }
        XCTAssertTrueValue(showed)
        let lift = engine.process(TouchFrame(deviceID: 1, time: 0.26, fingers: []),
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [], dial: dial) })
        XCTAssertTrueValue(lift.contains { if case .inputPolicy(let policy) = $0 { return !policy.suppress && !policy.pointerFrozen }; return false })
        XCTAssertTrueValue(lift.contains { if case .finish(let completion) = $0 { return completion.action != nil }; return false })
        for i in 0...25 {
            XCTAssertTrueValue(engine.process(frame(Double(i), time: 0.3 + Double(i) * 0.01),
            interceptionReady: true,
            profile: { .init(context: .init(profileID: AppProfile.defaultID, bundleIdentifier: nil), gestures: [], dial: dial) }).isEmpty)
        }
    }

    func testSettingsToggleSavesWithoutDisablingProfileOrDeletingMenu() async {
        var saved = SpiraConfiguration.withSampleAppDials
        let model = SettingsFeatureModel(dependencies: .init(load: { saved }, configurationAccess: .memory(load: { saved }, acceptPrepared: { prepared in
                let next = prepared.candidate, previous = prepared.previous
                guard saved == previous else { throw ConfigurationStorageError.conflict }; saved = next
            }),
            chooseApplication: { nil }))
        await model.requestNavigation(.profile("safari"))
        let original = model.profile
        await model.setDialEnabled(false, profileID: model.selectedProfileID)
        XCTAssertFalseValue(saved.profiles[1].isDialEnabled)
        XCTAssertTrueValue(model.profile.isEnabled)
        XCTAssertEqual(model.profile.dial, original.dial)
        XCTAssertEqual(model.profile.gestureBindings, original.gestureBindings)
        await model.setDialEnabled(true, profileID: model.selectedProfileID)
        XCTAssertTrueValue(saved.profiles[1].isDialEnabled)
    }
}
