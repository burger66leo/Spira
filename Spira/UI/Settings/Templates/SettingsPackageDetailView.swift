import SwiftUI
import SpiraExtensionKit

/// Package identity, gestures and operations.
struct SettingsPackageDetailView: View {
    let model: SettingsFeatureModel
    let unit: NativeContentPackage
    var back: (() -> Void)? = nil
    @Environment(\.settingsAppIcons) private var apps
    @State private var removal: SpiraConfiguration?
    @State private var showsInformation = false
    @State private var showsGuide = false
    var body: some View {
        VStack(spacing: 0) {
            packageHeader
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !unit.gestures.isEmpty {
                        SpiraSettingsSection(L10n.Settings.gestureTemplates, footer: L10n.Settings.packageTemplateVisibilityHelp) {
                            ForEach(unit.gestures) { recipe in
                                SpiraGestureTemplateRow(definition: recipe, showsSource: false,
                                    contentMuted: !model.isTemplateVisible(recipe.reference)) {
                                    HStack(spacing: 12) {
                                        Button(L10n.Settings.applyTemplate) {
                                            model.beginTemplateUse(.template(recipe.reference))
                                        }.disabled(model.isSaving)
                                        visibilityToggle([recipe.reference])
                                    }
                                }
                            }
                        }
                    }
                    if !unit.configuredOperations.isEmpty {
                        SpiraSettingsSection(L10n.Settings.packageOperations) {
                            ForEach(unit.configuredOperations) { operation in
                                SpiraContentRow(icon: operation.action.icon, enabled: operation.action.isEnabled, palette: operation.action.appearance.palette) {
                                    SpiraNameText(operation.action)
                                } summary: {
                                    HStack(spacing: 6) {
                                        Text(operation.action.capability == .continuous ? L10n.Settings.continuous : L10n.Settings.command)
                                        Text(verbatim: "·")
                                        Text(operation.action.type.label)
                                    }
                                } accessory: { EmptyView() }
                            }
                        }
                    }
                }.padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 20)
            }
        }
        .background(SpiraColors.canvas)
        .sheet(isPresented: $showsGuide) {
            PackageGuideView(manifest: unit.package.manifest, close: { showsGuide = false })
        }
        .confirmationDialog(L10n.Settings.packageRemoveSource, isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }), titleVisibility: .visible) {
            if let previous = removal {
                Button(L10n.Settings.packageKeepSettings) { Task { await model.removeAuthorPackage(unit.id, previous: previous) } }
            }
            Button(L10n.Common.cancel, role: .cancel) { removal = nil }
        } message: { Text(verbatim: removalMessage) }
    }

    private var packageHeader: some View {
        SpiraPageHeader(back: back) {
            HStack(alignment: .top, spacing: 12) {
                SpiraSettingsIcon(icon: unit.package.manifest.icon ?? .systemSymbol("shippingbox"),
                    size: 36, palette: unit.package.manifest.palette)
                VStack(alignment: .leading, spacing: 4) {
                    if case .applications(let ids) = unit.package.manifest.scope {
                        let names = ids.sorted().map { apps.name($0) ?? $0 }
                            .formatted(.list(type: .and).locale(LocalizationContext.locale))
                        let badge = Text(L10n.Settings.packageRestrictedTo(names))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(SpiraColors.contentSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(SpiraColors.surface, in: RoundedRectangle(cornerRadius: 5))
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { packageTitle; badge }
                                .fixedSize(horizontal: true, vertical: false)
                            VStack(alignment: .leading, spacing: 4) { packageTitle; badge }
                        }
                    } else {
                        packageTitle
                    }
                    if !unit.displaySummary.isEmpty {
                        Text(verbatim: unit.displaySummary)
                            .font(.system(size: 12))
                            .foregroundStyle(SpiraColors.contentSecondary)
                    }
                }
            }
        } actions: {
            appConfigurationAction
            if !unit.package.manifest.localizedGuide(locale: LocalizationContext.locale.identifier).isEmpty {
                Button(L10n.Settings.packageGuide, systemImage: "book") { showsGuide = true }
                    .labelStyle(.iconOnly)
                    .help(L10n.Settings.packageGuide)
            }
            packageMenu
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 12)
    }

    private var packageTitle: some View {
        Text(verbatim: unit.displayTitle)
            .font(.system(size: 17, weight: .semibold))
    }

    @ViewBuilder private var appConfigurationAction: some View {
        if let kit = unit.package.manifest.configurations.first {
            if unit.package.manifest.configurations.count == 1 {
                Button(L10n.Settings.packageApplyConfiguration) {
                    model.beginPackageKitUse(unit.id, kitID: kit.id)
                }.disabled(model.isSaving)
            } else {
                Menu {
                    ForEach(unit.package.manifest.configurations, id: \.id) { kit in
                        Button(GestureSourceAdapter.localized(kit.title, locale: LocalizationContext.locale.identifier)) {
                            model.beginPackageKitUse(unit.id, kitID: kit.id)
                        }
                    }
                } label: { Text(L10n.Settings.packageApplyConfiguration) }
                .disabled(model.isSaving)
            }
        }
    }
    private var packageMenu: some View {
        Menu {
            Button(L10n.Settings.packageInformation, systemImage: "info.circle") { showsInformation = true }
            if unit.source == .imported {
                Divider()
                Button(L10n.Settings.packageUpdateSource) { Task { await model.updateAuthorPackage(unit.id) } }
            } else if let offer = model.localPackageOffers.first(where: { $0.id == unit.id }), offer.state.canReview {
                Button(L10n.Settings.packageUpdate) { Task { await model.reviewLocalPackage(offer.package) } }
            }
            Divider()
            Button(L10n.Settings.packageRemove, role: .destructive) { removal = model.configuration }
        } label: {
            Label(L10n.Settings.packageOptions, systemImage: "ellipsis")
                .labelStyle(.iconOnly)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .disabled(model.isSaving)
        .popover(isPresented: $showsInformation) {
            VStack(alignment: .leading, spacing: 12) {
                Text(L10n.Settings.packageInformation).font(.headline)
                HStack(spacing: 6) {
                    if unit.source == .bundled {
                        Text(L10n.Settings.packageBundled)
                        Text(verbatim: "·").accessibilityHidden(true)
                    }
                    Text(verbatim: unit.package.manifest.author + " · " + unit.package.manifest.version)
                }
                .font(.callout)
                .foregroundStyle(SpiraColors.contentSecondary)
                LabeledContent(L10n.Settings.packageIdentifier) {
                    Text(verbatim: unit.id).font(.caption.monospaced()).textSelection(.enabled)
                }
                LabeledContent(L10n.Settings.packageLicense) {
                    Text(verbatim: unit.package.manifest.license).textSelection(.enabled)
                }
            }.padding(20)
        }
    }
    private var removalMessage: String {
        String(localized: L10n.Settings.packageRemovalHelp)
    }
    private func visibilityToggle(_ references: [GestureSourceReference]) -> some View {
        Toggle(L10n.Settings.showInGestureSettings, isOn: Binding(
            get: { references.allSatisfy(model.isTemplateVisible) },
            set: { visible in Task { await model.setTemplatesVisible(visible, references: references) } }))
            .labelsHidden().toggleStyle(.checkbox)
            .id(references)
            .disabled(model.isSavingTemplateVisibility)
            .help(L10n.Settings.showInGestureSettings)
    }
}

struct PackageGuideView: View {
    static let size = CGSize(width: 560, height: 470)
    let manifest: ExtensionManifest
    let close: () -> Void

    var body: some View {
        let locale = LocalizationContext.locale.identifier
        let summary = manifest.localizedSummary(locale: locale)
        let blocks = Self.blocks(from: manifest.localizedGuide(locale: locale))
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 14) {
                        SpiraSettingsIcon(icon: manifest.icon ?? .systemSymbol("shippingbox"), size: 40, palette: manifest.palette)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: manifest.localizedTitle(locale: locale))
                                .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                            if !summary.isEmpty {
                                Text(verbatim: summary)
                                    .font(.callout).foregroundStyle(SpiraColors.contentSecondary)
                            }
                        }
                    }
                    Divider().padding(.vertical, 4)
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                        if block.heading {
                            Text(block.text).font(.headline).accessibilityAddTraits(.isHeader)
                                .padding(.top, 6)
                        } else {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                if let marker = block.marker { Text(verbatim: marker).accessibilityHidden(true) }
                                Text(block.text)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
                .textSelection(.enabled)
            }
            SpiraActionBar {
                Button(L10n.Common.close, action: close).keyboardShortcut(.cancelAction)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(SpiraColors.canvas)
        .foregroundStyle(SpiraColors.contentPrimary)
        .tint(SpiraColors.accentContent)
        .environment(\.openURL, OpenURLAction { url in
            switch url.scheme?.lowercased() {
            case "https", "http": .systemAction
            default: .discarded
            }
        })
    }

    private struct Block {
        let id: Int?
        var text: AttributedString
        var heading = false
        var marker: String?
    }

    private static func blocks(from markdown: String) -> [Block] {
        guard let document = try? AttributedString(markdown: markdown) else {
            return [.init(id: nil, text: AttributedString(markdown))]
        }
        var result: [Block] = []
        for run in document.runs {
            let components = run.presentationIntent?.components ?? []
            let intent = components.first
            let text = AttributedString(document[run.range])
            if let last = result.indices.last, result[last].id == intent?.identity {
                result[last].text.append(text)
                continue
            }
            var block = Block(id: intent?.identity, text: text)
            if case .header = intent?.kind { block.heading = true }
            for component in components {
                switch component.kind {
                case .listItem(let ordinal): block.marker = "\(ordinal)."
                case .unorderedList: block.marker = "•"
                default: break
                }
            }
            result.append(block)
        }
        return result
    }
}

#if DEBUG
#Preview("Codex · Package overview") {
    PackageGuideView(manifest: AppPackageResources.codex.manifest, close: {})
}

#Preview("Affinity · Package detail") {
    let package = AppPackageResources.affinity
    let source = try! NativeContentPackage(package: package, source: .bundled, locale: LocalizationContext.locale.identifier)
    let gesture = source.gestures.first!
    let catalog: (SpiraConfiguration) throws -> NativeContentCatalog = {
        try .init(configuration: $0, sources: .app, locale: LocalizationContext.locale.identifier, hostVersion: AuthoringCompatibility.minimumHostVersion)
    }
    let applied = try! GestureConfigurationCommand.applyGesture(reference: gesture.reference,
        destination: .application("com.canva.affinity"), placement: .dial)
        .applying(to: GestureConfigurationCommand.storeOffer(package.manifest.id).applying(to: .demo, catalog: catalog), catalog: catalog)
    let memory = SpiraPreviewMemory(applied)
    SettingsPackageDetailView(model: SettingsFeatureModel(dependencies: memory.dependencies), unit: source)
        .frame(width: 660, height: 740)
}
#endif
