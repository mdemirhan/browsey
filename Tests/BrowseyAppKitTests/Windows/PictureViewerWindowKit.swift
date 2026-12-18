// What the picture viewer's window suites share: the folder's real paths, a tab on files written for the test,
// the viewer opened on one, keys pressed in it, and the colour or menu it shows
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import BrowseyAppKit

/// The helpers of the picture viewer's window suites, each suite one of these.
@MainActor
protocol PictureViewerWindowKit {}

extension PictureViewerWindowKit {
    func real(_ harness: ExplorerHarness, _ name: String) -> String {
        let path = harness.folder.path + "/" + name
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// A tab on the harness's folder, its files written by `write` and read.
    func tab(_ harness: ExplorerHarness, last: String, _ write: () throws -> Void) async throws
        -> MainWindowController
    {
        try write()
        let tab = try await harness.open()
        tab.perform(.refreshOrApplySearchSort)
        #expect(await waitUntil { tab.activePane.content.listedEntry(at: DiskPath(real(harness, last))) != nil })
        return tab
    }

    func open(_ path: String, in tab: MainWindowController) throws -> ViewerController {
        tab.activePane.content.select(paths: [DiskPath(path)])
        tab.perform(.viewFile)
        return try #require(tab.activePane.viewer)
    }

    /// Sends a key as it is pressed, to the window, as the system would.
    func press(
        _ characters: String, _ keyCode: UInt16, _ flags: NSEvent.ModifierFlags = [], in tab: MainWindowController
    ) throws {
        let window = try #require(tab.window)
        let ignoring = flags.contains(.shift) ? characters.uppercased() : characters
        // A key pressed and let go at once: a tap, not a key held.
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(
                NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: flags, timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: characters,
                    charactersIgnoringModifiers: ignoring, isARepeat: false, keyCode: keyCode))
        }
        // As NSApplication gives a key: offered to the window's views as a key equivalent first (the viewer takes
        // Next Item's there), then sent to the window if none took it.
        let down = try event(.keyDown)
        if !window.performKeyEquivalent(with: down) { window.sendEvent(down) }
        tab.viewerKeyUp(try event(.keyUp))
    }

    func arrow(right: Bool, _ flags: NSEvent.ModifierFlags = [], in tab: MainWindowController) throws {
        let key = String(UnicodeScalar(UInt16(right ? NSRightArrowFunctionKey : NSLeftArrowFunctionKey))!)
        try press(key, right ? 124 : 123, flags.union([.function, .numericPad]), in: tab)
    }

    /// The color at the middle of the picture a panel draws.
    func shownColor(_ slot: PictureSlot) -> TestPictures.Color? {
        slot.drawn.flatMap { TestPictures.middleColor(of: $0.image) }
    }

    func isGreen(_ color: TestPictures.Color?) -> Bool {
        color.map { $0.green > 0.4 && $0.green > $0.red + 0.2 } ?? false
    }

    func isRed(_ color: TestPictures.Color?) -> Bool {
        color.map { $0.red > 0.6 && $0.red > $0.green + 0.3 } ?? false
    }

    /// The bar's menu `id` names: the Picture menu (`textViewer.pictureMenu`) or ⋯ (`textViewer.menu`); nil for the
    /// Picture menu while no picture shows.
    /// As it opens: brought up to date by its delegate, as AppKit asks before showing it.
    func barMenu(_ id: String, in viewer: ViewerController) -> NSMenu? {
        let menu = (identified(id, in: viewer.view).first as? NSPopUpButton).flatMap { $0.isHidden ? nil : $0.menu }
        if let menu { menu.delegate?.menuNeedsUpdate?(menu) }
        return menu
    }

    /// The item called `title` of the bar's menus, the Picture menu's first, then ⋯'s.
    func menuItem(_ title: String, in viewer: ViewerController) -> NSMenuItem? {
        ["textViewer.pictureMenu", "textViewer.menu"].compactMap { barMenu($0, in: viewer) }.flatMap(\.items)
            .first { $0.title == title || $0.attributedTitle?.string.hasPrefix(title) == true }
    }

    /// Where a share of the picture `image` shows, fitted, in the window.
    func onPicture(_ image: ViewerImageView, x: CGFloat, y: CGFloat = 0.5) throws -> NSPoint {
        let canvas = try #require(image.documentView)
        let fitted = canvas.convert(canvas.bounds, to: nil)
        return NSPoint(x: fitted.minX + fitted.width * x, y: fitted.minY + fitted.height * y)
    }

    /// A drag on `view` from `start` to `end`, in the window, through the middle of the two.
    func drag(_ view: NSView, from start: NSPoint, to end: NSPoint, in window: NSWindow) throws {
        let middle = NSPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        view.mouseDown(with: try #require(MouseEvents.event(.leftMouseDown, at: start, in: window)))
        view.mouseDragged(with: try #require(MouseEvents.event(.leftMouseDragged, at: middle, in: window)))
        view.mouseDragged(with: try #require(MouseEvents.event(.leftMouseDragged, at: end, in: window)))
        view.mouseUp(with: try #require(MouseEvents.event(.leftMouseUp, at: end, in: window)))
    }

    /// Where a share of the picture `image` shows, fitted, in the window, its share down from the picture's top.
    func onPicture(_ image: ViewerImageView, x: CGFloat, down: CGFloat) throws -> NSPoint {
        try onPicture(image, x: x, y: 1 - down)
    }

    // MARK: Moving one picture alone, faces and focus peaking

    /// Drags the picture `view` shows by `by`, in the window's points, with ⌥ held or not: the events the mouse
    /// gives, handed to the view under the pointer, as the window would.
    func drag(
        _ view: ViewerImageView, by: NSSize, option: Bool, in tab: MainWindowController
    ) throws {
        let window = try #require(tab.window)
        let start = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        let modifiers: NSEvent.ModifierFlags = option ? [.option] : []
        let end = NSPoint(x: start.x + by.width, y: start.y + by.height)
        // The window's frame view, whose own coordinates are the window's: what a hit test is asked in.
        let frameView = try #require(window.contentView?.superview)
        let target = try #require(frameView.hitTest(start))
        #expect(target.isDescendant(of: view), "\(target)")
        target.mouseDown(
            with: try #require(MouseEvents.event(.leftMouseDown, at: start, in: window, modifiers: modifiers)))
        for step in 1...4 {
            let share = CGFloat(step) / 4
            let point = NSPoint(x: start.x + by.width * share, y: start.y + by.height * share)
            target.mouseDragged(
                with: try #require(
                    MouseEvents.event(.leftMouseDragged, at: point, in: window, modifiers: modifiers)))
        }
        target.mouseUp(
            with: try #require(MouseEvents.event(.leftMouseUp, at: end, in: window, modifiers: modifiers)))
    }

    // MARK: The selection

    func arrow(_ scalar: Int) -> String { String(UnicodeScalar(UInt16(scalar)).map(Character.init) ?? " ") }
}
