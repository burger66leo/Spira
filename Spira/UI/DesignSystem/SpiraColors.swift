import AppKit
import SwiftUI

/// Spira-owned semantic colors. Inspired by TriSphere's placement-based color vocabulary;
/// independently implemented here, with no dependency on its packages or theme identifiers.
/// Always pair colored fills/containers with their corresponding `on…` content role.
enum SpiraColors {
    // Ink blue unifies controls, selection and gesture feedback over quiet neutral surfaces.
    // Light groups rise through soft gray-white; dark groups rise through charcoal.
    static let canvas = adaptive(light: 0xE5E8E5, dark: 0x1E2427)
    static let surface = adaptive(light: 0xF4F6F3, dark: 0x2A3033)
    static let surfaceElevated = adaptive(light: 0xFAFBF8, dark: 0x353D40)
    static let detailSurface = adaptive(light: 0xEAEDEA, dark: 0x2A3033)
    static let detailNeutralTile = adaptive(light: 0xE5EAE6, dark: 0x414A4D)
    static let surfaceMuted = adaptive(light: 0xDFE4E0, dark: 0x232A2E)

    // Device stage and glass controls: semantic roles shared by SwiftUI and RealityKit.
    static let trackpadBackdrop = adaptive(light: 0xDFE4E0, dark: 0x2A3033)
    static let trackpadBandGlass = Color.black.opacity(0.42)
    static let trackpadBandGlassTop = Color(white: 0.30).opacity(0.32)
    static let trackpadBandGlassBottom = Color.black.opacity(0.52)
    static let trackpadBandHighlight = Color.white.opacity(0.72)
    static let trackpadEdgeControl = Color.black.opacity(0.18)
    // Selection stays pale ink blue over the fixed white device, keeping dark labels readable.
    static let trackpadSelected = adaptive(light: 0xA6C5D1, dark: 0xA6C5D1, lightAlpha: 0.82, darkAlpha: 0.88)
    static let onTrackpadControl = adaptive(light: 0x252E32, dark: 0x252E32)
    /// Device overlays use a fixed dark glass style over the white illustration.
    static let onTrackpadBand = adaptive(light: 0x596467, dark: 0xEFF3F2)
    static let onTrackpadTrigger = Color.white.opacity(0.94)
    static let trackpadRegion = Color.white.opacity(0.24)
    static let trackpadInactiveRegion = adaptive(light: 0xA1AAA9, dark: 0xB8C2C5, lightAlpha: 0.12, darkAlpha: 0.18)
    // Contacts sit on the same white illustration in both appearances, so keep the deeper ink tone.
    static let trackpadStage = trackpadTouch.opacity(0.5)
    static let trackpadTouch = adaptive(light: 0x365F72, dark: 0x365F72)
    static let trackpadTouchCore = adaptive(light: 0xEDF4F5, dark: 0xEDF4F5)
    static let trackpadRim = Color.white

    /// Resolve GPU material colors with the appearance supplied by the hosting view.
    static func resolved(_ color: Color, dark: Bool) -> NSColor {
        var resolved = NSColor(color)
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
            resolved = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(color)
        }
        return resolved
    }

    static let contentPrimary = adaptive(light: 0x252E32, dark: 0xEFF3F2)
    static let contentSecondary = adaptive(light: 0x596467, dark: 0xB8C2C5)
    static let contentTertiary = adaptive(light: 0x5B6568, dark: 0xAAB8BE)
    static let separator = adaptive(light: 0xCCD3CE, dark: 0x414C50)
    static let border = adaptive(light: 0xA1AAA9, dark: 0x899DA6)

    // Muted, slightly cyan ink blue uses deeper light-mode and brighter dark-mode roles.
    // Navigation and inactive structure use neutralContainer rather than a tinted wash.
    static let accentFill = adaptive(light: 0x365F72, dark: 0x8EB5C6)
    static let onAccentFill = adaptive(light: 0xFFFFFF, dark: 0x16272F)
    static let accentContent = adaptive(light: 0x31586B, dark: 0xA6C8D6)
    static let accentContainer = adaptive(light: 0xE5EDF0, dark: 0x2F424A)
    static let onAccentContainer = accentContent
    static let accentBorder = accentContent

    static let neutralFill = adaptive(light: 0x596467, dark: 0x596467)
    static let onNeutralFill = adaptive(light: 0xFFFFFF, dark: 0xFFFFFF)
    // Quiet icon containers use a light gray surface and a raised charcoal in dark mode.
    static let neutralContainer = adaptive(light: 0xDFE4E0, dark: 0x353D40)
    static let onNeutralContainer = adaptive(light: 0x596467, dark: 0xE0E8E9)

    static let successFill = adaptive(light: 0x6DD67F, dark: 0x6DD67F)
    static let onSuccessFill = adaptive(light: 0x12391C, dark: 0x12391C)
    static let successContent = adaptive(light: 0x236B3A, dark: 0x97DAB2)
    static let successContainer = adaptive(light: 0xE0F2E6, dark: 0x203B2C)
    static let onSuccessContainer = adaptive(light: 0x236B3A, dark: 0xB5E8C8)

    static let warningFill = adaptive(light: 0xFFB84D, dark: 0xFFB84D)
    static let onWarningFill = adaptive(light: 0x49300B, dark: 0x49300B)
    static let warningContent = adaptive(light: 0x815800, dark: 0xF4CF7D)
    static let warningContainer = adaptive(light: 0xFFF0D5, dark: 0x43351C)
    static let onWarningContainer = adaptive(light: 0x815800, dark: 0xF4CF7D)

    static let dangerFill = adaptive(light: 0xFF7070, dark: 0xFF7070)
    static let onDangerFill = adaptive(light: 0x491313, dark: 0x491313)
    static let dangerContent = adaptive(light: 0xA12D39, dark: 0xFFA0A8)
    static let dangerContainer = adaptive(light: 0xFCE5E8, dark: 0x44262E)
    static let onDangerContainer = adaptive(light: 0xA12D39, dark: 0xFFC0C6)

    static let scrim = Color.black.opacity(0.55)
    static let shadow = Color.black.opacity(0.08)

    /// Dynamic NSColor resolves using the local view appearance, including hosted SwiftUI sheets.
    /// Do not resolve through NSApp.effectiveAppearance; it may differ from the view's appearance.
    private static func adaptive(light: UInt32, dark: UInt32, lightAlpha: Double = 1, darkAlpha: Double = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: Double((hex >> 16) & 0xFF) / 255,
                           green: Double((hex >> 8) & 0xFF) / 255,
                           blue: Double(hex & 0xFF) / 255, alpha: isDark ? darkAlpha : lightAlpha)
        })
    }
}

#if DEBUG
/// Technical token labels are verbatim: this gallery is development-only.
struct SpiraColorPalettePreview: View {
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            SpiraColorPalettePanel(title: "Light").environment(\.colorScheme, .light)
            SpiraColorPalettePanel(title: "Dark").environment(\.colorScheme, .dark)
        }
    }
}

private struct SpiraColorPalettePanel: View {
    let title: String
    @State private var enabled = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "Spira · " + title).font(.title2.bold())
                    Text(verbatim: "Soft neutrals · Ink blue accent")
                        .font(.subheadline).foregroundStyle(SpiraColors.contentSecondary)
                }
                Spacer()
                Image(systemName: "hand.draw.fill")
                    .font(.title2)
                    .foregroundStyle(SpiraColors.onAccentFill)
                    .frame(width: 52, height: 52)
                    .background(SpiraColors.accentFill,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: "contentPrimary").font(.headline)
                Text(verbatim: "contentSecondary").foregroundStyle(SpiraColors.contentSecondary)
                Text(verbatim: "contentTertiary").foregroundStyle(SpiraColors.contentTertiary)
                Rectangle().fill(SpiraColors.separator).frame(height: 1)
                HStack {
                    Image(systemName: "cursorarrow.motionlines")
                    Text(verbatim: "accentContent").font(.body.weight(.medium))
                    Spacer()
                    Toggle(isOn: $enabled) { Text(verbatim: "Toggle") }
                        .labelsHidden().toggleStyle(.switch).tint(SpiraColors.accentFill)
                }.foregroundStyle(SpiraColors.accentContent)
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                    Text(verbatim: "accentContainer + onAccentContainer")
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(SpiraColors.onAccentContainer)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(SpiraColors.accentContainer, in: RoundedRectangle(cornerRadius: 10))
            }
            .padding(16).background(SpiraColors.surface, in: RoundedRectangle(cornerRadius: 16))

            HStack(spacing: 8) {
                swatch("surfaceElevated", fill: SpiraColors.surfaceElevated, content: SpiraColors.contentPrimary)
                swatch("surfaceMuted", fill: SpiraColors.surfaceMuted, content: SpiraColors.contentSecondary)
            }
            swatch("accentFill + onAccentFill", fill: SpiraColors.accentFill, content: SpiraColors.onAccentFill)
            swatch("neutralFill + onNeutralFill", fill: SpiraColors.neutralFill, content: SpiraColors.onNeutralFill)
            swatch("neutralContainer + onNeutralContainer", fill: SpiraColors.neutralContainer, content: SpiraColors.onNeutralContainer)
            status("success", fill: SpiraColors.successFill, onFill: SpiraColors.onSuccessFill,
                   container: SpiraColors.successContainer, onContainer: SpiraColors.onSuccessContainer,
                   content: SpiraColors.successContent)
            status("warning", fill: SpiraColors.warningFill, onFill: SpiraColors.onWarningFill,
                   container: SpiraColors.warningContainer, onContainer: SpiraColors.onWarningContainer,
                   content: SpiraColors.warningContent)
            status("danger", fill: SpiraColors.dangerFill, onFill: SpiraColors.onDangerFill,
                   container: SpiraColors.dangerContainer, onContainer: SpiraColors.onDangerContainer,
                   content: SpiraColors.dangerContent)
            HStack {
                Circle().fill(SpiraColors.trackpadTouch)
                    .overlay { Circle().fill(SpiraColors.trackpadTouchCore).padding(8) }
                    .frame(width: 40, height: 40)
                Text(verbatim: "trackpadTouch + trackpadTouchCore").font(.caption)
                    .foregroundStyle(SpiraColors.contentPrimary)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(SpiraColors.trackpadBackdrop, in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(24).frame(width: 440)
        .foregroundStyle(SpiraColors.contentPrimary).background(SpiraColors.canvas)
    }

    private func swatch(_ label: String, fill: Color, content: Color) -> some View {
        Text(verbatim: label).font(.caption.weight(.medium))
            .foregroundStyle(content).padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: 10))
    }

    private func status(_ label: String, fill: Color, onFill: Color,
                        container: Color, onContainer: Color, content: Color) -> some View {
        HStack(spacing: 8) {
            swatch(label + "Fill", fill: fill, content: onFill)
            swatch(label + "Container", fill: container, content: onContainer)
            Text(verbatim: label + "Content").font(.caption).foregroundStyle(content)
        }
    }
}

#Preview("Spira Colors · Light & Dark") {
    SpiraColorPalettePreview()
}

#Preview("Spira Colors · Light") {
    SpiraColorPalettePanel(title: "Light").environment(\.colorScheme, .light)
}

#Preview("Spira Colors · Dark") {
    SpiraColorPalettePanel(title: "Dark").environment(\.colorScheme, .dark)
}
#endif

/// Placement roles: the inspector uses the raised hierarchy; other settings retain standard surfaces.
/// Foreground, accent, glass and device material roles remain independent.
enum SpiraSettingsSurfaceHierarchy {
    case standard, raisedDetail

    var background: Color { self == .standard ? SpiraColors.canvas : SpiraColors.detailSurface }
    var card: Color { self == .standard ? SpiraColors.surface : SpiraColors.surfaceElevated }
    var neutralTile: Color { self == .standard ? SpiraColors.neutralContainer : SpiraColors.detailNeutralTile }
}

private struct SpiraSettingsSurfaceHierarchyKey: EnvironmentKey {
    static let defaultValue = SpiraSettingsSurfaceHierarchy.standard
}
extension EnvironmentValues {
    var settingsSurfaceHierarchy: SpiraSettingsSurfaceHierarchy {
        get { self[SpiraSettingsSurfaceHierarchyKey.self] }
        set { self[SpiraSettingsSurfaceHierarchyKey.self] = newValue }
    }
}
