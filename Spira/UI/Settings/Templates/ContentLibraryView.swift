#if DEBUG
import SwiftUI
import SpiraExtensionKit

/// Content kinds are explicit. Search crosses kinds without acquiring an App destination.
struct ContentLibraryView: View {
    @Environment(\.templateSourcePackages) private var sourcePackages
    let definitions: [GestureSourceDefinition]
    var packages: [ExtensionPackage] = []
    let configurations: [PackageConfigurationDefinition]
    @Binding var selection: TemplateLibraryItem?
    @Binding var section: TemplateCenterSection
    @Binding var query: String
    @Binding var path: [TemplateCenterRoute]
    init(definitions: [GestureSourceDefinition], configurations: [PackageConfigurationDefinition] = [], selection: Binding<TemplateLibraryItem?>,
         section: Binding<TemplateCenterSection> = .constant(.appConfigurations), query: Binding<String> = .constant(""), path: Binding<[TemplateCenterRoute]> = .constant([]), packages: [ExtensionPackage] = []) {
        self.definitions = definitions; self.configurations = configurations; self._selection = selection
        self._section = section; self._query = query; self._path = path; self.packages = packages
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if path.last != .search {
                Picker(L10n.Settings.contentLibrary, selection: Binding(get: { section }, set: { next in
                    section = next; selection = nil; path = []
                })) {
                    ForEach(TemplateCenterSection.allCases, id: \.self) { item in Text(item.title).tag(item) }
                }.pickerStyle(.segmented)
            }
            SpiraFlowHost(path: $path) {
                VStack(alignment: .leading, spacing: 16) {
                    Button { path.append(.search) } label: {
                        SpiraSearchEntry(prompt: L10n.Settings.librarySearchAll, query: query)
                    }.buttonStyle(.plain)
                    Text(L10n.Settings.libraryBrowseHelp).font(.subheadline).foregroundStyle(SpiraColors.contentSecondary)
                    results(category: nil, searching: false)
                }
            } destination: { route in
                VStack(alignment: .leading, spacing: 12) {
                    SpiraPageHeader(verbatim: routeTitle(route), back: { path.removeLast() }, density: .compact)
                    switch route {
                    case .search:
                        SpiraSearchField(prompt: L10n.Settings.librarySearchAll, text: $query, focusesOnAppear: true)
                        results(category: nil, searching: true)
                    case .category(let category): results(category: category, searching: false)
                    }
                }
            }
        }.padding(20)
    }
    private func routeTitle(_ route: TemplateCenterRoute) -> String {
        switch route {
        case .search: String(localized: L10n.Settings.librarySearchAll)
        case .category(let category): category.displayName
        }
    }
    private func results(category: GestureContentCategory?, searching: Bool) -> some View {
        let items = TemplateLibraryResults(query: searching ? query : "", section: category == nil ? section : .gestures,
            category: category, definitions: definitions, presets: configurations)
        let sources = searching || section == .packages ? packages.filter { package in
            !searching || query.isEmpty || [package.manifest.localizedTitle(locale: LocalizationContext.locale.identifier), package.manifest.localizedSummary(locale: LocalizationContext.locale.identifier), package.manifest.author, package.manifest.id].contains { $0.localizedStandardContains(query) }
        } : []
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(sources, id: \.manifest.id) { package in
                    entry(.package(package.manifest.id), icon: "shippingbox", kind: L10n.Settings.extensionPackages, builtIn: false) {
                        Text(verbatim: package.manifest.localizedTitle(locale: LocalizationContext.locale.identifier))
                    } summary: {
                        VStack(alignment: .leading, spacing: 4) {
                            let summary = package.manifest.localizedSummary(locale: LocalizationContext.locale.identifier)
                            if !summary.isEmpty { Text(verbatim: summary) }
                            Text(verbatim: package.manifest.author + " · " + package.manifest.version)
                        }
                    }
                }
                if !items.appConfigurations.isEmpty {
                    Text(L10n.Settings.libraryAppScope).font(.subheadline).foregroundStyle(SpiraColors.contentSecondary)
                    ForEach(items.appConfigurations) { preset in
                        entry(.kit(preset.id), icon: "square.stack.3d.up", kind: L10n.Settings.configurations, builtIn: sourcePackages.first { $0.id == preset.packageID }?.source == .bundled) {
                            Text(verbatim: preset.displayTitle)
                        } summary: {
                            Text(verbatim: preset.displaySummary)
                            Text(verbatim: preset.displaySummary)
                            Text(verbatim: preset.dialActions.map { action in
                                action.nameResource.map { String(localized: $0) } ?? action.name
                            }.joined(separator: " · "))
                            ForEach(preset.edges, id: \.region) { edge in
                                if let definition = definitions.first(where: { $0.reference == edge.gesture }) {
                                    SpiraTemplateText(definition: definition).font(.caption)
                                }
                            }
                        }
                    }
                }
                if !items.gestures.isEmpty {
                    Text(L10n.Settings.libraryGestureScope).font(.subheadline).foregroundStyle(SpiraColors.contentSecondary)
                    ForEach(items.gestures) { definition in
                        entry(.template(definition.reference), icon: definition.category.icon, kind: L10n.Settings.gestureTemplates, builtIn: NativeContentCatalog.source(for: definition.reference, in: sourcePackages)?.source == .bundled) {
                            SpiraTemplateText(definition: definition)
                        } summary: {
                            SpiraTemplateText(definition: definition, summary: true)
                            Text(verbatim: definition.category.displayName)
                            SpiraTemplateSource(definition: definition)
                        }
                    }
                }
                if items.isEmpty && sources.isEmpty {
                    if searching { ContentUnavailableView.search(text: query) }
                    else if section == .packages { Text(L10n.Settings.packageSourcesEmpty).foregroundStyle(SpiraColors.contentSecondary) }
                    else { Text(L10n.Settings.noCompatibleTemplates).foregroundStyle(SpiraColors.contentSecondary) }
                }
            }.padding(4)
        }
    }
    private func entry<Title: View, Summary: View>(_ item: TemplateLibraryItem, icon: String, kind: LocalizedStringResource, builtIn: Bool,
        @ViewBuilder title: () -> Title, @ViewBuilder summary: () -> Summary) -> some View {
        Button { selection = item } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon).frame(width: 24).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    HStack { Text(kind); if builtIn { Text(L10n.Settings.libraryBuiltIn) } }
                        .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                    title().font(.headline)
                    VStack(alignment: .leading, spacing: 3) { summary() }
                        .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(selection == item ? SpiraColors.accentContainer : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selection == item ? .isSelected : [])
    }
}

#if DEBUG
#Preview("Template center · App configurations") {
    @Previewable @State var selection: TemplateLibraryItem?
    @Previewable @State var section = TemplateCenterSection.appConfigurations
    @Previewable @State var query = ""
    @Previewable @State var path: [TemplateCenterRoute] = []
    ContentLibraryView(definitions: AppPackageResources.initialGestures, configurations: (try! NativeContentCatalog(configuration: .demo, sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion)).configurations,
        selection: $selection, section: $section, query: $query, path: $path).frame(width: 620, height: 700)
}
#Preview("Template center · Resolve search") {
    ContentLibraryView(definitions: AppPackageResources.initialGestures, configurations: (try! NativeContentCatalog(configuration: .demo, sources: .app, locale: "en", hostVersion: AuthoringCompatibility.minimumHostVersion)).configurations,
        selection: .constant(nil), query: .constant("Resolve"), path: .constant([.search])).frame(width: 620, height: 700)
}
#endif

#endif
