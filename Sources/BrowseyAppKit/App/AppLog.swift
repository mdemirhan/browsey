import AppKit
import BrowseyFileSystem

/// The app's log, from wherever a message shows people a plain sentence: the system's own text of the error goes here,
/// so nothing is lost for debugging.
@MainActor
enum AppLog {
    static func info(_ text: String) {
        (NSApplication.shared.delegate as? AppDelegate)?.logger?.info(.text("[browsey] \(text)"))
    }
}
