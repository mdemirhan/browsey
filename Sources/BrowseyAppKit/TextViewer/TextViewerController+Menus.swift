// The right-click menu of the file a pane shows
import AppKit
import BrowseyFoundation
import WebKit

/// The items over what the file shown has selected, or text being edited, above the file's menu: Copy Selected Text
/// (text, a page, a PDF, a document, Live Text), Copy Selected Rows (a table's or a tree's) or Copy Selected Area
/// alone, named apart from the file's Copy File, Copy Path and Copy Text below it (the owner, 2026-12-08), for the
/// view that has it to copy; Cut, Copy, Paste and Select All while editing text, without the system's Look Up,
/// Translate, Font, Share or Services.
@MainActor
enum SelectionMenu {
    static let copyText = "Copy Selected Text"
    static let copyRows = "Copy Selected Rows"
    static let copyArea = "Copy Selected Area"

    /// `title` alone, sending Copy to `view`.
    static func copy(_ title: String = copyText, for view: NSView) -> NSMenu {
        let menu = NSMenu()
        menu.allowsContextMenuPlugIns = false
        let copy = NSMenuItem(title: title, action: #selector(NSText.copy(_:)), keyEquivalent: "")
        copy.target = view
        menu.addItem(copy)
        return menu
    }

    /// Cut, Copy, Paste and Select All, sent to `view`, for text being edited.
    static func edit(for view: NSView) -> NSMenu {
        let menu = NSMenu()
        menu.allowsContextMenuPlugIns = false
        let items: [(String, Selector)] = [
            ("Cut", #selector(NSText.cut(_:))),
            ("Copy", #selector(NSText.copy(_:))),
            ("Paste", #selector(NSText.paste(_:))),
            ("Select All", #selector(NSResponder.selectAll(_:))),
        ]
        for (title, action) in items {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = view
            menu.addItem(item)
        }
        return menu
    }
}

extension TextViewerController {
    /// A right-click on what the viewer shows: the window's items for the file (`fileMenu`), after `own`, the items of
    /// the view clicked: the text's editing items, a PDF's for its selection. `point`, in the window, says which
    /// picture Compare's is for, the candidate on the right or the select; with several shown, the item clicked, which
    /// leads first. The window's items act on the selection, as a list's right-click on a selected item. With no item
    /// shown (nothing selected, a folder with nothing in it, the strip hidden or not), the folder's menu, as a list's
    /// empty part gives it; with a file that went (its edits kept on screen), `own` alone.
    func fileContextMenu(adding own: NSMenu? = nil, at point: NSPoint? = nil) -> NSMenu? {
        guard let path else { return own ?? onBackgroundMenu() }
        guard gone == nil else { return own }
        if showsSeveral {
            // The turns over a picture's place only: a document's or a folder's has none to turn.
            func turns(_ item: String) -> NSMenu? {
                let isPicture = pictures.severalPictures.contains { $0.path.map { samePath($0, item) } ?? false }
                return isPicture ? turnItems(adding: own) : own
            }
            if let point, let clicked = pictures.path(atWindowPoint: point), !samePath(clicked, path) {
                onSeveralLead(clicked)
                return fileMenu(clicked, turns(clicked))
            }
            return fileMenu(path, turns(path))
        }
        let file = pictureFile(at: point) ?? path
        return fileMenu(file, turnItems(adding: compareItems(for: file, adding: own)))
    }

    /// Over a picture, the turns, R and ⇧R, with their keys: the list's menu under them has none.
    private func turnItems(adding own: NSMenu?) -> NSMenu? {
        guard showsPicture else { return own }
        let menu = own ?? NSMenu()
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        for command in [ShortcutCommandID.viewerRotateLeft, .viewerRotateRight] {
            menu.addItem(commandItem(command))
        }
        return menu
    }

    /// A picture tool's item, with its key: a right-click menu takes keys only while it is open, so the item can have
    /// the key itself.
    private func commandItem(_ command: ShortcutCommandID) -> NSMenuItem {
        let item = ClosureMenuItem(title: ShortcutCommands.definition(command).label) { [weak self] in
            self?.runPictureCommand(command)
        }
        if let key = keyLabel(command), let equivalent = MenuKeyEquivalent.fromLabel(key) {
            item.keyEquivalent = equivalent.key
            item.keyEquivalentModifierMask = equivalent.modifiers
        }
        // Dimmed where it wouldn't act (Make Select with no picture after the candidate), whether or not the menu
        // enables its items itself.
        item.available = { [weak self] in self?.pictureCommandApplies(command) ?? false }
        item.isEnabled = pictureCommandApplies(command)
        return item
    }

    /// In Compare, a right-click's own items gain Compare's moves: Make Select on the candidate, and Swap on either
    /// picture, with their keys, above the file's.
    private func compareItems(for file: String, adding own: NSMenu?) -> NSMenu? {
        guard isComparing, let candidate = comparePath else { return own }
        let menu = own ?? NSMenu()
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        var commands: [ShortcutCommandID] = [.viewerSwapCompare]
        if samePath(file, candidate) { commands.insert(.viewerMakeSelect, at: 0) }
        for command in commands { menu.addItem(commandItem(command)) }
        return menu
    }

    /// HTML's Preview, Quick Look's preview and the player make menus of their own: a right-click there, on `view`, has
    /// the file's in their place, under Copy Selected Text where text is selected there, as over text. Nil for a
    /// right-click anywhere else. A web page can say what it has selected only when asked, as it answers in a process
    /// of its own: its menu is `pageMenu(_:selected:)`, once it has answered (`askPageSelection`).
    func fileMenuInPlaceOfTheirs(at view: NSView) -> NSMenu? {
        guard makesItsOwnMenu(at: view) else { return nil }
        if let text = quickLook.textView, view.isDescendant(of: text), text.selectedRange().length > 0 {
            return fileContextMenu(adding: SelectionMenu.copy(for: text))
        }
        return fileContextMenu()
    }

    /// The menu in place of a web page's own, `page`, having said whether it has text `selected`: nil (it couldn't
    /// say, a frame without the app's script) has Copy Selected Text too, which copies what the page has.
    func pageMenu(_ page: WKWebView, selected: Bool?) -> NSMenu? {
        fileContextMenu(adding: selected == false ? nil : SelectionMenu.copy(for: page))
    }

    /// Whether `view` is in HTML's or SVG's Preview, Quick Look's preview or the player, which make menus of their own.
    func makesItsOwnMenu(at view: NSView) -> Bool {
        ([richPreviewIfMade?.webIfMade, quickLook, mediaViewIfMade] as [NSView?]).contains { part in
            part.map { !$0.isHiddenOrHasHiddenAncestor && view.isDescendant(of: $0) } == true
        }
    }

    /// Compare's candidate, for a point of the window over its picture.
    private func pictureFile(at point: NSPoint?) -> String? {
        guard let point, let candidate = comparePath else { return nil }
        let panel = pictures.candidate.panel
        return panel.bounds.contains(panel.convert(point, from: nil)) ? candidate : nil
    }
}
