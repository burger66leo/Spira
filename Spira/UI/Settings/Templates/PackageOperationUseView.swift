import SwiftUI

/// Choosing an existing compatible native slot does not mutate the selected App or settings.
struct PackageOperationUseView: View {
    let context: PackageOperationUseContext
    let error: String?
    let choose: (ActionPlacement) -> Void
    let close: () -> Void
    @Environment(\.settingsAppIcons) private var apps
    @State private var path: [String] = []
    var body: some View {
        VStack(spacing: 0) {
            SpiraContextHeader { SpiraNameText(context.selection.action) }
            SpiraFlowHost(path: $path, cancel: close) {
                ScrollView {
                    VStack(spacing: 8) {
                        if context.previous.profiles.allSatisfy({ context.selection.placements(in: context.previous, profileID: $0.id).isEmpty }) {
                            Text(L10n.Settings.noCompatibleTemplatePositions).font(.callout).foregroundStyle(SpiraColors.contentSecondary)
                        }
                        ForEach(context.previous.profiles) { profile in
                            ContentPlacementAppRow(profile: profile,
                                isAvailable: !context.selection.placements(in: context.previous, profileID: profile.id).isEmpty) {
                                path.append(profile.id)
                            }
                        }
                    }.padding(20)
                }.spiraFlowPage(L10n.Settings.chooseTemplateApp, showsBack: false)
            } destination: { profileID in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if let profile = context.previous.profiles.first(where: { $0.id == profileID }) {
                            Text(verbatim: apps.displayName(for: profile)).font(.headline)
                        }
                        let placements = context.selection.placements(in: context.previous, profileID: profileID)
                        ForEach(placements, id: \.self) { placement in
                            ContentPlacementPositionRow(region: placement.region, action: { choose(placement) }) {
                                slotTitle(placement)
                            }
                        }
                    }.padding(20)
                }.spiraFlowPage(L10n.Settings.chooseTemplatePosition)
            }
            if let error { Text(verbatim: error).font(.caption).foregroundStyle(SpiraColors.warningContent).padding(16) }
        }.frame(width: 600, height: 720).background(SpiraColors.canvas)
    }
    @ViewBuilder private func slotTitle(_ placement: ActionPlacement) -> some View {
        let binding = context.previous.profiles.first(where: { $0.id == placement.profileID }).flatMap { profile in
            context.previous.effectiveGestures(for: profile).first { $0.startRegion == placement.region }
        }
        switch placement.slot {
        case .dial(let id):
            if let id, let action = context.previous.actions.first(where: { $0.id == id }) { SpiraNameText(action) }
            else { Text(L10n.Settings.createNewAction) }
        case .stage(let index, let negative):
            Text(L10n.Settings.zoneNumber(index + 1))
            if let axis = binding?.axis { Text(axis.directionTitle(negative ? .negative : .positive)) }
        case .shuttle(let role): Text(role.title)
        case .continuous: Text(context.selection.action.type.label)
        case .tap(let id):
            Text(L10n.Settings.operationTap)
            if let id, let index = binding?.triggerConfiguration.tapZones?.firstIndex(where: { $0.id == id }) {
                Text(L10n.Settings.zoneNumber(index + 1))
            }
        case .template(let id):
            Text(verbatim: binding?.slotBindings?.first(where: { $0.id == id })?.slot.title ?? "")
        }
    }
}


// The flows supply availability and slot details. Rows own presentation and button semantics.
struct ContentPlacementAppRow: View {
    let profile: AppProfile
    let isAvailable: Bool
    let action: () -> Void
    @Environment(\.settingsAppIcons) private var apps

    var body: some View {
        ContentPlacementPickerRow(title: Text(verbatim: apps.displayName(for: profile)), action: action) {
            AppProfileIcon(profile: profile, size: 20)
        } detail: {
            if !isAvailable { Text(L10n.Settings.noCompatibleTemplatePositions) }
        }
        .disabled(!isAvailable)
    }
}

struct ContentPlacementPositionRow<Detail: View>: View {
    let region: GestureStartRegion?
    let action: () -> Void
    @ViewBuilder let detail: () -> Detail

    var body: some View {
        ContentPlacementPickerRow(title: Text(region?.title ?? L10n.Settings.dial), action: action) {
            Image(systemName: region == nil ? "rotate.right" : "hand.draw")
                .font(.system(size: 17, weight: .medium))
        } detail: { detail() }
    }
}

private struct ContentPlacementPickerRow<Icon: View, Detail: View>: View {
    let title: Text
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder let detail: () -> Detail

    var body: some View {
        SpiraSettingsNavigationRow(action: action) {
            SpiraSettingsContentRow {
                icon()
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    title.font(.body.weight(.medium)).foregroundStyle(SpiraColors.contentPrimary)
                    detail().font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                }
                .accessibilityElement(children: .combine)
            } accessory: { EmptyView() }
        }
    }
}

#if DEBUG
extension PackageOperationUseView {
    func previewPositions(_ profileID: String) -> Self {
        var view = self
        view._path = State(initialValue: [profileID])
        return view
    }
}
#endif
