import XCTest

final class CommandEntryInstallationTests: XCTestCase {
    private func fixture() throws -> (URL, CommandEntryInstallation) {
        let root = CommandEntryInstallation.canonical(FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let executable = root.appendingPathComponent("Spira.app/Contents/Helpers/spira")
        try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\nexit 99\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let info = try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": CommandEntryInstallation.bundleIdentifier], format: .xml, options: 0)
        try info.write(to: root.appendingPathComponent("Spira.app/Contents/Info.plist"))
        return (root, CommandEntryInstallation(executable: executable, directory: root.appendingPathComponent("bin"), homebrewPrefixes: []))
    }
    func testInstallRecheckAndUninstallShareOneOwnershipRecord() throws {
        let (_, installation) = try fixture()
        XCTAssertEqual(try installation.status(path: "").state, .notInstalled)
        try installation.perform(.install, discover: false)
        try installation.perform(.install, discover: false)
        let value = try installation.status(path: installation.directory.path)
        XCTAssertTrue(value.installed)
        XCTAssertTrue(value.effectiveOnPATH)
        XCTAssertEqual(value.manager, .spira)
        try installation.perform(.uninstall, discover: false)
        XCTAssertEqual(try installation.status(path: "").state, .notInstalled)
    }
    func testMovedAppCanRepairOnlyItsReceiptOwnedBrokenLink() throws {
        let (root, installation) = try fixture()
        try installation.perform(.install, discover: false)
        let moved = root.appendingPathComponent("Moved.app")
        try FileManager.default.moveItem(at: root.appendingPathComponent("Spira.app"), to: moved)
        let current = CommandEntryInstallation(executable: moved.appendingPathComponent("Contents/Helpers/spira"), directory: installation.directory, homebrewPrefixes: [])
        let broken = try current.status(path: "")
        XCTAssertEqual(broken.state, .needsAttention)
        XCTAssertTrue(broken.canInstall)
        XCTAssertFalse(broken.targetAvailable)
        try current.perform(.install, discover: false)
        XCTAssertEqual(try current.status(path: "").state, .installed)
    }
    func testUnreceiptedLinkToCurrentAppIsExternalAndNeverTakenOver() throws {
        let (_, installation) = try fixture()
        try FileManager.default.createDirectory(at: installation.directory, withIntermediateDirectories: true)
        let entry = installation.directory.appendingPathComponent("spira")
        try FileManager.default.createSymbolicLink(at: entry, withDestinationURL: installation.executable)
        let status = try installation.status(path: "")
        XCTAssertTrue(status.installed)
        XCTAssertEqual(status.manager, .external)
        XCTAssertFalse(status.canInstall)
        XCTAssertEqual(try installation.perform(.install, discover: true).manager, .external)
        XCTAssertFalse(FileManager.default.fileExists(atPath: installation.directory.appendingPathComponent(".spira-cli.json").path))
        XCTAssertThrowsError(try installation.perform(.install, discover: false))
        XCTAssertThrowsError(try installation.perform(.uninstall, discover: false))
        XCTAssertTrue(FileManager.default.fileExists(atPath: entry.path))
    }
    func testHomebrewReceiptIsRequiredAndManagedEntryIsReadOnly() throws {
        let (root, original) = try fixture()
        let prefix = root.appendingPathComponent("brew")
        let installation = CommandEntryInstallation(executable: original.executable, directory: prefix.appendingPathComponent("bin"), homebrewPrefixes: [prefix])
        try FileManager.default.createDirectory(at: installation.directory, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: installation.directory.appendingPathComponent("spira"), withDestinationURL: installation.executable)
        XCTAssertEqual(try installation.status(path: "").manager, .external)
        let receipt = prefix.appendingPathComponent("Caskroom/spira/.metadata/INSTALL_RECEIPT.json")
        try FileManager.default.createDirectory(at: receipt.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: ["uninstall_artifacts": [["binary": [installation.executable.path]]]]).write(to: receipt)
        XCTAssertEqual(try installation.status(path: "").manager, .homebrew)
        // Even an old/manual Spira receipt does not authorize taking over a Homebrew entry.
        try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "bundleIdentifier": CommandEntryInstallation.bundleIdentifier, "targets": [installation.executable.path]])
            .write(to: installation.directory.appendingPathComponent(".spira-cli.json"))
        XCTAssertThrowsError(try installation.perform(.uninstall, discover: false))
        XCTAssertFalse(FileManager.default.fileExists(atPath: installation.directory.appendingPathComponent(".spira-cli.lock").path))
        let discovery = CommandEntryInstallation(executable: original.executable, directory: root.appendingPathComponent("local"), homebrewPrefixes: [prefix])
        XCTAssertEqual(try discovery.discover(path: "").manager, .homebrew)
        XCTAssertEqual(try discovery.perform(.install, discover: true).manager, .homebrew)
        XCTAssertFalse(FileManager.default.fileExists(atPath: discovery.directory.path))
        XCTAssertThrowsError(try discovery.perform(.uninstall, discover: true))
        try FileManager.default.removeItem(at: installation.executable)
        XCTAssertEqual(try discovery.discover(path: "").state, .needsAttention)
        XCTAssertFalse(try discovery.discover(path: "").canInstall)
    }
    func testForeignCommandAndBrokenLinkAreNotExecutedOrChanged() throws {
        let (root, installation) = try fixture()
        try FileManager.default.createDirectory(at: installation.directory, withIntermediateDirectories: true)
        let entry = installation.directory.appendingPathComponent("spira")
        try Data("#!/bin/sh\ntouch SHOULD_NOT_EXIST\n".utf8).write(to: entry)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: entry.path)
        XCTAssertEqual(try installation.status(path: installation.directory.path).state, .needsAttention)
        XCTAssertThrowsError(try installation.perform(.install, discover: false))
        try FileManager.default.removeItem(at: entry)
        try FileManager.default.createSymbolicLink(at: entry, withDestinationURL: root.appendingPathComponent("missing"))
        XCTAssertFalse(try installation.status(path: "").canInstall)
        XCTAssertThrowsError(try installation.perform(.uninstall, discover: false))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("SHOULD_NOT_EXIST").path))
    }
    func testMalformedAndSymlinkReceiptsRefuseMutations() throws {
        let (_, installation) = try fixture()
        try installation.perform(.install, discover: false)
        let receipt = installation.directory.appendingPathComponent(".spira-cli.json")
        try Data("broken".utf8).write(to: receipt)
        XCTAssertThrowsError(try installation.status(path: ""))
        XCTAssertThrowsError(try installation.perform(.uninstall, discover: false))
        try FileManager.default.removeItem(at: receipt)
        try FileManager.default.createSymbolicLink(at: receipt, withDestinationURL: installation.executable)
        XCTAssertThrowsError(try installation.perform(.install, discover: false))
    }
    func testDifferentSpiraAppIsAttentionRatherThanCurrentInstallation() throws {
        let (root, installation) = try fixture()
        let other = root.appendingPathComponent("Other.app")
        try FileManager.default.copyItem(at: root.appendingPathComponent("Spira.app"), to: other)
        try FileManager.default.createDirectory(at: installation.directory, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: installation.directory.appendingPathComponent("spira"), withDestinationURL: other.appendingPathComponent("Contents/Helpers/spira"))
        let status = try installation.status(path: "")
        XCTAssertEqual(status.state, .needsAttention)
        XCTAssertFalse(status.installed)
        XCTAssertTrue(status.targetAvailable)
        XCTAssertFalse(status.canInstall)
    }
    @MainActor func testPresentationRefreshFailureAndRetryDoNotPollOrReplayInstall() async {
        var installs = 0
        var checks = 0
        let model = CommandLineToolsModel(perform: { install in
            if install { installs += 1; throw CocoaError(.fileWriteNoPermission) }
            checks += 1
            return .init(canInstall: true)
        })
        await model.refresh()
        XCTAssertEqual(checks, 1)
        await model.install()
        XCTAssertTrue(model.failed)
        XCTAssertFalse(model.busy)
        XCTAssertFalse(model.value.canInstall)
        await model.refresh()
        XCTAssertFalse(model.failed)
        XCTAssertEqual(checks, 2)
        XCTAssertEqual(installs, 1)
    }
    @MainActor func testVersionCommandCopiesOnlyAfterConfirmedInstallation() async {
        var copies: [String] = []
        let model = CommandLineToolsModel(perform: { _ in
            .init(state: .installed, manager: .spira)
        }, copy: { copies.append($0) })
        model.copyVersion()
        XCTAssertTrue(copies.isEmpty)
        await model.install()
        model.copyVersion()
        XCTAssertEqual(copies, ["spira version"])
        XCTAssertTrue(model.copiedVersion)
        await model.refresh()
        XCTAssertFalse(model.copiedVersion)
    }

    @MainActor func testPresentationDisablesConcurrentActionsAndCopiesOnlySuppliedPath() async {
        var pending: CheckedContinuation<CommandLineToolsModel.Value, Never>?
        var count = 0
        var copied = ""
        let model = CommandLineToolsModel(perform: { _ in
            count += 1
            return await withCheckedContinuation { pending = $0 }
        }, copy: { copied = $0 })
        let first = Task { await model.install() }
        while pending == nil { await Task.yield() }
        XCTAssertTrue(model.busy)
        await model.refresh()
        await model.install()
        XCTAssertEqual(count, 1)
        pending?.resume(returning: .init(state: .installed, manager: .spira, pathCommand: "test PATH command"))
        await first.value
        XCTAssertFalse(model.busy)
        model.copyPath()
        XCTAssertEqual(copied, "test PATH command")
        XCTAssertTrue(model.copied)
    }

}
