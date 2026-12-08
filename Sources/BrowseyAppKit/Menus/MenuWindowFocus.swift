import AppKit

extension NSWindow {
    /// The window of an open menu (`NSPopupMenuWindow`, at the menus' level, a submenu's at or above it). On macOS 27
    /// it is the key window while the menu is open, though the keyboard is still the window's the menu was opened from.
    /// No window of the app's own sits that high.
    var isMenuWindow: Bool { level >= .popUpMenu }
}

/// Which window has the keyboard, for the menu bar and what its commands act on: the key window, or while a menu is
/// open (its own window is then the key one) the window that had the keyboard before it opened. Read as the key window,
/// an open menu dimmed the explorer's commands in itself, as though another window (Settings) had the keyboard.
///
/// Every read of the window with the keyboard goes through here; `scripts/lib/key-window-reads.sh` fails a run on a
/// read of the key window anywhere else in `Sources/` that its allow-list doesn't give a reason for.
@MainActor
enum KeyboardFocus {
    /// The key and main windows as AppKit reports them.
    static let appKitWindows: () -> (key: NSWindow?, main: NSWindow?) = { (NSApp.keyWindow, NSApp.mainWindow) }
    /// Where they are read from; a test gives its own, as a test process can't be the active app with a key window.
    static var windows = appKitWindows
    /// The last window that became key and isn't a menu's: the one a menu open now was opened from.
    private(set) static weak var lastKey: NSWindow?
    private static var observer: (any NSObjectProtocol)?

    /// Starts following which window becomes key, once, as the menu bar is set up.
    static func follow() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { notification in
            let window = notification.object as? NSWindow
            MainActor.assumeIsolated { remember(window) }
        }
    }

    /// A window became key; a menu's is passed over.
    static func remember(_ window: NSWindow?) {
        guard let window, !window.isMenuWindow else { return }
        lastKey = window
    }

    /// The window with the keyboard now.
    static var window: NSWindow? {
        let (key, main) = windows()
        return window(key: key, lastKey: lastKey, main: main)
    }

    /// The key window, unless it is a menu's: then the last other window that was key while it is still on screen (a
    /// panel such as Quick Look's or the Info panel's own window, which can't be the main window), else the main one.
    /// One minimized into the app's icon is still visible to AppKit, but isn't on screen: a command must not act unseen
    /// on its selection.
    static func window(key: NSWindow?, lastKey: NSWindow?, main: NSWindow?) -> NSWindow? {
        guard let key, key.isMenuWindow else { return key }
        if let lastKey, lastKey.isVisible, !lastKey.isMiniaturized, !lastKey.isMenuWindow { return lastKey }
        return main
    }
}

extension NSApplication {
    /// The window that has the keyboard (`KeyboardFocus`).
    var windowWithKeyboard: NSWindow? { KeyboardFocus.window }
}
