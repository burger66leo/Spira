import AppKit
import SpiraExtensionKit

// Compiled only into SpiraSettingsValidation, never the distributed Settings helper.
@MainActor enum SettingsHelperValidation {
    static func run(session: SettingsHelperSession, feature: SettingsFeatureModel, window: NSWindow) {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "--integration-evidence"), args.indices.contains(index + 1) else { exit(1) }
        let root = URL(fileURLWithPath: args[index + 1])
        Task { @MainActor in
            do {
                let deadline = Date().addingTimeInterval(30)
                while !loaded(window.contentView), Date() < deadline { try await Task.sleep(nanoseconds: 100_000_000) }
                guard let surface = loadedSurface(window.contentView), surface.hasLoadedSurface,
                      let reality = surface.reality else {
                    var info = diagnostics(window.contentView)
                    info["rootWindowNumber"] = String(window.windowNumber)
                    info["rootVisible"] = String(window.isVisible)
                    info["rootOcclusion"] = String(window.occlusionState.rawValue)
                    try write(root, "viewport-failure", info)
                    throw SettingsConnectionError.unavailable
                }
                let catalog = try feature.contentCatalog()
                guard !RuntimeEnvironment.allowsExternalControl(arguments: args, debugBuild: false, previewHost: RuntimeEnvironment.isPreviewHost),
                      feature.libraryCatalog == catalog,
                      Set(catalog.packages.map(\.id)) == Set(session.configuration.sourcePackages.map { $0.manifest.id }) else {
                    throw ValidationError.failed("Release Settings acquired an external development surface")
                }
                guard feature.presentedSheet == nil else { throw ValidationError.failed("package management opened") }
                guard let identitySnapshot = session.snapshot,
                      identitySnapshot.hostIdentity.status == .available,
                      identitySnapshot.hostIdentity.target == "SpiraSettingsIntegrationHost",
                      session.helperIdentity.status == .available,
                      session.helperIdentity.target == "SpiraSettingsValidation",
                      identitySnapshot.helperIdentity == session.helperIdentity,
                      identitySnapshot.hostIdentity.sourceContentSHA256 == session.helperIdentity.sourceContentSHA256 else {
                    throw ValidationError.failed("Settings host/helper embedded build identity mismatch")
                }
                let initial = session.configuration
                let revision = session.snapshot!.revision!
                var frames = 0
                let config = TrackpadObservationConfiguration(profileID: initial.defaultProfile.id,
                    gestures: initial.resolvedGestures(for: nil), dial: initial.resolvedDial(for: nil))
                let transport = session.touchTransport
                guard let token = transport.observe(config, { value in if !value.fingers.isEmpty { frames += 1 } }) else {
                    throw SettingsConnectionError.unavailable
                }
                try await Task.sleep(nanoseconds: 1_000_000_000)
                guard frames > 0 else { throw SettingsConnectionError.unavailable }
                try write(root, "helper-ready", ["pid": ProcessInfo.processInfo.processIdentifier,
                    "revision": revision, "frames": frames, "fullSettings": true,
                    "hostIdentity": try JSONSerialization.jsonObject(with: JSONEncoder().encode(identitySnapshot.hostIdentity)),
                    "helperIdentity": try JSONSerialization.jsonObject(with: JSONEncoder().encode(session.helperIdentity)),
                    "assetLoads": Int(surface.renderingDiagnostics["loads"] ?? "") ?? 0,
                    "viewportWidth": reality.bounds.width, "viewportHeight": reality.bounds.height,
                    "projectedCorners": Int(surface.renderingDiagnostics["corners"] ?? "") ?? 0])
                while !FileManager.default.fileExists(atPath: root.appendingPathComponent("close").path) {
                    try await Task.sleep(nanoseconds: 100_000_000)
                }
                if FileManager.default.fileExists(atPath: root.appendingPathComponent("package-lifecycle").path) {
                    try await verifyPackageLifecycle(session: session, root: root)
                    try FileManager.default.removeItem(at: root.appendingPathComponent("package-lifecycle"))
                }
                let beforeEdit = session.configuration
                let reviewed = try await session.prepare([
                    .applyGesture(reference: AppPackageResources.gestureReference(packageID: "app.spira.windows", gestureID: "split"), destination: .global, placement: .edge(.top)),
                    .dialEnabled(profileID: initial.defaultProfile.id, enabled: !initial.defaultProfile.isDialEnabled)
                ], previous: beforeEdit)
                let candidate = reviewed.prepared.candidate
                _ = try await session.confirm(reviewed)
                guard session.snapshot?.revision == reviewed.prepared.candidateRevision,
                      session.configuration.actions.map(\.id) == candidate.actions.map(\.id) else {
                    throw ValidationError.failed("reviewed candidate identity changed during commit")
                }
                let stale = SettingsServiceRequest(.configurationOperations([.dialEnabled(profileID: initial.defaultProfile.id, enabled: true)], revision: revision))
                do { try await session.command(stale); throw ValidationError.failed("stale accepted") }
                catch ValidationError.failed { throw ValidationError.failed("stale accepted") }
                catch { }
                var invalid = candidate; invalid.profiles = []
                do { _ = try await session.perform([.profileRemove(id: AppProfile.defaultID)], previous: candidate); throw ValidationError.failed("invalid accepted") }
                catch ValidationError.failed { throw ValidationError.failed("invalid accepted") }
                catch { }
                guard session.configuration == candidate else { throw ValidationError.failed("invalid changed cached configuration") }
                let pref = session.bool(.showMenuBar)
                try await session.command(.init(.preference(.showMenuBar, .boolean(!pref))))
                guard session.bool(.showMenuBar) != pref else { throw ValidationError.failed("preference not acknowledged") }
                // Rapid UI intents must commit in order before the following read barrier.
                for index in 0..<24 {
                    session.send(.init(.preference(.showMenuBar, .boolean(index.isMultiple(of: 2) ? pref : !pref))))
                }
                try await session.command(.init(.snapshot(revision: nil)))
                guard session.bool(.showMenuBar) != pref else { throw ValidationError.failed("rapid preference order reversed") }
                try await session.command(.init(.update(.automatic(true))))
                guard session.updates.automaticallyChecksForUpdates else { throw ValidationError.failed("update state not mirrored") }
                await feature.requestNavigation(.page(.settings))
                try await Task.sleep(nanoseconds: 100_000_000)
                await feature.requestNavigation(.page(.library))
                try await Task.sleep(nanoseconds: 100_000_000)
                await feature.requestNavigation(.page(.gestures))
                transport.stop(token)
                let stoppedAt = frames
                try await Task.sleep(nanoseconds: 200_000_000)
                guard frames == stoppedAt else { throw ValidationError.failed("callback after cancellation") }
                try write(root, "helper-saved", ["revision": session.snapshot!.revision!, "frames": frames,
                    "nativeCatalogVerified": true, "externalControlDisabled": true,
                    "candidateIdentityVerified": true, "staleRejected": true, "invalidRejected": true, "unsubscribeVerified": true, "commandOrderVerified": true,
                    "configuration": try JSONSerialization.jsonObject(with: JSONEncoder().encode(candidate))])
                window.performClose(nil)
            } catch {
                try? write(root, "failure", ["message": String(describing: error)])
                exit(1)
            }
        }
    }
    /// Runs through the authenticated App/helper session and its real isolated disk writer.
    private static func verifyPackageLifecycle(session: SettingsHelperSession, root: URL) async throws {
        var package = AppPackageResources.windows
        package.manifest.id = "org.example.settings-integration-svg"
        package.manifest.version = "1.0.0"
        let svg = try ExtensionSVGIcon(source: "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><path d='M2 2H22V22H2Z M8 8V16H16V8Z' fill-rule='evenodd'/></svg>")
        package.manifest.icon = .svg(svg)
        package.manifest.palette = try .init(foreground: .init("#FFFFFF"), background: .init("#503080"))
        package.gestures.append(.init(id: "dial", title: ["en": "Fixture Dial"], summary: ["en": "Two window operations."],
            definition: .dial(.init(operationIDs: Array(package.manifest.operations.prefix(2).map(\.id))))))
        package.manifest.gestures.append("gestures/dial.json")
        func commit(_ commands: [GestureConfigurationCommand]) async throws {
            let review = try await session.prepare(commands, previous: session.configuration)
            _ = try await session.confirm(review)
            _ = try await session.readConfiguration()
        }
        func reference(_ id: String) throws -> GestureSourceReference {
            .init(source: try GestureSourceAdapter.sourcePin(package), gestureID: id)
        }
        try await commit([.storePackage(package), .disable(profileID: AppProfile.defaultID, edge: .top)])
        let baseline = session.configuration
        let disk = try Data(contentsOf: root.appendingPathComponent("config.json"))
        let destination = ConfigurationDestination.application("org.example.UnconfiguredFixture")
        let cancelled = try await session.prepare([.applyGesture(reference: reference("split"), destination: destination, placement: .edge(.top))], previous: baseline)
        guard session.configuration == baseline,
              try Data(contentsOf: root.appendingPathComponent("config.json")) == disk,
              !baseline.profiles.contains(where: { destination.matches($0) }) else { throw ValidationError.failed("prepare wrote an App profile") }
        // Retain the old review to prove a source update cannot silently rebase it.
        try await commit([.applyGesture(reference: reference("split"), destination: .global, placement: .edge(.bottom)),
                          .applyGesture(reference: reference("split"), destination: destination, placement: .edge(.top)),
                          .applyGesture(reference: reference("dial"), destination: destination, placement: .dial)])
        let profile = session.configuration.profiles.first { destination.matches($0) }!
        try await commit([.disable(profileID: profile.id, edge: .top), .dial(profileID: profile.id, mutation: .haptic(false))])
        let personal = session.configuration.profiles
        package.manifest.version = "1.1.0"
        package.manifest.icon = .systemSymbol("star.fill")
        package.manifest.palette = try .init(foreground: .init("#FFFFFF"), background: .init("#204060"))
        try await commit([.storePackage(package)])
        guard session.configuration.profiles == personal else { throw ValidationError.failed("source update replaced personal settings") }
        do { _ = try await session.confirm(cancelled); throw ValidationError.failed("stale source review accepted") }
        catch is ConfigurationControlDiagnostic { }
        let beforeAdoption = session.configuration
        try await commit([.applyGesture(reference: reference("split"), destination: .global, placement: .edge(.bottom))])
        guard session.configuration.profiles.first(where: { destination.matches($0) }) == personal.first(where: { destination.matches($0) }),
              session.configuration.defaultProfile.edges[.top] == beforeAdoption.defaultProfile.edges[.top],
              session.configuration.defaultProfile.dialOverride == beforeAdoption.defaultProfile.dialOverride,
              session.configuration.defaultProfile.edges[.bottom]?.settings?.appearance.icon == package.manifest.icon,
              session.configuration.defaultProfile.edges[.bottom]?.settings?.appearance.palette == package.manifest.palette else {
            throw ValidationError.failed("selected replacement changed unrelated parts")
        }
        let adopted = session.configuration.profiles
        try await commit([.removePackage(id: package.manifest.id)])
        guard session.configuration.profiles == adopted else { throw ValidationError.failed("source removal replaced personal settings") }
        let inputProof = try await verifyLocalInput(session:session, root:root)
        try write(root, "package-lifecycle", ["inputTuning": inputProof, "preparedWithoutWrite": true, "missingProfileCreatedOnConfirm": true,
            "appAndGlobalApplied": true, "staleReviewRejected": true, "updatePreservedPersonalSettings": true,
            "selectedReplacementOnly": true, "removalPreservedPersonalSettings": true,
            "configuration": try JSONSerialization.jsonObject(with: JSONEncoder().encode(session.configuration))])
    }
    /// Public CLI and Settings both reach this same isolated store through their real transports.
    private static func verifyLocalInput(session: SettingsHelperSession, root: URL) async throws -> [String: Bool] {
        func commit(_ commands: [GestureConfigurationCommand]) async throws {
            let review = try await session.prepare(commands, previous: session.configuration)
            _ = try await session.confirm(review); _ = try await session.readConfiguration()
            guard session.configuration == review.prepared.candidate else { throw ValidationError.failed("App candidate/readback mismatch") }
        }
        func binding(_ id: String, _ edge: GestureStartRegion) throws -> GestureBinding {
            let view = try ConfigurationResolver.resolve(session.configuration, mode: .inspect(target: .profile(id)))
            return try view.edges.first { $0.binding.startRegion == edge }.map(\.binding) ?? { throw ValidationError.failed("missing input owner") }()
        }
        let volume = AppPackageResources.gestureReference(packageID: "app.spira.values", gestureID: "volume")
        let window = AppPackageResources.gestureReference(packageID: "app.spira.windows", gestureID: "split")
        try await commit([.applyGesture(reference: volume, destination: .global, placement: .edge(.bottom)),
            .patch(profileID: AppProfile.defaultID, edge: .bottom, parameters: .init(values: [.speed: .number(1.5), .neutralDistance: .number(0.18), .armingSeconds: .number(0.27), .hapticEnabled: .boolean(false), .freezePointer: .boolean(false)]), presentation: nil, valueMapping: nil),
            .disable(profileID: AppProfile.defaultID, edge: .bottom)])
        let global = try binding(AppProfile.defaultID, .bottom)
        let destination = ConfigurationDestination.application("org.example.HelperTuning")
        let previous = session.configuration, original = try Data(contentsOf: root.appendingPathComponent("config.json"))
        let cancelled = try await session.prepare([.applyGesture(reference: volume, destination: destination, placement: .edge(.bottom))], previous: previous)
        guard session.configuration == previous, try Data(contentsOf: root.appendingPathComponent("config.json")) == original,
              !session.configuration.profiles.contains(where: { destination.matches($0) }) else { throw ValidationError.failed("App preparation created a Profile") }
        _ = try await session.confirm(cancelled); _ = try await session.readConfiguration()
        let id = session.configuration.profiles.first { destination.matches($0) }!.id
        let captured = try binding(id, .bottom)
        guard captured.tuning == global.tuning, captured.armingSeconds == global.armingSeconds,
              captured.hapticEnabled == global.hapticEnabled, !captured.isEnabled,
              captured.triggerSize == global.triggerSize, session.configuration.profiles.first(where: { $0.id == id })?.edges[.top] == nil else {
            throw ValidationError.failed("App input capture/disabled/edge size differs")
        }
        try await commit([.patch(profileID: AppProfile.defaultID, edge: .bottom, parameters: .init(values: [.speed: .number(2)]), presentation: nil, valueMapping: nil)])
        guard try binding(id,.bottom).tuning == captured.tuning else { throw ValidationError.failed("Local input followed Global") }
        try await commit([.applyGesture(reference: volume, destination: destination, placement: .edge(.bottom))])
        guard try binding(id,.bottom).tuning == captured.tuning else { throw ValidationError.failed("App same-route replacement reset input") }
        let stale = try await session.prepare([.applyGesture(reference: window, destination: destination, placement: .edge(.top))], previous: session.configuration)
        try await commit([.patch(profileID: AppProfile.defaultID, edge: .top, parameters: .init(values: [.armingSeconds: .number(0.23)]), presentation: nil, valueMapping: nil)])
        do { _ = try await session.confirm(stale); throw ValidationError.failed("Global edit silently rebased App review") }
        catch is ConfigurationControlDiagnostic { }
        let missing = ConfigurationDestination.application("org.example.HelperConcurrent")
        let concurrent = try await session.prepare([.applyGesture(reference: window, destination: missing, placement: .edge(.top))], previous: session.configuration)
        try await commit([.profileCreate(id: "helper.concurrent", bundleIdentifier: missing.bundleIdentifier!)])
        do { _ = try await session.confirm(concurrent); throw ValidationError.failed("Concurrent Profile creation silently rebased review") }
        catch is ConfigurationControlDiagnostic { }
        try await commit([.storeOffer("app.spira.resolve")])
        let resolve = ConfigurationDestination.application("com.blackmagic-design.DaVinciResolve")
        let resolveID = session.configuration.profiles.first { resolve.matches($0) }!.id
        try await commit([.applyGesture(reference: volume, destination: resolve, placement: .edge(.top)),
            .patch(profileID: resolveID, edge: .top, parameters: .init(values: [.speed: .number(1.5), .neutralDistance: .number(0.18), .armingSeconds: .number(0.29), .hapticEnabled: .boolean(false)]), presentation: nil, valueMapping: nil)])
        let before = try binding(resolveID,.top)
        let shuttle = AppPackageResources.gestureReference(packageID: "app.spira.resolve", gestureID: "shuttle")
        try await commit([.applyGesture(reference: shuttle, destination: resolve, placement: .edge(.top))])
        let after = try binding(resolveID,.top)
        guard after.tuning == .init(fullRangeDistance:0.25), after.armingSeconds == before.armingSeconds,
              after.hapticEnabled == before.hapticEnabled else { throw ValidationError.failed("App cross-route tuning/common input differs") }
        let projection = InteractionSettingsPresentation(binding: after, actions: session.configuration.actions)
        guard projection.kind == .shuttle, projection.capabilities.response else {
            throw ValidationError.failed("Settings hid Shuttle tuning because of another placement's scope")
        }
        // Use the actual Settings editor draft -> semantic command path, including Shuttle neutral edits.
        var edited = after; edited.tuning = .init(fullRangeDistance:0.8, neutralDistance:0.19)
        try await commit(GestureConfigurationCommand.editing(edited, profileID:resolveID, in:session.configuration))
        guard try binding(resolveID,.top).tuning == edited.tuning else { throw ValidationError.failed("Settings lost Shuttle neutral edit") }
        let tuned = try binding(resolveID,.top)
        try await commit([.patch(profileID:resolveID, edge:.top, parameters:.init(values:[.speed:.number(2.2),.neutralDistance:.number(0.1)]), presentation:nil, valueMapping:nil)])
        var expected = tuned; expected.tuning = ContinuousControlTuning.defaults(for:tuned.interaction)
        guard try binding(resolveID,.top) == expected else { throw ValidationError.failed("Settings reset changed other input/content") }
        try await commit([.customize(profileID:resolveID, edge:.top)])
        let custom = try binding(resolveID,.top)
        let prepared = GestureOperation.continuous.preparing(custom)!
        try await commit(GestureConfigurationCommand.editing(prepared, profileID:resolveID, in:session.configuration))
        guard try binding(resolveID,.top).tuning == .init(), try binding(resolveID,.top).armingSeconds == custom.armingSeconds else { throw ValidationError.failed("Manual mode switch retained old calibration or reset common input") }
        try await commit([.inherit(profileID:id, edge:.bottom)])
        guard session.configuration.profiles.first(where:{$0.id==id})?.edges[.bottom] == nil,
              try binding(id,.bottom).tuning == binding(AppProfile.defaultID,.bottom).tuning else { throw ValidationError.failed("Return to Global retained a local owner") }
        return ["candidateReadbackParity":true,"prepareAndCancelNoWrite":true,"globalCaptureIndependent":true,
                "sameRouteRetained":true,"crossRouteDefaults":true,"disabledStateRetained":true,"sharedSizeStillInherited":true,
                "globalEditRejectedStaleReview":true,"concurrentProfileRequiresFreshReview":true,"shuttleEditorNeutralSaved":true,
                "manualModeSwitch":true,"selectiveReset":true,"returnToGlobal":true]
    }
    private static func loaded(_ view: NSView?) -> Bool { loadedSurface(view)?.hasLoadedSurface == true }
    private static func loadedSurface(_ view: NSView?) -> TrackpadHostView? {
        guard let view else { return nil }
        if let host = view as? TrackpadHostView { return host }
        return view.subviews.lazy.compactMap { loadedSurface($0) }.first
    }
    /// Called only by the dedicated validation helper after real owner disconnection.
    static func verifyOwnerLoss(session: SettingsHelperSession) async {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "--integration-evidence"), args.indices.contains(index + 1) else { exit(1) }
        let root = URL(fileURLWithPath: args[index + 1])
        do {
            guard session.disconnected else { throw ValidationError.failed("owner loss was not observed") }
            let previous = session.configuration
            do {
                _ = try await session.perform([.dialEnabled(profileID: previous.defaultProfile.id, enabled: !previous.defaultProfile.isDialEnabled)], previous: previous)
                throw ValidationError.failed("save accepted without owner")
            } catch SettingsConnectionError.unavailable {
                guard session.configuration == previous else { throw ValidationError.failed("failed save changed cached configuration") }
                let review = ConfigurationReview(handle: UUID(), prepared: try ConfigurationPlanner.prepared(previous, previous: previous))
                do { _ = try await session.confirm(review); throw ValidationError.failed("confirmation accepted without owner") }
                catch SettingsConnectionError.unavailable { }
                guard session.configuration == previous else { throw ValidationError.failed("failed confirmation changed cached configuration") }
                try write(root, "owner-loss-rejection", ["saveRejected": true, "confirmRejected": true, "disconnected": true])
            }
        } catch {
            try? write(root, "failure", ["message": String(describing: error)])
            exit(1)
        }
    }
    private static func diagnostics(_ view: NSView?) -> [String: String] {
        guard let view else { return [:] }
        if let host = view as? TrackpadHostView { return host.renderingDiagnostics }
        for child in view.subviews { let info = diagnostics(child); if !info.isEmpty { return info } }
        return [:]
    }
    private static func write(_ root: URL, _ name: String, _ value: [String: Any]) throws {
        try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
            .write(to: root.appendingPathComponent(name + ".json"), options: .atomic)
    }
    enum ValidationError: Error { case failed(String) }
    static func cleanup() {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "--integration-evidence"), args.indices.contains(index + 1),
              let data = try? Data(contentsOf: URL(fileURLWithPath: args[index + 1]).appendingPathComponent("host-ready.json")),
              let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let ownerPID = info["pid"] as? NSNumber, kill(ownerPID.int32Value, 0) != 0,
              let domain = info["preferenceDomain"] as? String,
              domain.hasPrefix("SpiraSettingsIntegration."),
              UUID(uuidString: String(domain.dropFirst("SpiraSettingsIntegration.".count))) != nil else { return }
        UserDefaults.standard.removePersistentDomain(forName: domain)
    }
}
