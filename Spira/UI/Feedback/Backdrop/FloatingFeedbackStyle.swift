import SwiftUI

/// Fixed dark HUD palette, independent of the app and desktop appearance.
enum FloatingFeedbackStyle {
    static func iconStyle(_ state: IconVisualState) -> IconVisualStyle {
        let foreground: Color
        switch state {
        case .normal: foreground = primary
        case .selected: foreground = accent
        case .waiting, .disabled: foreground = secondary
        case .error: foreground = Color(nsColor: SpiraColors.resolved(SpiraColors.dangerContent, dark: true))
        }
        return .init(foreground: foreground, background: controlTint, glyphOpacity: state == .waiting || state == .disabled ? 0.45 : 1)
    }
    static let colorScheme: ColorScheme = .dark
    static let primary = Color.white.opacity(0.94)
    static let secondary = Color.white.opacity(0.68)
    // Glass remains dark over any desktop; its ink blue comes from the shared dark accent.
    static let accent = Color(nsColor: SpiraColors.resolved(SpiraColors.accentContent, dark: true))
    static let pullReady = accent
    static let pullWaiting = Color(red: 0.38, green: 0.40, blue: 0.43)
    static let charcoal = Color(nsColor: SpiraColors.resolved(SpiraColors.canvas, dark: true))
    static let controlTint = charcoal.opacity(0.35)
    static let progress = accent.opacity(0.14)
    static let border = Color.white.opacity(0.10)
    static let shadow = Color.black.opacity(0.20)

    static let borderGradient = LinearGradient(
        colors: [border, Color.white.opacity(0.04), Color.white.opacity(0.06), border],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension View {
    /// Frame the foreground first, then give native glass that actual geometry.
    func feedbackGlass<S: InsettableShape>(in shape: S) -> some View {
        glassEffect(.clear.tint(FloatingFeedbackStyle.controlTint), in: shape)
            .overlay(shape.strokeBorder(FloatingFeedbackStyle.borderGradient, lineWidth: 1))
    }
}
