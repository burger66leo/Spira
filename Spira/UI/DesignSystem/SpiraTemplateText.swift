import SwiftUI

/// Extension metadata is already localized by the adapter and remains literal user data.
struct SpiraTemplateText: View {
    let definition: GestureSourceDefinition
    var summary = false

    var body: some View {
        if let value = summary ? definition.externalSummary : definition.externalTitle {
            Text(verbatim: value)
        } else {
            Text(summary ? definition.summary : definition.title)
        }
    }
}

/// One template presentation across catalog management and destination selection.
struct SpiraGestureTemplateRow<Accessory: View>: View {
    let definition: GestureSourceDefinition
    var showsSource = true
    var contentMuted = false
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        SpiraContentRow(icon: definition.icon, contentMuted: contentMuted, palette: definition.appearance.palette) {
            SpiraTemplateText(definition: definition)
        } summary: {
            if !(definition.externalSummary ?? String(localized: definition.summary)).isEmpty {
                SpiraTemplateText(definition: definition, summary: true)
                    .lineLimit(2)
            }
            if showsSource { SpiraTemplateSource(definition: definition) }
        } accessory: { accessory() }
    }
}

private struct TemplateSourcePackagesKey: EnvironmentKey {
    static let defaultValue: [NativeContentPackage] = []
}
private struct GestureDestinationNameKey: EnvironmentKey {
    static let defaultValue: String? = nil
}
extension EnvironmentValues {
    var templateSourcePackages: [NativeContentPackage] {
        get { self[TemplateSourcePackagesKey.self] }
        set { self[TemplateSourcePackagesKey.self] = newValue }
    }
    var gestureDestinationName: String? {
        get { self[GestureDestinationNameKey.self] }
        set { self[GestureDestinationNameKey.self] = newValue }
    }
}

/// Presentation consumes captured catalog data; no live lookup or stored label inference.
struct SpiraTemplateSource: View {
    let definition: GestureSourceDefinition
    @Environment(\.templateSourcePackages) private var packages
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let package = NativeContentCatalog.source(for: definition.reference, in: packages) {
                HStack(spacing: 4) {
                    Text(package.source == .bundled ? L10n.Settings.packageBundled : L10n.Settings.packageImported)
                    Text(verbatim: "· " + package.package.manifest.localizedTitle(locale: LocalizationContext.locale.identifier) + " · " + package.package.manifest.author + " · " + package.package.manifest.version)
                }
                Text(verbatim: package.id).font(.caption2.monospaced())
            } else {
                Text(verbatim: definition.reference.source.packageID).font(.caption2.monospaced())
            }
        }.font(.caption).foregroundStyle(SpiraColors.contentSecondary)
    }
}
