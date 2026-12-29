import SwiftUI
import SpiraExtensionKit

/// Discovery metadata describes capabilities, never the user's configured instances.
struct ActionFunction: Identifiable, Equatable {
    enum Category: String, CaseIterable, Identifiable {
        case windows, volume, brightness, basic, advanced
        var id: String { rawValue }
        var title: LocalizedStringResource {
            switch self {
            case .windows: L10n.Settings.windowsCategory
            case .volume: L10n.Enums.volumeControl
            case .brightness: L10n.Enums.brightnessControl
            case .basic: L10n.Settings.basicActions
            case .advanced: L10n.Settings.advancedActions
            }
        }
        var icon: String {
            switch self { case .windows: "macwindow"; case .volume: "speaker.wave.2"; case .brightness: "sun.max"; case .basic: "bolt"; case .advanced: "terminal" }
        }
    }
    let kind: ActionType
    var command: ExtensionWindowCommand? = nil
    var id: String { kind.rawValue + (command.map { "." + $0.rawValue } ?? "") }
    var category: Category {
        switch kind {
        case .windowCommand, .windowLayout: .windows
        case .volume: .volume
        case .brightness: .brightness
        case .shellCommand, .appleScript, .localCommand: .advanced
        default: .basic
        }
    }
    var title: LocalizedStringResource { command?.titleResource ?? kind.label }
    var icon: String {
        switch kind {
        case .keyboardShortcut: "keyboard"
        case .launchApplication: "app"
        case .openURL: "link"
        case .macOSShortcut: "square.stack.3d.up"
        case .raycastCommand: "bolt.fill"
        case .appleScript: "applescript"
        default: category.icon
        }
    }
    var capability: ActionCapability { ActionRegistry.descriptor(kind).capability == .scalar ? .continuous : .oneShot }
    var builtInName: BuiltInName {
        if let command {
            switch command {
            case .leftThird: return .leftThird
            case .leftHalf: return .leftHalf
            case .leftTwoThirds: return .leftTwoThirds
            case .rightThird: return .rightThird
            case .rightHalf: return .rightHalf
            case .rightTwoThirds: return .rightTwoThirds
            case .topHalf: return .topHalf
            case .bottomHalf: return .bottomHalf
            case .topLeftQuarter: return .topLeftQuarter
            case .topRightQuarter: return .topRightQuarter
            case .bottomLeftQuarter: return .bottomLeftQuarter
            case .bottomRightQuarter: return .bottomRightQuarter
            case .centerThird: return .centerThird
            case .centerHalf: return .centerHalf
            case .center: return .centerWindow
            case .fillScreen: return .fillScreen
            case .restore: return .restore
            case .enterFullScreen: return .enterFullScreen
            case .exitFullScreen: return .exitFullScreen
            }
        }
        switch kind {
        case .keyboardShortcut: return .actionKeyboardShortcut
        case .launchApplication: return .actionLaunchApplication
        case .openURL: return .actionOpenURL
        case .localCommand: return .actionLocalCommand
        case .shellCommand: return .actionShellCommand
        case .appleScript: return .actionAppleScript
        case .macOSShortcut: return .actionMacOSShortcut
        case .raycastCommand: return .actionRaycastCommand
        case .windowLayout: return .actionWindowLayout
        case .windowCommand: return .leftHalf
        case .volume: return .volume
        case .brightness: return .brightness
        }
    }
    func draft() -> SpiraAction {
        let configuration: ActionConfiguration
        switch kind {
        case .keyboardShortcut: configuration = .keyboardShortcut(.init(keyCode: 0, modifiers: [], display: ""))
        case .launchApplication: configuration = .launchApplication(bundleIdentifier: "")
        case .openURL: configuration = .openURL("")
        case .macOSShortcut: configuration = .macOSShortcut("")
        case .raycastCommand: configuration = .raycastCommand("")
        case .localCommand: configuration = .localCommand(executable: "", arguments: [])
        case .shellCommand: configuration = .shellCommand(command: "", workingDirectory: nil)
        case .appleScript: configuration = .appleScript("")
        case .windowCommand: configuration = .windowCommand(command ?? .leftHalf)
        case .windowLayout: configuration = .windowLayout(.init())
        case .volume: configuration = .volume
        case .brightness: configuration = .brightness
        }
        return .init(name: builtInName.canonicalName, configuration: configuration, builtInName: builtInName)
    }
    static var all: [Self] {
        ExtensionWindowCommand.allCases.map { .init(kind: .windowCommand, command: $0) }
            + ActionType.allCases.filter { $0 != .windowCommand }.map { .init(kind: $0) }
    }
}

/// Lightweight destinations shared by standalone discovery and the position editor.
enum ActionFunctionDestination: Hashable {
    case category(ActionFunction.Category)
    case search
}

struct ActionFunctionCatalogView: View {
    var capability: ActionCapability? = nil
    var raycastOnly = false
    let choose: (ActionFunction) -> Void
    @State private var query = ""
    @State private var path: [ActionFunctionDestination] = []
    private var functions: [ActionFunction] { ActionFunction.available(capability: capability, raycastOnly: raycastOnly) }
    var body: some View {
        SpiraFlowHost(path: $path) {
            ActionFunctionCategoriesView(functions: functions, query: $query, navigate: { path.append($0) })
                .spiraFlowPage(L10n.Settings.chooseFunction, showsBack: false)
        } destination: { destination in
            ActionFunctionDestinationView(destination: destination, functions: functions, query: $query, choose: choose)
        }
    }
}

extension ActionFunction {
    static func available(capability: ActionCapability?, raycastOnly: Bool) -> [Self] {
        all.filter { (capability == nil || $0.capability == capability) && (!raycastOnly || $0.kind == .raycastCommand) }
    }
}

struct ActionFunctionCategoriesView<AdditionalContent: View>: View {
    let functions: [ActionFunction]
    @Binding var query: String
    let navigate: (ActionFunctionDestination) -> Void
    var creationTitle: LocalizedStringResource? = nil
    @ViewBuilder var additionalContent: () -> AdditionalContent
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button { navigate(.search) } label: {
                SpiraSearchEntry(prompt: L10n.Settings.searchFunctions, query: query)
            }.buttonStyle(.plain)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SpiraSettingsSection(creationTitle, style: .navigation) {
                        VStack(spacing: 0) {
                            ForEach(ActionFunction.Category.allCases.filter { category in functions.contains { $0.category == category } }) { category in
                                Button { navigate(.category(category)) } label: {
                                    HStack {
                                        SpiraSettingsRow(category.title, systemImage: category.icon) { EmptyView() }
                                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(SpiraColors.contentTertiary)
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    additionalContent()
                }.padding(4)
            }
        }.padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

extension ActionFunctionCategoriesView where AdditionalContent == EmptyView {
    init(functions: [ActionFunction], query: Binding<String>, navigate: @escaping (ActionFunctionDestination) -> Void) {
        self.functions = functions; self._query = query; self.navigate = navigate; self.additionalContent = { EmptyView() }
    }
}

struct ActionFunctionDestinationView: View {
    let destination: ActionFunctionDestination
    let functions: [ActionFunction]
    @Binding var query: String
    let choose: (ActionFunction) -> Void
    var packageOperations: [PackageOperationSelection] = []
    var choosePackageOperation: ((PackageOperationSelection) -> Void)? = nil
    var body: some View {
        switch destination {
        case .category(let category):
            ActionFunctionCategoryView(category: category, functions: functions, choose: choose)
        case .search:
            ActionFunctionSearchView(functions: functions, query: $query, choose: choose,
                packageOperations: packageOperations, choosePackageOperation: choosePackageOperation)
        }
    }
}

struct ActionFunctionCategoryView: View {
    let category: ActionFunction.Category
    let functions: [ActionFunction]
    let choose: (ActionFunction) -> Void
    var body: some View {
        ScrollView {
            ActionFunctionRows(functions: functions.filter { $0.category == category }, choose: choose)
                .padding(24)
        }
        .spiraFlowPage(category.title)
    }
}

struct ActionFunctionSearchView: View {
    let functions: [ActionFunction]
    @Binding var query: String
    let choose: (ActionFunction) -> Void
    var packageOperations: [PackageOperationSelection] = []
    var choosePackageOperation: ((PackageOperationSelection) -> Void)? = nil
    private var searchText: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var matchingOperations: [PackageOperationSelection] {
        guard choosePackageOperation != nil, !searchText.isEmpty else { return [] }
        return packageOperations.filter { $0.matchesSearch(searchText) }
    }
    private var matches: [ActionFunction] {
        let text = searchText
        guard !text.isEmpty else { return [] }
        return functions.filter {
            String(localized: $0.title).localizedStandardContains(text)
                || String(localized: $0.category.title).localizedStandardContains(text)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SpiraSearchField(prompt: L10n.Settings.searchFunctions, text: $query, focusesOnAppear: true)
            ScrollView {
                if !searchText.isEmpty {
                    VStack(alignment: .leading, spacing: 20) {
                        if !matches.isEmpty || matchingOperations.isEmpty {
                            ActionFunctionRows(functions: matches, showsCategory: true, choose: choose)
                        }
                        if let choosePackageOperation {
                            PackageOperationCatalogView(choices: matchingOperations, choose: choosePackageOperation, expandsPackages: true)
                        }
                    }.padding(4)
                }
            }
        }.padding(20)
        .spiraFlowPage(L10n.Settings.searchFunctions)
    }
}

private struct ActionFunctionRows: View {
    let functions: [ActionFunction]
    var showsCategory = false
    let choose: (ActionFunction) -> Void
    var body: some View {
        SpiraSettingsSection(style: .navigation) {
            VStack(spacing: 0) {
                ForEach(functions) { function in
                    SpiraSettingsNavigationRow(function.title,
                        subtitle: showsCategory ? function.category.title : nil, systemImage: function.icon) { choose(function) }
                }
                if functions.isEmpty {
                    Text(L10n.Settings.noMatchingFunctions).foregroundStyle(SpiraColors.contentSecondary).padding(.vertical, 12)
                }
            }
        }
    }
}

#if DEBUG
extension ActionFunctionCatalogView {
    func previewCategory(_ category: ActionFunction.Category) -> Self {
        var view = self; view._path = State(initialValue: [.category(category)]); return view
    }
    func previewSearch(_ query: String) -> Self {
        var view = self; view._path = State(initialValue: [.search]); view._query = State(initialValue: query); return view
    }
}
#Preview("Functions · Windows") {
    ActionFunctionCatalogView(capability: .oneShot, choose: { _ in }).previewCategory(.windows)
        .frame(width: 560, height: 680).background(SpiraColors.canvas)
}
#Preview("Functions · Search") {
    ActionFunctionCatalogView(choose: { _ in }).previewSearch("window")
        .frame(width: 560, height: 680).background(SpiraColors.canvas)
}
#Preview("Functions · Command") {
    ActionFunctionCatalogView(capability: .oneShot, choose: { _ in })
        .frame(width: 560, height: 680).background(SpiraColors.canvas)
}
#Preview("Functions · Continuous") {
    ActionFunctionCatalogView(capability: .continuous, choose: { _ in })
        .frame(width: 560, height: 500).background(SpiraColors.canvas)
}
#endif
