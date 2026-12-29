import Combine
import Foundation
import Sparkle

/// Main-process owner of Sparkle. Settings compiles only AppUpdatePresentation.
@MainActor final class AppUpdateService: AppUpdatePresentation, SPUUpdaterDelegate {
    override init() {
        super.init()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        installedVersion = "\(version) (\(build))"
    }
    override func automaticChanged() {
        guard let updater = controller?.updater, updater.automaticallyChecksForUpdates != automaticallyChecksForUpdates else { return }
        updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
    }
    override func betaChanged() {
        guard started else { return }
        try? PreferenceStore().write(.boolean(includesBetaUpdates), for: .includeBetaUpdates)
        controller?.updater.resetUpdateCycle()
    }
    private var controller: SPUStandardUpdaterController?
    private var checkObservation: AnyCancellable?
    private var automaticObservation: AnyCancellable?
    private var started = false

    func start() {
        #if SPIRA_CONTRIBUTOR_BUILD
        // A contributor build must never replace itself with an official binary.
        return
        #else
        guard PreferenceStore.acceptanceRoot == nil, !started, RuntimeEnvironment.allowsAppUpdates(environment: ProcessInfo.processInfo.environment),
              let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String,
              let url = URL(string: feed), url.scheme == "https", url.host != nil,
              let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
              Data(base64Encoded: key)?.count == 32 else { return }
        // Beta delivery is paused. Retain the stored opt-in for future channel support.
        includesBetaUpdates = false
        started = true
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        isConfigured = true
        automaticObservation = controller.updater.publisher(for: \.automaticallyChecksForUpdates)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.automaticallyChecksForUpdates = $0 }
        checkObservation = controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.canCheckForUpdates = $0 }
        #endif
    }

    override func checkForUpdates() { controller?.checkForUpdates(nil) }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        // Always use Sparkle's stable channel, including for previously opted-in installs.
        []
    }
}
