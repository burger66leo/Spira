import Foundation

/// Geometry only: symmetric expansion changes the backdrop, not the foreground.
struct FeedbackBackdropGeometry: Equatable {
    var offsetX = 0.0
    var offsetY = 0.0
    var horizontalExpansion = 10.0
    var verticalExpansion = 10.0
    var cornerRadius = 50.0
    var feather = 150.0
}

/// Shared presentation configuration. Persistence belongs to hosts.
struct FeedbackBackdropStyle: Equatable {
    var radius = AppPreference.backgroundBlur.defaultNumber
    var geometry = FeedbackBackdropGeometry()
    var strength = 1.0
    var shade = 0.0
    static let standard = Self()
    /// Accepted Dial geometry is independent of the Track preset.
    static let dial = Self(radius: 8, geometry: .init(offsetX: 8, offsetY: -8, horizontalExpansion: 10, verticalExpansion: 10,
                                                   cornerRadius: 120, feather: 150), strength: 1, shade: 0)
}
