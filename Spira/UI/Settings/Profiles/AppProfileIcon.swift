import SwiftUI

struct AppProfileIcon: View {
    let profile: AppProfile
    var size: CGFloat = 18
    @Environment(\.settingsAppIcons) private var icons

    var body: some View {
        Group {
            if profile.isDefault {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: size)).frame(width: size, height: size)
            } else if let id = profile.bundleIdentifier, let icon = icons.resolve(id) {
                icon.resizable().renderingMode(.original).interpolation(.high)
                    .scaledToFit().frame(width: size, height: size)
            } else {
                Image(systemName: "app")
                    .font(.system(size: size)).frame(width: size, height: size)
            }
        }
    }
}
