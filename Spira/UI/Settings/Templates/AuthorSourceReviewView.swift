import SwiftUI
import SpiraExtensionKit

/// Source storage is reviewed separately from local gesture application.
struct AuthorSourceReviewView: View {
    @Environment(\.settingsAppIcons) private var apps
    let review: AuthorSourceReview
    let error: String?
    let isSaving: Bool
    let save: () async -> Bool
    let close: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            SpiraContextHeader { Text(L10n.System.importAuthorPackage) }
            SpiraReviewSurface(isBusy: isSaving, error: error.map { Text(verbatim: $0) }, cancel: close) {
                HStack(alignment: .top, spacing: 14) {
                    SpiraSettingsIcon(icon: review.package.manifest.icon ?? .systemSymbol("shippingbox"),
                        size: 48, palette: review.package.manifest.palette)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: review.package.manifest.localizedTitle(locale: LocalizationContext.locale.identifier))
                            .font(.title2.weight(.semibold))
                        let summary = review.package.manifest.localizedSummary(locale: LocalizationContext.locale.identifier)
                        if !summary.isEmpty {
                            Text(verbatim: summary).font(.callout).foregroundStyle(SpiraColors.contentSecondary)
                        }
                        if case .applications(let ids) = review.package.manifest.scope {
                            Text(L10n.Settings.packageRestrictedTo(ids.sorted().map { apps.name($0) ?? $0 }.formatted(.list(type: .and).locale(LocalizationContext.locale))))
                                .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                        }
                        Text(verbatim: review.package.manifest.author + " · " + version)
                            .font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                    }
                }
                if review.candidate == review.previous {
                    Label(L10n.Settings.packageAlreadyImported, systemImage: "checkmark.circle")
                        .font(.callout).foregroundStyle(SpiraColors.contentSecondary)
                }
                Text(L10n.Settings.packageImportHelp).font(.callout).foregroundStyle(SpiraColors.contentSecondary)
                if !review.content.gestures.isEmpty {
                    DisclosureGroup {
                        ForEach(review.content.gestures, id: \.definition.id) { resolved in
                            contentRow(icon: resolved.definition.icon ?? review.package.manifest.icon ?? .systemSymbol("hand.draw"),
                                palette: review.package.manifest.palette,
                                title: GestureSourceAdapter.localized(resolved.definition.title, locale: LocalizationContext.locale.identifier))
                        }
                    } label: { contentsLabel(L10n.Settings.gestureTemplates, count: review.content.gestures.count) }
                }
                let operations = review.content.operations.filter {
                    if case .needsLocalSetup = $0.configuration { return false }; return true
                }
                if !operations.isEmpty {
                    DisclosureGroup {
                        ForEach(operations, id: \.id) { operation in
                            if let action = try? GestureSourceAdapter.action(operation, package: review.package, locale: LocalizationContext.locale.identifier) {
                                HStack(spacing: 12) {
                                    SpiraSettingsIcon(action: action)
                                    Text(verbatim: action.displayName).font(.callout)
                                    Spacer(minLength: 0)
                                }.padding(.vertical, 3)
                            }
                        }
                    } label: { contentsLabel(L10n.Settings.packageOperations, count: operations.count) }
                }
                if !review.content.configurations.isEmpty {
                    DisclosureGroup {
                        ForEach(review.content.configurations, id: \.id) { kit in
                            contentRow(icon: .systemSymbol("square.grid.2x2"),
                                title: GestureSourceAdapter.localized(kit.title, locale: LocalizationContext.locale.identifier))
                        }
                        Text(L10n.Settings.packageConfigurationImportHelp).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                    } label: { contentsLabel(L10n.Settings.configurations, count: review.content.configurations.count) }
                }
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 8) {
                        LabeledContent(L10n.Settings.packageIdentifier) {
                            Text(verbatim: review.package.manifest.id).textSelection(.enabled)
                        }
                        LabeledContent(L10n.Settings.packageLicense) {
                            Text(verbatim: review.package.manifest.license)
                        }
                        Text(L10n.System.authorPackageRequirements(review.package.manifest.minimumHostVersion))
                    }.font(.caption).foregroundStyle(SpiraColors.contentSecondary).padding(.top, 8)
                } label: { Text(L10n.Settings.packageInformation).font(.callout) }
            } confirmation: {
                Button(review.previous.sourcePackages.contains(where: { $0.manifest.id == review.package.manifest.id }) ? L10n.Settings.packageUpdate : L10n.Settings.packageInstall) { Task { _ = await save() } }
                    .keyboardShortcut(.defaultAction).disabled(review.candidate == review.previous)
            }
        }.frame(width: 580, height: 640).background(SpiraColors.canvas)
    }
    private func contentsLabel(_ title: LocalizedStringResource, count: Int) -> some View {
        HStack {
            Text(title).font(.callout.weight(.medium))
            Spacer()
            Text(count, format: .number).font(.callout.monospacedDigit()).foregroundStyle(SpiraColors.contentSecondary)
        }.padding(.vertical, 6)
    }
    private var version: String {
        if let previous = review.previous.sourcePackages.first(where: { $0.manifest.id == review.package.manifest.id }),
           previous.manifest.version != review.package.manifest.version {
            return previous.manifest.version + " → " + review.package.manifest.version
        }
        return review.package.manifest.version
    }
    private func contentRow(icon: ExtensionIcon, palette: AppearancePalette? = nil, title: String) -> some View {
        HStack(spacing: 12) {
            SpiraSettingsIcon(icon: icon, palette: palette)
            Text(verbatim: title).font(.callout)
            Spacer(minLength: 0)
        }.padding(.vertical, 3)
    }

}

struct BuiltInPackageUpdateView: View {
    static let size = CGSize(width: 480, height: 312)
    let model: SettingsFeatureModel
    let review: BuiltInPackageUpdateReview

    var body: some View {
        SpiraReviewSurface(isBusy: model.isSaving, error: model.message.map { Text(verbatim: $0) }, cancel: model.dismissSheet) {
            Text(L10n.Settings.packageUpdate)
                .font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            SpiraSettingsSection(style: .navigation) {
                ForEach(review.offers) { offer in
                    let manifest = offer.package.manifest
                    HStack(spacing: 12) {
                        SpiraSettingsIcon(icon: manifest.icon ?? .systemSymbol("shippingbox"), palette: manifest.palette)
                        Text(verbatim: manifest.localizedTitle(locale: LocalizationContext.locale.identifier))
                            .font(.callout.weight(.medium))
                        Spacer(minLength: 8)
                        if let installed = offer.installed {
                            Text(verbatim: installed.manifest.version + " → " + manifest.version)
                                .font(.callout.monospacedDigit()).foregroundStyle(SpiraColors.contentSecondary)
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
            }
        } confirmation: {
            Button(L10n.Settings.packageUpdateAll(review.offers.count)) {
                Task { await model.confirmBuiltInPackageUpdates(review) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.unknownWriteRequestID != nil || model.loadError != nil)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(SpiraColors.canvas)
    }
}

#if DEBUG
#Preview("Window package · already imported") {
    let package = SettingsAuthorCanvasFixtures.windowPackage()
    let previous = try! PackageSourceLifecycle.storing(package, in: .demo)
    AuthorSourceReviewView(review: try! .init(package: package, review: .init(handle: UUID(), prepared: ConfigurationPlanner.prepared(previous, previous: previous))),
        error: nil, isSaving: false, save: { false }, close: {})
}
#Preview("Window package source review") {
    AuthorSourceReviewView(review: SettingsAuthorCanvasFixtures.sourceReview(package: SettingsAuthorCanvasFixtures.windowPackage()),
        error: nil, isSaving: false, save: { false }, close: {})
}
#endif
