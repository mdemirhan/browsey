// What a test does to a window most often, through one place, so the window's insides can move under it
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

/// A test's hands on one tab: choosing a pane, selecting, running a command, a key, going to a folder, reading what
/// the list shows and waiting for the window to settle. A test written against it changes in one place, here, when
/// the controllers under it are split, where one that reaches into them changes wherever it reaches.
///
/// Older tests reach in directly (`tab.content.entries`, `tab.content.select(paths:)`); a test touched for another
/// reason may move to it, and a new one starts with it.
@MainActor
struct WindowDriver {
    let tab: MainWindowController

    /// Which pane of the window.
    enum Side {
        case active
        /// The one beside the active pane; none with one pane.
        case other
        case left
        case right
    }

    /// The pane on `side`; nil for `.other` or `.right` with one pane.
    func pane(_ side: Side = .active) -> PaneDriver? {
        let pane: BrowserPane? =
            switch side {
            case .active: tab.activePane
            case .other: tab.otherPane
            case .left: tab.panes.first
            case .right: tab.panes.count > 1 ? tab.panes.last : nil
            }
        return pane.map(PaneDriver.init)
    }

    private var active: PaneDriver { PaneDriver(pane: tab.activePane) }

    // MARK: The active pane

    // What the active pane shows and has selected, as `PaneDriver` reads them; `entries` in the list's order.
    var folder: String { active.folder }
    var entries: [DirectoryEntry] { active.entries }
    var names: [String] { active.names }
    var selectedPaths: [String] { active.selectedPaths }
    var selectedNames: [String] { active.selectedNames }
    /// Nil unless the active pane shows the Viewer view.
    var viewer: ViewerController? { active.viewer }

    func select(paths: [String]) { active.select(paths: paths) }
    /// Selects the items of the active pane's folder named `names`.
    func select(_ names: [String]) { active.select(names) }
    func focusList() { active.focusList() }
    /// The active pane goes to `path`, as a command sends it, and waits until it has taken it or given up: its list's
    /// reads may still run (`settled`).
    @discardableResult
    func open(_ path: String) async -> Bool { await active.open(path) }

    // MARK: The window

    /// Runs `command` as the menus and keys do, if the window would run it now: false when it wouldn't, as a dimmed
    /// menu item.
    @discardableResult
    func run(_ command: AppCommand) -> Bool {
        guard tab.canPerform(command) else { return false }
        tab.perform(command)
        return true
    }

    /// Whether the window would run `command` now.
    func canRun(_ command: AppCommand) -> Bool { tab.canPerform(command) }

    /// A key down, as macOS hands it to the window: offered as a key equivalent first (the window's own ⌘ keys, the
    /// menus'), then to what has the keyboard. `unmodified` is the key's characters without its modifiers, where they
    /// differ (⇧ and a letter).
    func press(
        _ keyCode: UInt16, _ characters: String = "", _ modifiers: NSEvent.ModifierFlags = [],
        unmodified: String? = nil
    ) {
        guard let window = tab.window,
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: unmodified ?? characters, isARepeat: false, keyCode: keyCode)
        else { return }
        if !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
    }

    func settled(sourceLocation: SourceLocation = #_sourceLocation) async {
        await tab.settled(sourceLocation: sourceLocation)
    }

    func until(sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async -> Bool {
        await waitUntil(sourceLocation: sourceLocation, condition)
    }
}

/// A test's hands on one pane of a window.
@MainActor
struct PaneDriver {
    let pane: BrowserPane

    var folder: String { pane.shownFolderPath?.string ?? "" }
    var entries: [DirectoryEntry] { pane.content.entries }
    var names: [String] { entries.map(\.name) }
    var selectedPaths: [String] { pane.content.selection.paths.map(\.string) }
    var selectedNames: [String] { selectedPaths.map(NodePath.basename) }
    var viewer: ViewerController? { pane.viewer }

    func select(paths: [String]) { pane.content.select(paths: paths.map(DiskPath.init)) }

    /// Selects the items of the pane's folder named `names`, by the paths the list has for them.
    func select(_ names: [String]) {
        let byName = Dictionary(entries.map { ($0.name, $0.path.string) }, uniquingKeysWith: { first, _ in first })
        select(paths: names.compactMap { byName[$0] })
    }

    func focusList() { pane.content.focusList() }

    /// Goes to `path`, as a command sends it, and waits until the pane has taken it or given up: its list's reads may
    /// still run.
    @discardableResult
    func open(_ path: String) async -> Bool {
        let went = await pane.navigate(to: DiskPath(path), cause: .command)
        var settled = false
        pane.whenNavigationSettles { settled = true }
        _ = await waitUntil { settled }
        return went
    }
}

extension MainWindowController {
    /// A test's hands on this tab (`WindowDriver`).
    var driver: WindowDriver { WindowDriver(tab: self) }
}
