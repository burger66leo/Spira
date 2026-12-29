import AppKit
import UniformTypeIdentifiers
import SpiraExtensionKit
import SpiraExtensionIO

/// The only settings composition that can access persistent stores and system dialogs.
enum SettingsLiveComposition {
    private static let processRunner = CommandProcessRunner()
    static func shutdown() async { await processRunner.shutdown() }
    @MainActor static func requestTermination() {
        // terminateLater enters an AppKit modal loop. Return from the current
        // MainActor/GCD job first so the asynchronous shutdown task can execute.
        NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0, inModes: [.common])
    }
    /// Bounded helper-local capability, independent of the configuration control service.
    @MainActor static func commandLineTools() -> CommandLineToolsModel {
        let app = CommandEntryInstallation.canonical(Bundle.main.bundleURL
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent())
        let executable = app.appendingPathComponent("Contents/Helpers/spira")
        let directory = CommandEntryInstallation.canonical(CommandEntryInstallation.defaultDirectory)
        return CommandLineToolsModel(perform: { install in
            let status = try await Task.detached {
                guard CommandEntryInstallation.isSpiraExecutable(executable), FileManager.default.isExecutableFile(atPath: executable.path) else {
                    throw CommandEntryInstallation.Failure(code: "cli.invalid_bundle", path: executable.path, message: "Containing Spira command is unavailable.")
                }
                let installation = CommandEntryInstallation(executable: executable, directory: directory)
                if install { return try installation.perform(.install, discover: true) }
                return try installation.discover()
            }.value
            let state: CommandLineToolsModel.State = switch status.state {
            case .notInstalled: .notInstalled
            case .installed: .installed
            case .needsAttention: .needsAttention
            }
            let manager: CommandLineToolsModel.Manager = switch status.manager {
            case .spira: status.entry == directory.appendingPathComponent("spira").path ? .spira : .external
            case .homebrew: .homebrew
            case .external: .external
            case .none: .none
            }
            return .init(state: state, manager: manager, entry: status.entry, canInstall: status.canInstall && status.entry == directory.appendingPathComponent("spira").path,
                pathCommand: manager == .spira ? #"export PATH="$HOME/.local/bin:$PATH""# : nil)
        }, copy: { command in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(command, forType: .string)
        })
    }
    @MainActor static func helperDependencies(session: SettingsHelperSession, icons: SettingsAppIconProvider) -> SettingsDependencies {
        return SettingsDependencies(macOSShortcuts: .init(load: { try await MacOSShortcutService(runner: processRunner).load() }), applications: .init(load: { ids in let values = await SettingsApplicationCatalogProvider.load(ids); icons.prepare(ids: values.map(\.bundleIdentifier)); return values }), shortcutTesting: session.shortcutTestTransport, touchTransport: session.touchTransport,
            load: { session.configuration }, configurationAccess: .init(
                perform: { operations, previous, _ in try await session.perform(operations, previous: previous) },
                prepare: { operations, previous, _ in try await session.prepare(operations, previous: previous) }, confirm: session.confirm, read: session.readConfiguration, writeResult: session.writeResult),
            loadError: { session.snapshot?.loadError ?? session.error },
            missingLocalCommandPaths: { configurations in
                LocalCommandDependencies.inspect(configurations.compactMap(\.portableDefinition)).filter { !$0.isAvailable }.map(\.path)
            },
            openAuthorPackage: openAuthorPackage,
            authorHostVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0",
            recoverConfiguration: { try await recover($0, session: session) },
            chooseApplication: { let value = chooseApplication(); if let value { icons.prepare(ids: [value.bundleIdentifier]) }; return value },
            raycast: RaycastActionExecutor.settingsTransport(permitted: { session.snapshot?.entry.status.actionsSuppressed == false }),
            nativeWindows: .init(permitted: { session.snapshot?.entry.status.accessibility }),
            loadHiddenGestureTemplates: {
                Set((try? JSONDecoder().decode([String].self, from: Data(session.text(.hiddenGestureTemplates).utf8))) ?? [])
            }, saveHiddenGestureTemplates: { hidden in
                let text = String(decoding: try JSONEncoder().encode(hidden.sorted()), as: UTF8.self)
                try await session.command(.init(.preference(.hiddenGestureTemplates, .text(text))))
            })
    }
    @MainActor private static func openAuthorPackage() throws -> ExtensionPackage? {
        let panel = NSOpenPanel()
        panel.message = String(localized: L10n.System.importAuthorPackage)
        panel.allowedContentTypes = [.json]; panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return try loadAuthorPackage(url)
    }
    @MainActor static func loadAuthorPackage(_ url: URL) throws -> ExtensionPackage {
        let package = try ExtensionPackageLoader.load(from: url)
        let issues = ExtensionPackageValidator.validate(package)
            + AuthoringCompatibility.diagnostics(package, hostVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0")
        guard issues.isEmpty else { throw ExtensionPackageError(diagnostics: issues) }
        return package
    }

    @MainActor private static func recover(_ action: ConfigurationRecoveryAction, session: SettingsHelperSession) async throws {
        if case .retry = action {
            guard let token = session.snapshot?.recoveryRevision else { throw SettingsConnectionError.unavailable }
            try await session.command(.init(.reloadConfiguration(diskRevision: token))); return
        }
        guard let revision = session.snapshot?.recoveryRevision else { throw SettingsConnectionError.unavailable }
        var data: Data?
        var candidate = SpiraConfiguration.demo
        if case .restore = action {
            let panel = NSOpenPanel()
            panel.message = String(localized: L10n.System.configurationRestoreHelp)
            panel.allowedContentTypes = [.json]; panel.canChooseDirectories = false
            if let directory = session.snapshot?.recoveryBackupDirectory { panel.directoryURL = URL(fileURLWithPath: directory) }
            guard panel.runModal() == .OK, let url = panel.url else { return }
            guard ConfigurationRecovery.isRawCandidate(url) else { throw ConfigurationOperationError.invalidFormat }
            data = try ConfigurationDocumentReader.read(url)
            candidate = try ConfigurationRecovery.candidate(data!)
        }
        let review = try await session.prepareRecovery(data: data, diskRevision: revision)
        candidate = review.prepared.candidate
        let alert = NSAlert()
        alert.messageText = String(localized: L10n.System.configurationRecoveryReview)
        let profiles = candidate.profiles.map { $0.bundleIdentifier ?? String(localized: L10n.Settings.globalProfile) }.joined(separator: ", ")
        alert.informativeText = String(localized: L10n.System.configurationRecoveryConfirm(profiles))
        alert.addButton(withTitle: String(localized: L10n.System.configurationRecoveryApply))
        alert.addButton(withTitle: String(localized: L10n.Common.cancel))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        _ = try await session.confirm(review)
    }

    private static func chooseApplication() -> SettingsApplication? {
        let panel = NSOpenPanel()
        panel.message = String(localized: L10n.System.chooseApplication)
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url,
              let id = Bundle(url: url)?.bundleIdentifier else { return nil }
        return SettingsApplication(name: FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: ""), bundleIdentifier: id)
    }
}
