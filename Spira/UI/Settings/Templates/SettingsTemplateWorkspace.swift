import SwiftUI
import SpiraExtensionKit

/// Formal content navigation has two surfaces: optional offers and a package detail.
struct SettingsTemplateWorkspace: View {
    let model: SettingsFeatureModel
    @Environment(\.settingsAppIcons) private var apps
    @State private var query = ""
    @State private var isPreparingUpdates = false
    private enum Page: Hashable {
        case packages
        case package(String)
    }

    private var canGoBack: Bool { !model.isSaving && model.presentedSheet == nil }

    var body: some View {
        let selectedPackage = model.packageUnit(containing: model.librarySelection)
        let pages: [Page] = [.packages] + (selectedPackage.map { [.package($0.id)] } ?? [])
        VStack(spacing: 0) {
            SpiraPageStack(pages: pages, canGoBack: canGoBack, onBack: showPackageList) { page in
                switch page {
                case .packages:
                    localPackages
                case .package(let id):
                    if let package = model.packageUnit(containing: .package(id)) {
                        SettingsPackageDetailView(model: model, unit: package, back: showPackageList)
                    }
                }
            }
            if model.message != nil { SettingsStatusFooter(model: model) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(SpiraColors.canvas)
    }

    private func showPackageList() {
        guard canGoBack else { return }
        model.selectTemplateLibraryItem(nil)
    }

    private var localPackages: some View {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let terms = search.split(whereSeparator: \.isWhitespace).map(String.init)
        let locale = LocalizationContext.locale
        let installed = model.packageUnits.filter {
            $0.package.matchesLibrarySearch(terms, locale: locale, applicationName: apps.name)
        }
        let available = model.localPackageOffers.filter {
            $0.installed == nil && $0.package.matchesLibrarySearch(terms, locale: locale, applicationName: apps.name)
        }

        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                SpiraPageHeader {
                    Text(L10n.Settings.extensionPackages).font(.title2.weight(.semibold))
                } actions: {
                    Button(L10n.System.importAuthorPackage) { Task { await model.importAuthorPackage() } }
                        .buttonStyle(.borderless)
                }
                SpiraSearchField(prompt: L10n.Settings.searchExtensionPackages, text: $query, supportsFindShortcut: true)
                    .padding(.horizontal, -4)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if !terms.isEmpty && installed.isEmpty && available.isEmpty {
                            ContentUnavailableView {
                                Label(L10n.Settings.noExtensionPackageResults(search), systemImage: "magnifyingglass")
                            } actions: {
                                Button(L10n.Common.clearSearch) { query = "" }
                            }
                            .padding(.vertical, 24)
                        } else {
                            if !installed.isEmpty {
                                installedPackages(installed, isSearching: !terms.isEmpty)
                            } else if terms.isEmpty {
                                SpiraSettingsSection(L10n.Settings.packageAdded) {
                                    Text(available.isEmpty ? L10n.Settings.packageEmptyImport : L10n.Settings.packageEmptyBrowse)
                                        .font(.callout).foregroundStyle(SpiraColors.contentSecondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            if !available.isEmpty {
                                availablePackages(available)
                            }
                        }
                    }
                    .padding(20)
                    .id(Page.packages)
                }
                .onChange(of: search) { proxy.scrollTo(Page.packages, anchor: .top) }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func installedPackages(_ packages: [NativeContentPackage], isSearching: Bool) -> some View {
        let updates = model.builtInPackageUpdates
        let updateIDs = Set(updates.map(\.id))
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.Settings.packageAdded).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if !isSearching && !updates.isEmpty {
                    Button(L10n.Settings.packageUpdateAll(updates.count)) {
                        isPreparingUpdates = true
                        Task {
                            await model.reviewBuiltInPackageUpdates(updates)
                            isPreparingUpdates = false
                        }
                    }
                    .buttonStyle(.borderless)
                    .disabled(isPreparingUpdates || !model.canReviewPackageUpdates)
                }
            }
            .padding(.horizontal, 16)
            SpiraSettingsSection(style: .navigation) {
                ForEach(packages) { unit in
                    SpiraSettingsNavigationRow(action: { Task { await model.viewAuthorPackage(unit.id) } }) {
                        packageRow(unit.package.manifest) {
                            if updateIDs.contains(unit.id) {
                                Text(L10n.Settings.packageUpdateAvailable)
                                    .font(.caption)
                                    .foregroundStyle(SpiraColors.accentContent)
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(SpiraColors.canvas, in: Capsule())
                            }
                        }
                    }
                }
            }
        }
    }

    private func availablePackages(_ offers: [NativePackageOffer]) -> some View {
        let previous = model.configuration
        return SpiraSettingsSection(L10n.Settings.localPackages, style: .navigation) {
            ForEach(offers) { offer in
                packageRow(offer.package.manifest, state: offer.state) {
                    Button(L10n.Settings.packageInstall) { Task { await model.addBuiltInPackage(offer, previous: previous) } }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(offer.state != .available || model.isSaving || model.loadError != nil || model.unknownWriteRequestID != nil)
                }
            }
        }
    }

    private func packageRow<Accessory: View>(_ manifest: ExtensionManifest, state: NativePackageOffer.State? = nil,
                                              @ViewBuilder accessory: @escaping () -> Accessory) -> some View {
        let locale = LocalizationContext.locale
        return SpiraContentRow(icon: manifest.icon ?? .systemSymbol("shippingbox"), palette: manifest.palette) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: manifest.localizedTitle(locale: locale.identifier)).layoutPriority(1)
                if let identifiers = manifest.scope.bundleIdentifiers {
                    let names = identifiers.sorted().map { apps.name($0) ?? $0 }
                        .formatted(.list(type: .and).locale(locale))
                    Text(L10n.Settings.packageRestrictedTo(names))
                        .font(.caption).foregroundStyle(SpiraColors.contentSecondary).lineLimit(1)
                }
            }
        } summary: {
            if case .unavailable(let reason) = state {
                Text(verbatim: reason).foregroundStyle(SpiraColors.warningContent).lineLimit(2)
            } else {
                let summary = manifest.localizedSummary(locale: locale.identifier)
                if !summary.isEmpty { Text(verbatim: summary).lineLimit(2) }
            }
        } accessory: { accessory() }
    }

}

#if DEBUG
#Preview("Extensions · Empty library") {
    var configuration = SpiraConfiguration.demo
    configuration.sourceEntries = []
    let model = SettingsFeatureModel(dependencies: SpiraPreviewMemory(configuration).dependencies)
    return SettingsTemplateWorkspace(model: model).frame(width: 700, height: 680)
}
#Preview("Local packages · Update available") {
    SettingsTemplateWorkspace(model: SettingsAuthorCanvasFixtures.packageUpdates())
        .frame(width: 700, height: 680)
}
#Preview("Local packages · Newer installed source") {
    SettingsTemplateWorkspace(model: SettingsAuthorCanvasFixtures.localLibrary(installedVersion: "99.0.0"))
        .frame(width: 700, height: 680)
}
#Preview("Local packages · Host requirements") {
    SettingsTemplateWorkspace(model: SettingsAuthorCanvasFixtures.localLibrary(hostVersion: "1.0.0"))
        .frame(width: 700, height: 680)
}
#endif
