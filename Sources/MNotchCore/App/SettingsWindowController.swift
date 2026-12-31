import AppKit
import SwiftUI

/// The full settings window, opened from the island gear card or the menu bar. Its content exists only while the window is
/// open: a closed window keeps running its animations, and the character previews used more CPU than the island.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let makeContent: () -> NSView

    init(preferences: Preferences, status: AppStatus, store: SessionStore, model: IslandModel, coordinator: AppCoordinator) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 640),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "m_notch Settings"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        makeContent = { [weak coordinator, window] in
            NSHostingView(rootView: SettingsWindowView(
                preferences: preferences, status: status, store: store, model: model,
                setLaunchAtLogin: { [weak coordinator] enabled in coordinator?.setLaunchAtLogin(enabled) },
                setDark: { [weak window] isDark in window?.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua) }))
        }
        super.init()
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("settings")
    }

    func show() {
        if !window.isVisible && !window.isMiniaturized { window.contentView = makeContent() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { window.contentView = nil }
}
