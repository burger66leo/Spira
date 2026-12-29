import AppKit
import SwiftUI
import SpiraExtensionKit

struct ActionEditorView: View {
    let macOSShortcuts: SettingsMacOSShortcutCatalog
    @State private var macOSShortcutCatalog = MacOSShortcutCatalogModel()
    @State private var showingMacOSShortcuts = false
    let action: SpiraAction
    var applications = SettingsApplicationCatalog.unavailable
    @State private var applicationCatalog = ApplicationCatalogModel()
    private var installedApplications: [SettingsApplication] { applicationCatalog.applications }
    private var applicationsLoaded: Bool { applicationCatalog.loaded }
    @State private var showingApplications = false
    let onChange: (SpiraAction) async -> Bool
    let onClose: () -> Void
    var raycast: RaycastConnectionTransport = .unavailable
    var nativeWindows = NativeWindowConnectionTransport.unavailable
    var shortcutTesting = ShortcutTestTransport.unavailable
    @State private var testingShortcut = false
    @State private var shortcutResult: ShortcutTestResult?
    var locksRaycastProvider = false
    var confirmsDraft = false
    var showsTitle = true
    var onCancel: (() -> Void)? = nil
    var onRemove: (() -> Void)? = nil
    var onReplace: (() -> Void)? = nil
    var onSavePreset: ((SpiraAction) -> Void)? = nil
    var isSubmitting = false
    var submissionRejected = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editingSession = ActionEditingSession()

    private var current: SpiraAction { editingSession.draft ?? action }
    private var selectedType: ActionType { current.type }
    private var providerLocked: Bool { current.templateSlot != nil || locksRaycastProvider }
    private var editing: Binding<SpiraAction> {
        Binding(get: { current }, set: { apply($0) })
    }
    private func apply(_ next: SpiraAction) { editingSession.edit(next, save: onChange) }
    private func configure(_ configuration: ActionConfiguration) {
        var next = current; next.configuration = configuration; apply(next)
    }
    private var value: String {
        switch current.configuration {
        case .launchApplication(let value), .openURL(let value), .appleScript(let value),
             .macOSShortcut(let value), .raycastCommand(let value): return value
        case .shellCommand(let value, _): return value
        default: return ""
        }
    }
    private var textValue: Binding<String> {
        Binding(get: { value }, set: { text in
            switch selectedType {
            case .openURL: configure(.openURL(text))
            case .shellCommand: configure(.shellCommand(command: text, workingDirectory: workingDirectory))
            case .appleScript: configure(.appleScript(text))
            case .raycastCommand: configure(.raycastCommand(text))
            default: break
            }
        })
    }
    private var commandExecutable: String {
        if case .localCommand(let executable, _, _) = current.configuration { return executable }; return ""
    }
    private var commandRequiredFiles: [String] {
        if case .localCommand(_, _, let files) = current.configuration { return files }; return []
    }
    private var commandArguments: [String] {
        if case .localCommand(_, let arguments, _) = current.configuration { return arguments }; return []
    }
    private var workingDirectory: String? {
        if case .shellCommand(_, let directory) = current.configuration { return directory }; return nil
    }
    private var directory: Binding<String> {
        Binding(get: { workingDirectory ?? "" }, set: {
            configure(.shellCommand(command: value, workingDirectory: $0.isEmpty ? nil : $0))
        })
    }
    private var shortcut: Binding<ShortcutSpec> {
        Binding(get: {
            if case .keyboardShortcut(let spec) = current.configuration { return spec }
            return .init(keyCode: 0, modifiers: [], display: "")
        }, set: { configure(.keyboardShortcut($0)) })
    }
    private var nativeLayout: Binding<ExtensionWindowCommand> {
        Binding(get: {
            if case .windowCommand(let command) = current.configuration { return command }; return .leftHalf
        }, set: { configure(.windowCommand($0)) })
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                if showsTitle { SpiraPageHeader(confirmsDraft ? current.type.label : L10n.Settings.editAction) }
                if let slot = current.templateSlot {
                    Text(verbatim: slot.title).font(.headline)
                    Text(verbatim: slot.summary).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if confirmsDraft {
                            SpiraSettingsSection(L10n.Settings.behaviorSettings) { fields }
                            DisclosureGroup(L10n.Settings.actionIdentitySettings) {
                                SpiraSettingsSection {
                                    identityFields
                                    SpiraSettingsToggleRow(title: L10n.Common.enabled, systemImage: "power", isOn: editing.isEnabled)
                                }
                            }
                        } else {
                            SpiraSettingsSection(L10n.Settings.configuration) {
                                identityFields
                            }
                            SpiraSettingsSection(L10n.Settings.behaviorSettings) { fields }
                        }
                        if confirmsDraft {
                            Text(L10n.Settings.localActionHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                        }
                        if !current.isConfigured {
                            Text(L10n.Settings.incompleteAction)
                                .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                        }
                        if editingSession.rejected || submissionRejected {
                            Text(L10n.Settings.rejectedChange)
                                .font(.caption).foregroundStyle(SpiraColors.warningContent)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(24)
            SpiraActionBar(isBusy: editingSession.isSaving || isSubmitting) {
                if let onSavePreset {
                    Button { onSavePreset(current) } label: { Image(systemName: "bookmark") }
                        .accessibilityLabel(L10n.Settings.saveActionPreset).help(L10n.Settings.saveActionPreset)
                        .disabled(!current.isConfigured || editingSession.isSaving)
                }
                if let onReplace, !providerLocked {
                    Button(L10n.Settings.changeActionFunction, action: onReplace)
                }
                if let onRemove {
                    Menu {
                        Button(L10n.Settings.removeLocalAction, role: .destructive, action: onRemove)
                    } label: { Image(systemName: "ellipsis").frame(width: 28, height: 28) }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden)
                        .accessibilityLabel(L10n.Settings.actionOptions)
                }
            } actions: {
                if let onCancel { Button(L10n.Common.cancel, action: onCancel).keyboardShortcut(.cancelAction) }
                Button(confirmsDraft ? L10n.Common.save : L10n.Common.close, action: onClose)
                    .keyboardShortcut(.defaultAction)
                    .disabled(confirmsDraft && !current.isConfigured)
            }
        }
        .foregroundStyle(SpiraColors.contentPrimary)
        .tint(SpiraColors.accentContent)
        .background(SpiraColors.canvas)
        .frame(minWidth: 520, idealWidth: 560, maxWidth: .infinity,
               minHeight: 470, idealHeight: 640, maxHeight: .infinity)
        .task(id: ApplicationLoadKey(type: selectedType, target: value)) {
            guard selectedType == .launchApplication else { applicationCatalog.cancel(); return }
            await loadApplications()
        }
        .task(id: showingApplications) {
            if showingApplications { await loadApplications() }
        }
        .task(id: ApplicationLoadKey(type: selectedType, target: value)) {
            guard selectedType == .macOSShortcut else { macOSShortcutCatalog.cancel(); return }
            await macOSShortcutCatalog.refresh(macOSShortcuts)
        }
        .disabled(isSubmitting)
        .interactiveDismissDisabled(editingSession.isSaving || isSubmitting)
        .onAppear { editingSession.enter(action) }
        .onDisappear { editingSession.leave(); applicationCatalog.cancel(); macOSShortcutCatalog.cancel() }
        .onChange(of: action) { _, _ in shortcutResult = nil }
    }

    @ViewBuilder private var identityFields: some View {
        SpiraSettingsRow(L10n.Settings.name, systemImage: "textformat") {
            TextField(L10n.Settings.name, text: Binding(
                get: { current.displayName },
                set: { name in var next = current; next.setUserName(name); apply(next) }))
                .textFieldStyle(.roundedBorder).frame(maxWidth: 300)
        }
    }

    @ViewBuilder private var fields: some View {
        switch selectedType {
        case .keyboardShortcut:
            SpiraSettingsRow(L10n.Settings.shortcut, systemImage: "keyboard") {
                ShortcutRecorderView(shortcut: shortcut)
            }
            Text(L10n.Settings.shortcutForeground).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            if let target = shortcutTesting.targetName {
                SpiraSettingsRow(L10n.Settings.shortcutTarget, systemImage: "play.fill") {
                    HStack {
                        Text(verbatim: target).font(.caption)
                        Spacer()
                        Button(testingShortcut ? L10n.Settings.shortcutTesting : L10n.Settings.shortcutTest) {
                            let captured = shortcut.wrappedValue
                            testingShortcut = true; shortcutResult = nil
                            Task { @MainActor in
                                let result = await shortcutTesting.test(captured)
                                if captured == shortcut.wrappedValue { shortcutResult = result }
                                testingShortcut = false
                            }
                        }.disabled(testingShortcut || editingSession.isSaving || editingSession.rejected || !current.isConfigured)
                    }
                }
                Text(L10n.Settings.shortcutTestHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            } else { Text(L10n.Settings.shortcutNoTarget).font(.caption).foregroundStyle(SpiraColors.contentSecondary) }
            if let shortcutResult { Text(shortcutResult.message).font(.caption).foregroundStyle(SpiraColors.contentSecondary) }
        case .launchApplication:
            SpiraSettingsRow(L10n.Settings.targetApplication, systemImage: "app") {
                Button { showingApplications = true } label: {
                    SpiraSettingsSelectionLabel {
                        HStack(spacing: 8) {
                            SpiraIcon("app", size: 24).automaticApplication(value)
                            if value.isEmpty { Text(L10n.Settings.noApplication) }
                            else if let selected = installedApplications.first(where: { $0.bundleIdentifier == value }) { Text(verbatim: selected.name) }
                            else { Text(applicationsLoaded ? L10n.System.appNotInstalled : L10n.Settings.loadingApplications) }
                        }
                    }
                }.buttonStyle(.plain)
                .popover(isPresented: $showingApplications) {
                    ApplicationChoiceContent(applications: installedApplications, loaded: applicationsLoaded,
                        selectedIDs: [value], choose: { chooseApplication($0); showingApplications = false })
                }
            }
            Text(L10n.Settings.applicationTargetHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            if applicationsLoaded, !value.isEmpty, !installedApplications.contains(where: { $0.bundleIdentifier == value }) {
                Text(L10n.System.appNotInstalled).font(.caption).foregroundStyle(SpiraColors.warningContent)
            }
        case .openURL: textField(L10n.Settings.url, icon: "link", text: textValue)
        case .localCommand:
            textField(L10n.Settings.localCommandExecutable, icon: "terminal", text: Binding(
                get: { commandExecutable }, set: { configure(.localCommand(executable: $0, arguments: commandArguments, requiredFiles: commandRequiredFiles)) }))
            SpiraSettingsSection(L10n.Settings.localCommandArguments) {
                ForEach(commandArguments.indices, id: \.self) { index in
                    HStack {
                        TextField(L10n.Settings.localCommandArguments, text: Binding(get: { commandArguments.indices.contains(index) ? commandArguments[index] : "" }, set: { text in
                            var arguments = commandArguments
                            guard arguments.indices.contains(index) else { return }
                            arguments[index] = text; configure(.localCommand(executable: commandExecutable, arguments: arguments, requiredFiles: commandRequiredFiles))
                        })).accessibilityLabel(L10n.Settings.localCommandArguments)
                        Button { var arguments = commandArguments; guard arguments.indices.contains(index) else { return }; arguments.remove(at: index); configure(.localCommand(executable: commandExecutable, arguments: arguments, requiredFiles: commandRequiredFiles)) } label: {
                            Image(systemName: "minus.circle").accessibilityLabel(L10n.Settings.removeCommandArgument)
                        }.buttonStyle(.plain)
                    }
                }
                Button(L10n.Settings.addCommandArgument) { configure(.localCommand(executable: commandExecutable, arguments: commandArguments + [""], requiredFiles: commandRequiredFiles)) }
                    .disabled(commandArguments.count >= 64)
                Text(L10n.Settings.localCommandHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            }
            SpiraSettingsSection(L10n.Settings.requiredFile) {
                ForEach(commandRequiredFiles.indices, id: \.self) { index in
                    HStack {
                        TextField(L10n.Settings.requiredFile, text: Binding(get: { commandRequiredFiles.indices.contains(index) ? commandRequiredFiles[index] : "" }, set: { text in
                            var files = commandRequiredFiles
                            guard files.indices.contains(index) else { return }
                            let old = files[index]; files[index] = text
                            configure(.localCommand(executable: commandExecutable, arguments: commandArguments.map { $0 == old ? text : $0 }, requiredFiles: files))
                        }))
                        Button { var files = commandRequiredFiles; guard files.indices.contains(index) else { return }; files.remove(at: index); configure(.localCommand(executable: commandExecutable, arguments: commandArguments, requiredFiles: files)) } label: {
                            Image(systemName: "minus.circle").accessibilityLabel(L10n.Settings.removeRequiredFile)
                        }.buttonStyle(.plain)
                    }
                }
                Button(L10n.Settings.addRequiredFile) { configure(.localCommand(executable: commandExecutable, arguments: commandArguments, requiredFiles: commandRequiredFiles + [""])) }
                    .disabled(commandRequiredFiles.count >= 64)
            }
        case .shellCommand:
            SpiraSettingsControlRow(L10n.Settings.command, systemImage: "terminal", accessory: { EmptyView() }) { TextEditor(text: textValue).frame(height: 90).accessibilityLabel(L10n.Settings.command) }
            textField(L10n.Settings.workingDirectory, icon: "folder", text: directory)
        case .appleScript:
            SpiraSettingsControlRow(L10n.Enums.appleScript, systemImage: "applescript", accessory: { EmptyView() }) { TextEditor(text: textValue).frame(height: 110).accessibilityLabel(L10n.Enums.appleScript) }
        case .macOSShortcut:
            SpiraSettingsRow(L10n.Settings.macOSShortcutTarget, systemImage: "square.stack.3d.up") {
                Button { showingMacOSShortcuts = true } label: {
                    SpiraSettingsSelectionLabel {
                        if value.isEmpty { Text(L10n.Settings.noMacOSShortcut) }
                        else { Text(verbatim: value).lineLimit(1) }
                    }
                }.buttonStyle(.plain)
                .popover(isPresented: $showingMacOSShortcuts) {
                    MacOSShortcutChoiceContent(model: macOSShortcutCatalog, catalog: macOSShortcuts, selected: value) { name in
                        configure(.macOSShortcut(name)); showingMacOSShortcuts = false
                    }
                }
            }
            Button { Task { await macOSShortcutCatalog.refresh(macOSShortcuts, force: true) } } label: {
                SpiraSettingsRow(L10n.Settings.refreshShortcuts, systemImage: "arrow.clockwise") { EmptyView() }
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
            Text(L10n.Settings.macOSShortcutHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            if let error = macOSShortcutCatalog.error {
                Text(verbatim: error).font(.caption).foregroundStyle(SpiraColors.warningContent)
            } else if macOSShortcutCatalog.loaded, !value.isEmpty {
                let count = macOSShortcutCatalog.names.filter { $0 == value }.count
                if count != 1 { Text(count == 0 ? L10n.System.macOSShortcutMissing : L10n.System.macOSShortcutAmbiguous).font(.caption).foregroundStyle(SpiraColors.warningContent) }
            }
        case .raycastCommand:
            RaycastActionEditor(link: textValue, needsLocalSetup: needsLocalSetup, transport: raycast) { suggestion in
                var next = current; next.setUserName(suggestion); apply(next)
            }
        case .windowLayout:
            customWindowFields
        case .windowCommand:
            SpiraSettingsSelectRow(title: L10n.Enums.windowCommand, systemImage: "macwindow",
                options: ExtensionWindowCommand.allCases, selected: nativeLayout.wrappedValue,
                optionTitle: { $0.titleResource }) { nativeLayout.wrappedValue = $0 }
            if let layout = nativeLayout.wrappedValue.layout {
                Button(L10n.Settings.customizeWindowLayout) { configure(.windowLayout(layout)) }
            }
            Text(nativeWindows.permitted() == true ? L10n.Settings.nativeWindowReady : L10n.Settings.nativeWindowHelp)
                .foregroundStyle(SpiraColors.contentSecondary)
        case .brightness:
            Text(L10n.Settings.brightnessTargetHelp)
                .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            Text(L10n.Settings.continuousActionHelp)
                .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
        case .volume:
            Text(L10n.Settings.continuousActionHelp)
                .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
        }
    }

    private var windowLayout: Binding<ExtensionWindowLayout> {
        Binding(get: {
            if case .windowLayout(let layout) = current.configuration { return layout }
            return .init()
        }, set: { configure(.windowLayout($0)) })
    }
    private func fraction(_ keyPath: WritableKeyPath<ExtensionWindowLayout, Double>) -> Binding<Double> {
        Binding(get: { windowLayout.wrappedValue[keyPath: keyPath] * 100 }, set: {
            var layout = windowLayout.wrappedValue; layout[keyPath: keyPath] = $0 / 100
            windowLayout.wrappedValue = layout
        })
    }
    private func textField(_ title: LocalizedStringResource, icon: String, text: Binding<String>) -> some View {
        SpiraSettingsControlRow(title, systemImage: icon, accessory: { EmptyView() }) {
            TextField(title, text: text).textFieldStyle(.roundedBorder)
        }
    }
    private var customWindowFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            SpiraSettingsControlRow(L10n.Settings.windowWidth, systemImage: "arrow.left.and.right", accessory: {
                Text(windowLayout.wrappedValue.width, format: .percent.precision(.fractionLength(0))).monospacedDigit()
            }) {
                SpiraSlider(title: L10n.Settings.windowWidth, value: fraction(\.width), bounds: 10...100, step: 1)
            }
            SpiraSettingsControlRow(L10n.Settings.windowHeight, systemImage: "arrow.up.and.down", accessory: {
                Text(windowLayout.wrappedValue.height, format: .percent.precision(.fractionLength(0))).monospacedDigit()
            }) {
                SpiraSlider(title: L10n.Settings.windowHeight, value: fraction(\.height), bounds: 10...100, step: 1)
            }
            SpiraSettingsSelectRow(title: L10n.Settings.windowHorizontalAlignment, systemImage: "align.horizontal.center",
                options: ExtensionWindowLayout.Horizontal.allCases, selected: windowLayout.wrappedValue.horizontal,
                optionTitle: { value in
                    switch value { case .left: L10n.Settings.windowAlignLeft; case .center: L10n.Settings.windowAlignCenter; case .right: L10n.Settings.windowAlignRight }
                }) { var layout = windowLayout.wrappedValue; layout.horizontal = $0; windowLayout.wrappedValue = layout }
            SpiraSettingsSelectRow(title: L10n.Settings.windowVerticalAlignment, systemImage: "align.vertical.center",
                options: ExtensionWindowLayout.Vertical.allCases, selected: windowLayout.wrappedValue.vertical,
                optionTitle: { value in
                    switch value { case .top: L10n.Settings.windowAlignTop; case .center: L10n.Settings.windowAlignCenter; case .bottom: L10n.Settings.windowAlignBottom }
                }) { var layout = windowLayout.wrappedValue; layout.vertical = $0; windowLayout.wrappedValue = layout }
            SpiraSettingsControlRow(L10n.Settings.windowMargin, systemImage: "rectangle.inset.filled", accessory: {
                Text(windowLayout.wrappedValue.margin, format: .number.precision(.fractionLength(0))).monospacedDigit()
            }) {
                SpiraSlider(title: L10n.Settings.windowMargin, value: windowLayout.margin, bounds: 0...128, step: 1)
            }
                .frame(maxWidth: .infinity)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: windowLayout.wrappedValue)
            Text(L10n.Settings.customWindowLayoutHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
            Text(nativeWindows.permitted() == true ? L10n.Settings.nativeWindowReady : L10n.Settings.nativeWindowHelp)
                .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
        }
    }

    private var needsLocalSetup: Bool {
        if case .needsLocalSetup = current.configuration { return true }; return false
    }

    private struct ApplicationLoadKey: Hashable {
        let type: ActionType
        let target: String
    }
    private func loadApplications() async {
        await applicationCatalog.refresh(selectedIDs: [value], catalog: applications)
    }

    private func chooseApplication(_ application: SettingsApplication) {
        apply(application.applying(to: current, replaceName: current.builtInName == .actionLaunchApplication || current.name == String(localized: L10n.Settings.newAction)))
    }

}

#if DEBUG
#Preview {
    ActionEditorView(macOSShortcuts: MacOSShortcutCanvasFixture.catalog, action: .init(name: "Search Menu Items", icon: "bolt.fill",
        configuration: .raycastCommand("raycast://extensions/raycast/system/search-menu-items")),
        applications: .unavailable, onChange: { _ in true }, onClose: {})
}

#Preview("Native window · Accessibility available") {
    ActionEditorView(macOSShortcuts: MacOSShortcutCanvasFixture.catalog, action: .init(name: "Left Half", icon: "macwindow", configuration: .windowCommand(.leftHalf)),
        applications: .unavailable, onChange: { _ in true }, onClose: {},
        nativeWindows: .init(permitted: { true }))
        .frame(width: 560, height: 640)
}

#Preview("Native window · Accessibility needed") {
    ActionEditorView(macOSShortcuts: MacOSShortcutCanvasFixture.catalog, action: .init(name: "Restore", icon: "macwindow", configuration: .windowCommand(.restore)),
        applications: .unavailable, onChange: { _ in true }, onClose: {},
        nativeWindows: .init(permitted: { false }))
        .frame(width: 560, height: 640)
}
#endif

#if DEBUG
#Preview("Custom window · Editable proportions") {
    @Previewable @State var action = SpiraAction(name: "Reading", icon: "macwindow",
        configuration: .windowLayout(.init(width: 0.8, height: 0.85, horizontal: .center, margin: 16)))
    ActionEditorView(macOSShortcuts: MacOSShortcutCanvasFixture.catalog, action: action, applications: .unavailable,
        onChange: { next in action = next; return true }, onClose: {}, nativeWindows: .init(permitted: { true }))
        .frame(width: 560, height: 760)
}
#endif

#if DEBUG
#Preview("Shortcut · Target and test") {
    @Previewable @State var action = SpiraAction(name: "Previous page", icon: "arrow.left",
        configuration: .keyboardShortcut(.init(keyCode: 123, modifiers: [.command], display: "⌘←")))
    ActionEditorView(macOSShortcuts: MacOSShortcutCanvasFixture.catalog, action: action, applications: .unavailable, onChange: { action = $0; return true }, onClose: {},
        shortcutTesting: .init(targetName: "Safari", test: { _ in .sent })).frame(width: 560, height: 720)
}
#endif


struct ApplicationChoiceContent: View {
    let applications: [SettingsApplication]
    let loaded: Bool
    let selectedIDs: [String]
    var width: CGFloat? = 340
    var canChoose: (SettingsApplication) -> Bool = { _ in true }
    let choose: (SettingsApplication) -> Void
    @State private var search = ""
    private var matches: [SettingsApplication] {
        applications.filter { $0.matches(search) }
    }
    var body: some View {
        SpiraPickerSurface(width: width) {
            SpiraPageHeader(L10n.Settings.targetApplication, density: .compact)
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                SpiraSearchField(prompt: L10n.Settings.searchApplications, text: $search)
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(matches, id: \.bundleIdentifier) { application in
                            Button { choose(application) } label: {
                                HStack(spacing: 10) {
                                    SpiraIcon("app", size: 24).automaticApplication(application.bundleIdentifier)
                                    Text(verbatim: application.name).lineLimit(1)
                                    Spacer()
                                    if selectedIDs.contains(application.bundleIdentifier) { Image(systemName: "checkmark") }
                                }.padding(8).contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(!canChoose(application))
                        }
                        if matches.isEmpty { Text(loaded ? L10n.Settings.noMatchingApplications : L10n.Settings.loadingApplications).font(.caption).foregroundStyle(SpiraColors.contentSecondary) }
                    }
                }
            }.frame(height: 300)
        }
    }
}


#if DEBUG
enum ApplicationActionCanvasFixture {
    static let applications = [
        SettingsApplication(name: "Safari", bundleIdentifier: "com.apple.Safari"),
        SettingsApplication(name: "Finder", bundleIdentifier: "com.apple.finder"),
        SettingsApplication(name: "Notes", bundleIdentifier: "com.apple.Notes")
    ]
    static let catalog = SettingsApplicationCatalog(load: { _ in applications })
    static var action: SpiraAction { .init(name: "Safari", icon: "safari", configuration: .launchApplication(bundleIdentifier: "com.apple.Safari")) }
}

#Preview("Action · Application target") {
    ActionEditorView(macOSShortcuts: MacOSShortcutCanvasFixture.catalog, action: ApplicationActionCanvasFixture.action, applications: ApplicationActionCanvasFixture.catalog,
        onChange: { _ in true }, onClose: {})
}
#Preview("Action · Application selection") {
    ApplicationChoiceContent(applications: ApplicationActionCanvasFixture.applications, loaded: true,
        selectedIDs: ["com.apple.Safari"], choose: { _ in })
}
#endif
