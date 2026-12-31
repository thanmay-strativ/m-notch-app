import AppKit

public enum MNotchApp {
    @MainActor private static var coordinator: AppCoordinator?

    @MainActor
    public static func run() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let coordinator = AppCoordinator()
        Self.coordinator = coordinator
        application.delegate = coordinator
        application.mainMenu = shortcutsMenu()
        application.run()
    }

    /// Never seen, because the app has no menu bar of its own. macOS looks up ⌘C, ⌘V, ⌘W and the like in this menu, so
    /// without it they do nothing in the settings window and in text fields.
    @MainActor
    static func shortcutsMenu() -> NSMenu {
        func submenu(_ title: String, _ items: [(title: String, action: Selector, key: String)]) -> NSMenuItem {
            let menu = NSMenu(title: title)
            for item in items { menu.addItem(withTitle: item.title, action: item.action, keyEquivalent: item.key) }
            let holder = NSMenuItem()
            holder.submenu = menu
            return holder
        }
        let menu = NSMenu()
        menu.addItem(submenu("m_notch", [("Quit m_notch", #selector(NSApplication.terminate(_:)), "q")]))
        menu.addItem(submenu("Edit", [
            ("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"), ("Cut", #selector(NSText.cut(_:)), "x"),
            ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a"),
        ]))
        menu.addItem(submenu("Window", [("Close", #selector(NSWindow.performClose(_:)), "w"), ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")]))
        return menu
    }
}
