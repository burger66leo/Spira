import SwiftUI
import SpiraExtensionKit

/// Spira-owned settings primitives, inspired by TriSphere's icon/label/accessory layout.
/// They render supplied state and never own preferences or system access.
private enum SpiraSettingsRowMetrics {
    static let iconSize: CGFloat = 32
    static let spacing: CGFloat = 12
    static let textInset = iconSize + spacing
}

enum SpiraSettingsIconTone {
    case accent, neutral, success, warning

    var background: Color {
        switch self {
        case .accent: SpiraColors.accentFill
        case .neutral: SpiraColors.neutralContainer
        case .success: SpiraColors.successFill
        case .warning: SpiraColors.warningFill
        }
    }

    var content: Color {
        switch self {
        case .accent: SpiraColors.onAccentFill
        case .neutral: SpiraColors.onNeutralContainer
        case .success: SpiraColors.onSuccessFill
        case .warning: SpiraColors.onWarningFill
        }
    }
}

/// One settings surface for native symbols and authored image content.
struct SpiraSettingsIconTile<Icon: View>: View {
    @Environment(\.settingsSurfaceHierarchy) private var surfaces
    var size: CGFloat = 32
    var tone: SpiraSettingsIconTone = .neutral
    var style: IconVisualStyle? = nil
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        icon()
            .opacity(style?.glyphOpacity ?? 1)
            .foregroundStyle(style?.foreground ?? tone.content)
            .frame(width: size, height: size)
            .background(style?.background ?? (tone == .neutral ? surfaces.neutralTile : tone.background),
                        in: RoundedRectangle(cornerRadius: size / 4, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: size / 4, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension IconVisualStyle {
    static func decorated(_ state: IconVisualState, palette: AppearancePalette?, neutral: Color) -> Self {
        switch state {
        case .normal: return .init(foreground: palette?.foreground.swiftUIColor ?? SpiraColors.onNeutralContainer, background: palette?.background.swiftUIColor ?? neutral)
        case .selected: return .init(foreground: SpiraColors.onAccentFill, background: SpiraColors.accentFill)
        case .waiting: return .init(foreground: SpiraColors.onNeutralContainer, background: neutral, glyphOpacity: 0.45)
        case .disabled: return .init(foreground: SpiraColors.contentTertiary, background: neutral, glyphOpacity: 0.45)
        case .error: return .init(foreground: SpiraColors.onDangerContainer, background: SpiraColors.dangerContainer)
        }
    }
}
struct SpiraSettingsIcon: View {
    let icon: ExtensionIcon
    var size: CGFloat = 32
    var palette: AppearancePalette? = nil
    var selected = false
    var waiting = false
    var error = false
    private var action: SpiraAction? = nil
    @Environment(\.isEnabled) private var enabled
    @Environment(\.settingsSurfaceHierarchy) private var surfaces
    init(icon: ExtensionIcon, size: CGFloat = 32, palette: AppearancePalette? = nil, selected: Bool = false, waiting: Bool = false, error: Bool = false) {
        self.icon = icon; self.size = size; self.palette = palette; self.selected = selected; self.waiting = waiting; self.error = error
    }
    init(action: SpiraAction, size: CGFloat = 32, selected: Bool = false) {
        self.init(icon: action.icon, size: size, palette: action.appearance.palette, selected: selected); self.action = action
    }
    var body: some View {
        let state = IconVisualState.resolve(error: error, enabled: enabled && (action?.isEnabled ?? true), waiting: waiting, selected: selected)
        let style = IconVisualStyle.decorated(state, palette: palette, neutral: surfaces.neutralTile)
        SpiraSettingsIconTile(size: size, style: style) {
            if let action { SpiraIcon(action: action, size: size * 17 / 32, foreground: style.foreground) }
            else { SpiraIcon(icon, size: size * 17 / 32, foreground: style.foreground) }
        }
    }
}

/// Content geometry only. Callers own navigation, selection or independent controls.
struct SpiraContentRow<Title: View, Summary: View, Accessory: View>: View {
    let icon: ExtensionIcon
    var enabled = true
    var contentMuted = false
    var palette: AppearancePalette? = nil
    @ViewBuilder var title: () -> Title
    @ViewBuilder var summary: () -> Summary
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            SpiraSettingsIcon(icon: icon, palette: palette)
                .disabled(!enabled)
                .saturation(contentMuted ? 0 : 1)
                .opacity(contentMuted ? 0.65 : 1)
            VStack(alignment: .leading, spacing: 5) {
                title().font(.callout.weight(.medium)).foregroundStyle(SpiraColors.contentPrimary)
                summary().font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                    .lineLimit(3).truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
            }.fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(contentMuted ? 0.65 : 1)
            accessory().fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1).padding(.leading, 6)
        }.frame(minHeight: 44).padding(.vertical, 6)
            .accessibilityElement(children: .contain)
    }
}

/// Optional rich information supplied by a feature, independent of row controls.
struct SpiraSettingsInformation {
    fileprivate let content: AnyView

    init<Content: View>(@ViewBuilder content: () -> Content) {
        self.content = AnyView(content())
    }
}

/// Independent information action shared by settings rows and compact feature cards.
struct SpiraInformationButton: View {
    let title: LocalizedStringResource
    var systemImage: String = "exclamationmark.circle"
    var isWarning = false
    let information: SpiraSettingsInformation
    @State private var showsInformation = false

    var body: some View {
        Button { showsInformation.toggle() } label: {
            Label {
                Text(L10n.Common.moreInformation)
            } icon: {
                Image(systemName: systemImage).font(.body)
            }
            .labelStyle(.iconOnly)
            .foregroundStyle(isWarning ? SpiraColors.warningContent : SpiraColors.contentSecondary)
            .frame(minWidth: 24, minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(title))
        .help(L10n.Common.moreInformation)
        .popover(isPresented: $showsInformation, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(.headline)
                information.content
            }
            .font(.callout)
            .foregroundStyle(SpiraColors.contentPrimary)
            .padding(16)
            .frame(width: 340, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Reusable title for icon rows with an independent, keyboard-accessible info button.
struct SpiraSettingsRowTitle: View {
    let title: LocalizedStringResource
    var information: SpiraSettingsInformation? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(title).font(.body.weight(.medium))
                .foregroundStyle(SpiraColors.contentPrimary)
            if let information {
                SpiraInformationButton(title: title, information: information)
            }
        }
    }
}

struct SpiraSettingsRow<Accessory: View>: View {
    let title: LocalizedStringResource
    let subtitle: LocalizedStringResource?
    let systemImage: String
    let tone: SpiraSettingsIconTone
    private let accessory: Accessory
    private let information: SpiraSettingsInformation?

    init(_ title: LocalizedStringResource, subtitle: LocalizedStringResource? = nil,
         systemImage: String, tone: SpiraSettingsIconTone = .neutral,
         information: SpiraSettingsInformation? = nil,
         @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.tone = tone
        self.accessory = accessory()
        self.information = information
    }

    var body: some View {
        SpiraSettingsIconRow(systemImage: systemImage, tone: tone) {
            VStack(alignment: .leading, spacing: 4) {
                SpiraSettingsRowTitle(title: title, information: information)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                }
            }
        } accessory: { accessory }
    }
}

/// Shared icon/label/accessory geometry; interaction belongs to the composing row.
struct SpiraSettingsIconRow<Label: View, Accessory: View>: View {
    let systemImage: String
    var tone: SpiraSettingsIconTone = .neutral
    @ViewBuilder let label: () -> Label
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        SpiraSettingsContentRow(tone: tone) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .medium))
        } label: { label() } accessory: { accessory() }
    }
}

/// Authored Action icons and standard symbols share the same settings geometry.
struct SpiraSettingsContentRow<Icon: View, Label: View, Accessory: View>: View {
    var tone = SpiraSettingsIconTone.neutral
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder let label: () -> Label
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        HStack(spacing: SpiraSettingsRowMetrics.spacing) {
            SpiraSettingsIconTile(size: SpiraSettingsRowMetrics.iconSize, tone: tone) { icon() }
            label()
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            accessory()
        }
        .frame(minHeight: 36)
    }
}

struct SpiraSettingsActionRow<Accessory: View>: View {
    let action: SpiraAction
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        SpiraSettingsContentRow {
            SpiraSettingsIcon(action: action)
        } label: {
            SpiraNameText(action).font(.body.weight(.medium))
                .foregroundStyle(SpiraColors.contentPrimary)
        } accessory: { accessory() }
    }
}

/// Applies a choice directly; a selection mark replaces navigation affordances.
struct SpiraSettingsChoiceRow<Title: View, Subtitle: View>: View {
    let systemImage: String
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let title: () -> Title
    @ViewBuilder let subtitle: () -> Subtitle

    var body: some View {
        Button(action: action) {
            SpiraSettingsIconRow(systemImage: systemImage) {
                VStack(alignment: .leading, spacing: 4) {
                    title().font(.body.weight(.medium)).foregroundStyle(SpiraColors.contentPrimary)
                    subtitle().font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                }
            } accessory: {
                Image(systemName: "checkmark")
                    .font(.callout.weight(.semibold)).foregroundStyle(SpiraColors.accentContent)
                    .frame(width: 16).opacity(isSelected ? 1 : 0).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct SpiraSettingsToggleRow: View {
    let title: LocalizedStringResource
    var subtitle: LocalizedStringResource? = nil
    let systemImage: String
    var tone: SpiraSettingsIconTone = .neutral
    @Binding var isOn: Bool
    var information: SpiraSettingsInformation? = nil

    var body: some View {
        SpiraSettingsRow(title, subtitle: subtitle, systemImage: systemImage, tone: tone,
                         information: information) {
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch)
        }
    }
}

/// Controls with more width (sliders/pickers) align beneath the row's text.
struct SpiraSettingsControlRow<Accessory: View, Control: View>: View {
    private let row: SpiraSettingsRow<Accessory>
    private let control: Control

    init(_ title: LocalizedStringResource, subtitle: LocalizedStringResource? = nil,
         systemImage: String, tone: SpiraSettingsIconTone = .neutral,
         information: SpiraSettingsInformation? = nil,
         @ViewBuilder accessory: () -> Accessory, @ViewBuilder control: () -> Control) {
        row = SpiraSettingsRow(title, subtitle: subtitle, systemImage: systemImage, tone: tone,
                               information: information, accessory: accessory)
        self.control = control()
    }

    var body: some View {
        VStack(spacing: 0) {
            row
            control
                .padding(.leading, SpiraSettingsRowMetrics.textInset)
                .padding(.bottom, 8)
        }
    }
}

enum SpiraSettingsSectionStyle { case standard, navigation }

struct SpiraSettingsSection<Content: View>: View {
    @Environment(\.settingsSurfaceHierarchy) private var surfaces
    let title: LocalizedStringResource?
    let footer: LocalizedStringResource?
    let style: SpiraSettingsSectionStyle
    private let content: Content

    init(_ title: LocalizedStringResource? = nil, footer: LocalizedStringResource? = nil,
         style: SpiraSettingsSectionStyle = .standard, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.style = style
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading) {
            if let title {
                Text(title).font(.headline).foregroundStyle(SpiraColors.contentPrimary)
                    .padding(.horizontal)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack { content }
                .environment(\.spiraSettingsNavigationPlacement, .section)
                .padding(.horizontal, 16)
                .padding(.vertical, style == .navigation ? 8 : 16)
                .background(surfaces.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            if let footer {
                Text(footer).font(.caption).foregroundStyle(SpiraColors.contentSecondary)
                    .padding(.horizontal)
            }
        }
    }
}

#if DEBUG
#Preview("Settings Rows") {
    @Previewable @State var showsMenuBar = true
    @Previewable @State var showsDock = false
    SpiraSettingsSection(L10n.Settings.applicationBehavior) {
        SpiraSettingsToggleRow(title: L10n.Settings.showInMenuBar,
            systemImage: "menubar.rectangle", isOn: $showsMenuBar)
        SpiraSettingsToggleRow(title: L10n.Settings.showInDock,
            systemImage: "dock.rectangle", isOn: $showsDock)
        SpiraSettingsRow(L10n.Settings.inputMonitoring, systemImage: "hand.point.up.left", tone: .success) {
            Text(L10n.Settings.granted).foregroundStyle(SpiraColors.successContent)
        }
    }.padding(24).frame(width: 560).background(SpiraColors.canvas)
}
#endif

#if DEBUG
#Preview("Settings choices · Selected and available") {
    SpiraSettingsSection(style: .navigation) {
        VStack(spacing: 12) {
            SpiraSettingsChoiceRow(systemImage: "speaker.wave.2", isSelected: true, action: {}) {
                Text(L10n.Settings.categoryVolume)
            } subtitle: { Text(L10n.Settings.continuous) }
            SpiraSettingsChoiceRow(systemImage: "sun.max", isSelected: false, action: {}) {
                Text(L10n.Settings.categoryBrightness)
            } subtitle: { EmptyView() }
        }
    }.padding(16).frame(width: 360).background(SpiraColors.canvas)
}
#endif

#if DEBUG
#Preview("Content rows · Management and navigation") {
    @Previewable @State var visible = true
    VStack(spacing: 16) {
        SpiraSettingsSection {
            SpiraContentRow(icon: .systemSymbol("speaker.wave.2")) {
                Text(L10n.Settings.categoryVolume)
            } summary: { Text(L10n.Settings.continuous) } accessory: {
                Toggle(L10n.Settings.showInGestureSettings, isOn: $visible).labelsHidden()
            }
        }
        SpiraSettingsSection(style: .navigation) {
            SpiraSettingsNavigationRow(action: {}) {
                SpiraContentRow(icon: .systemSymbol("sun.max")) {
                    Text(L10n.Settings.categoryBrightness)
                } summary: { Text(L10n.Settings.continuous) } accessory: { EmptyView() }
            }
        }
    }.padding(20).frame(width: 360).background(SpiraColors.canvas)
}
#endif

#if DEBUG
#Preview("Slider rows · Compact") {
    @Previewable @State var neutral = 0.1
    @Previewable @State var blur = 8.0
    VStack(spacing: 16) {
        SpiraSettingsSection {
            SpiraSettingsControlRow(L10n.Settings.neutralDistance, systemImage: "shield") {
                Text(neutral, format: .percent.precision(.fractionLength(0...2)))
                    .monospacedDigit().foregroundStyle(SpiraColors.contentSecondary)
            } control: {
                SpiraSlider(title: L10n.Settings.neutralDistance, value: $neutral,
                                    bounds: GestureParameterRegistry.continuousNeutralRange, step: 0.01)
            }
            SpiraSettingsControlRow(L10n.Settings.backgroundBlur, subtitle: L10n.Settings.blurHelp,
                                   systemImage: "drop.halffull") {
                Text(L10n.Settings.blurPoints(Int(blur)))
                    .monospacedDigit().foregroundStyle(SpiraColors.contentSecondary)
            } control: {
                SpiraSlider(title: L10n.Settings.backgroundBlur, value: $blur,
                                    bounds: 0...AppPreference.maximumBackgroundBlur, step: 2)
            }
        }
        SpiraSettingsSection {
            SpiraSettingsControlRow(L10n.Settings.neutralDistance, systemImage: "shield") {
                Text(neutral, format: .percent).monospacedDigit()
            } control: {
                SpiraSlider(title: L10n.Settings.neutralDistance, value: $neutral,
                                    bounds: GestureParameterRegistry.continuousNeutralRange, step: 0.01)
            }.disabled(true)
        }
    }.padding(20).frame(width: 360).background(SpiraColors.canvas)
}
#endif

#if DEBUG
#Preview("Settings row information · Compact") {
    @Previewable @State var enabled = false
    SpiraSettingsSection(L10n.Settings.dragAssistance) {
        SpiraSettingsToggleRow(title: L10n.Settings.threeFingerDragRelease,
            systemImage: "hand.draw", isOn: $enabled,
            information: SpiraSettingsInformation {
                Text(L10n.Settings.threeFingerDragReleaseHelp)
                Text(L10n.Settings.threeFingerDragReleaseRequirements)
            })
    }.padding(20).frame(width: 360).background(SpiraColors.canvas)
}
#endif
