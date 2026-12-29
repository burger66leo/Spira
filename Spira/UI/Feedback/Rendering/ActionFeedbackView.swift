import SwiftUI
import SpiraExtensionKit

enum ActionFeedbackSubject {
    case action(SpiraAction)
    case operation(title: LocalizedStringResource, icon: ExtensionIcon)

    var icon: ExtensionIcon {
        switch self { case .action(let action): action.icon; case .operation(_, let icon): icon }
    }
}

struct ActionFeedbackView: View {
    let subject: ActionFeedbackSubject
    let detail: String?
    var geometry = PreparedIconGeometry()

    var body: some View {
        HStack(spacing: 12) {
            SpiraIcon(subject.icon, size: 22, foreground: FloatingFeedbackStyle.iconStyle(.error).foreground, prepared: geometry.value(for: subject.icon)).font(.system(size: 22))
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Group {
                    switch subject {
                    case .action(let action): SpiraNameText(action)
                    case .operation(let title, _): Text(title)
                    }
                }.font(.system(size: 14, weight: .semibold))
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(5) }
            }
            Spacer()
        }
        .padding(.horizontal, 17)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.3)))
        .padding(4)
    }
}

#Preview("Shuttle failure") {
    ActionFeedbackView(subject: .operation(title: L10n.Settings.shuttleOperation, icon: .systemSymbol("backward.end.fill")),
        detail: String(localized: L10n.System.shuttleStopUnconfirmed))
        .frame(width: 360, height: 132)
}
