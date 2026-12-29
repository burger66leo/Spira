import SwiftUI

/// A compact selection button on the trailing side of the shared icon settings row.
struct SpiraSettingsSelectRow<Option: Hashable>: View {
    let title: LocalizedStringResource
    var subtitle: LocalizedStringResource? = nil
    let systemImage: String
    let options: [Option]
    let selected: Option?
    let optionTitle: (Option) -> LocalizedStringResource
    var isOptionEnabled: (Option) -> Bool = { _ in true }
    let choose: (Option) -> Void
    var information: SpiraSettingsInformation? = nil

    var body: some View {
        SpiraSettingsRow(title, subtitle: subtitle, systemImage: systemImage,
                         information: information) {
            SpiraSettingsMenu(title: title, options: options, selected: selected,
                optionLabel: { Text(optionTitle($0)) }, isOptionEnabled: isOptionEnabled, choose: choose)
        }
    }
}

/// Shared menu presentation for typed resources and already-localized package names.
/// Callers own validation and selection; this component owns the label and menu affordance.
struct SpiraSettingsMenu<Option: Hashable>: View {
    let title: LocalizedStringResource
    let options: [Option]
    let selected: Option?
    let optionLabel: (Option) -> Text
    var placeholder: LocalizedStringResource = L10n.Settings.custom
    var isOptionEnabled: (Option) -> Bool = { _ in true }
    let choose: (Option) -> Void

    private var selectionLabel: Text {
        selected.map(optionLabel) ?? Text(placeholder)
    }

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { option in
                Button { choose(option) } label: {
                    if selected == option {
                        Label { optionLabel(option) } icon: { Image(systemName: "checkmark") }
                    } else { optionLabel(option) }
                }
                .disabled(!isOptionEnabled(option))
                .accessibilityAddTraits(selected == option ? .isSelected : [])
            }
        } label: {
            SpiraSettingsSelectionLabel {
                selectionLabel.lineLimit(2).font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Keep the visible button against the row's trailing edge when the
            // selection is shorter than the menu's maximum width.
            .frame(maxWidth: 160, alignment: .trailing)
        }
        // Button style preserves the supplied label; the borderless style can substitute
        // a platform-rendered title/indicator and discard the custom label geometry.
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 160, alignment: .trailing)
        .accessibilityLabel(title)
        .accessibilityValue(selectionLabel)
    }
}

/// Shared picker/popover trigger: callers choose content, the design system owns appearance.
struct SpiraSettingsSelectionLabel<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        HStack(spacing: 8) {
            content()
            Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                .frame(width: 12).fixedSize().layoutPriority(1).accessibilityHidden(true)
        }
        .padding(.horizontal, 10).frame(minHeight: 32)
        .foregroundStyle(SpiraColors.contentPrimary)
        .background(SpiraColors.neutralContainer, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
    }
}
