import AppKit

/// The status menu provides the app’s primary commands.
@MainActor enum SpiraStatusMenu {
    static func populate(_ menu: NSMenu, target: AnyObject, open: Selector,
                         about: Selector, quit: Selector) {
        menu.removeAllItems(); menu.autoenablesItems = false
        func add(_ title: LocalizedStringResource, action: Selector, key: String = "") {
            let item = NSMenuItem(title: String(localized: title), action: action, keyEquivalent: key)
            item.target = target; menu.addItem(item)
        }
        add(L10n.System.openSpira, action: open, key: ",")
        add(L10n.System.aboutSpira, action: about)
        menu.addItem(.separator())
        add(L10n.Settings.quitSpira, action: quit, key: "q")
    }
}
