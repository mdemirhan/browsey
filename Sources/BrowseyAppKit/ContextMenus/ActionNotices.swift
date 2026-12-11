import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// Where the notices and questions about an action are shown: in the window (`InWindowNoticePresenter`); a test puts
/// a stand-in of its own that records them.
@MainActor
protocol ActionNoticePresenting: AnyObject {
    /// A notice with one button.
    func show(title: String, message: String, in window: NSWindow?)
    /// Finder's question before every file of a kind changes app; true to go ahead.
    func confirmAlwaysOpenWith(appName: String, kindName: String?, in window: NSWindow?) async -> Bool
    /// A question: true when its action was chosen.
    func confirm(_ question: WriteQuestion, in window: NSWindow?) async -> Bool
}

enum ActionNoticeText {
    static func openItemLimit(_ action: String, selected: Int, limit: Int) -> String {
        let verb = action == "Open" ? "opens" : "edits"
        return
            "Browsey \(verb) up to \(FormatLocale.count(limit)) item\(limit == 1 ? "" : "s") at a time, and \(FormatLocale.count(selected)) are selected. Select fewer, or raise “Open or edit at most” in Settings → Files."
    }

    static func alwaysOpenWithTitle(appName: String) -> String {
        "Are you sure you want to change all similar documents to open with the application “\(appName)”?"
    }

    static func alwaysOpenWithMessage(kindName: String?) -> String {
        if let kindName, !kindName.isEmpty {
            return
                "This change will apply to every “\(kindName)” file, opened from Browsey, Finder or any other app."
        }
        return "This change will apply to every file of this kind, opened from Browsey, Finder or any other app."
    }

    static func openFailureTitle(_ appName: String) -> String { "Couldn’t Open in \(appName)" }

    static func openFailureMessage(paths: [String], appName: String, detail: String) -> String {
        "Browsey couldn’t open \(named(paths)) in \(appName). \(detail)"
    }

    /// “report.pdf”, or “these 3 items” where there are several: the alert's title names no item.
    private static func named(_ paths: [String]) -> String {
        paths.count == 1 ? "“\(NodePath.basename(paths[0]))”" : "these \(FormatLocale.count(paths.count)) items"
    }

    static let terminalFailureTitle = "Couldn’t Open Terminal"
    static let terminalFailureMessage =
        "Browsey couldn’t open the terminal app in this folder. Choose another app for Terminal in Settings → Files."
    static let finderFailureTitle = "Couldn’t Show in Finder"

    static func finderFailureMessage(paths: [String], detail: String?) -> String {
        "Finder couldn’t show \(named(paths)). \(detail ?? "Finder didn’t answer.")"
    }

    /// After an open in macOS: an item macOS didn't open is only logged, whichever control asked.
    @MainActor static func logOpenFailure(_ result: OperationResult) {
        guard !result.ok else { return }
        (NSApplication.shared.delegate as? AppDelegate)?.logger?
            .error(.text("open in macOS failed: \(result.error ?? "The item didn’t open.")"))
    }
}
