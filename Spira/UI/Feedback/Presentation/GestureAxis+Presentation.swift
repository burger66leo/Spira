import Foundation

extension GestureAxis {
    func directionTitle(_ direction: GestureDirection) -> LocalizedStringResource {
        switch (self, direction) {
        case (.horizontal, .negative): L10n.Settings.leftDirection
        case (.horizontal, .positive): L10n.Settings.rightDirection
        case (.vertical, .negative): L10n.Settings.downDirection
        case (.vertical, .positive): L10n.Settings.upDirection
        }
    }
    func directionIcon(_ direction: GestureDirection) -> String {
        switch (self, direction) {
        case (.horizontal, .negative): "arrow.left"
        case (.horizontal, .positive): "arrow.right"
        case (.vertical, .negative): "arrow.down"
        case (.vertical, .positive): "arrow.up"
        }
    }
}
