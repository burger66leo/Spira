import SwiftUI

struct SettingsStatusFooter: View {
    let model: SettingsFeatureModel
    var body: some View {
        HStack { Spacer(); workspaceMessage }.padding(.horizontal, 24).padding(.vertical, 12)
    }
    @ViewBuilder private var workspaceMessage: some View {
        if let message = model.message {
            Text(message).font(.caption).foregroundStyle(SpiraColors.warningContent)
                .lineLimit(2)
            if model.unknownWriteRequestID != nil {
                Button(L10n.Settings.reviewLatestSettings) { Task { await model.reviewLatestSettings() } }
                    .font(.caption).disabled(model.isSaving)
            } else {
                Button(L10n.Settings.dismiss, action: model.dismissMessage).font(.caption)
            }
        }
    }

}
