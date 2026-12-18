import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    /// Keyboard-opened context menus (`⌃↩` / `showContextMenuForSelection(_:)`): every folder view, the sidebar, and
    /// the viewer open the menu for the current selection anchored beside the lead item, or the background menu
    /// centered in the visible pane when nothing is selected, without altering the selection or disturbing pointer
    /// right-clicks.
    @MainActor
    @Suite struct SelectionContextMenuTests {
        private func opened(_ harness: ExplorerHarness) async throws -> MainWindowController {
            let tab = try await harness.open()
            try #require(await waitUntil { tab.content.entries.count >= 4 })
            return tab
        }

        private func entry(_ tab: MainWindowController, _ name: String) throws -> DirectoryEntry {
            try #require(tab.content.entries.first { $0.name == name })
        }

        private func titles(_ menu: NSMenu?) -> [String] {
            (menu?.items ?? []).filter { !$0.isAlternate }.map { $0.isSeparatorItem ? "-" : $0.title }
        }

        private func rightClick(at pointInView: NSPoint, in view: NSView) throws -> NSEvent {
            let windowPoint = view.convert(pointInView, to: nil)
            return try #require(
                NSEvent.mouseEvent(
                    with: .rightMouseDown, location: windowPoint, modifierFlags: [], timestamp: 0,
                    windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1,
                    pressure: 1))
        }

        // MARK: List view

        @Test func listViewOpensSelectedFilesMenuAnchoredAtNameAndKeepsSelection() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await opened(harness)
            tab.perform(.viewAsDetails)
            let list = try #require(tab.content.pane as? ListViewController)
            tab.window?.contentView?.layoutSubtreeIfNeeded()

            let note = try entry(tab, "note.txt")
            let alpha = try entry(tab, "Alpha")
            tab.content.select(paths: [DiskPath(note.path.string)])

            list.prepareForSelectionContextMenu()
            let menu = try #require(list.menuForSelection())
            let items = titles(menu)
            #expect(items.contains("Open"))
            #expect(items.contains("Rename"))
            #expect(!items.contains("New File"))
            #expect(tab.content.selection.paths == [DiskPath(note.path.string)])

            // Anchor sits on note.txt's row in the Name column, not in the middle of the pane.
            let row = try #require(list.rowByPath[DiskPath(note.path.string)])
            let rowRect = list.table.rect(ofRow: row)
            let anchor = list.table.selectionAnchorRect
            #expect(!anchor.isNull && !anchor.isEmpty)
            #expect(anchor.minY >= rowRect.minY && anchor.maxY <= rowRect.maxY)
            #expect(
                anchor.maxX <= CGFloat(
                    list.layoutMetrics.rowInset + list.layoutMetrics.rowPaddingInline + list.columnSet.width(.name)) + 1
            )

            // Multi-selection (non-contiguous): keeps all selected paths and anchors at the lead row.
            tab.content.selectionChanged(
                ContentSelection(
                    paths: [DiskPath(alpha.path.string), DiskPath(note.path.string)],
                    anchorPath: DiskPath(alpha.path.string),
                    leadPath: DiskPath(note.path.string)))
            let multi = try #require(list.menuForSelection())
            #expect(titles(multi).contains("Open"))
            #expect(titles(multi).contains("Rename 2 Items…"))
            #expect(titles(multi).contains("Compress 2 Items"))
            #expect(tab.content.selection.paths == [DiskPath(alpha.path.string), DiskPath(note.path.string)])
            let multiAnchor = list.table.selectionAnchorRect
            #expect(multiAnchor.minY >= rowRect.minY && multiAnchor.maxY <= rowRect.maxY)

            // Mouse right-click on an already-selected row keeps the multi-selection; on an unselected row selects
            // that row alone; on empty space clears selection.
            let alphaRow = try #require(list.rowByPath[DiskPath(alpha.path.string)])
            let alphaRect = list.table.rect(ofRow: alphaRow)
            _ = list.table.menu(for: try rightClick(at: NSPoint(x: alphaRect.midX, y: alphaRect.midY), in: list.table))
            #expect(tab.content.selection.paths == [DiskPath(alpha.path.string), DiskPath(note.path.string)])

            let gamma = try entry(tab, "Gamma")
            let gammaRow = try #require(list.rowByPath[DiskPath(gamma.path.string)])
            let gammaRect = list.table.rect(ofRow: gammaRow)
            _ = list.table.menu(for: try rightClick(at: NSPoint(x: gammaRect.midX, y: gammaRect.midY), in: list.table))
            #expect(tab.content.selection.paths == [DiskPath(gamma.path.string)])

            let belowRows = NSPoint(x: 40, y: list.table.bounds.maxY - 4)
            let emptyEvent = try rightClick(at: belowRows, in: list.table)
            let emptyClickMenu = list.table.menu(for: emptyEvent)
            #expect(titles(emptyClickMenu).contains("New File"))
            #expect(tab.content.selection.isEmpty)

            await harness.close()
        }

        @Test func listViewEmptySelectionOpensBackgroundMenuEvenWhenItemsFillTheMiddle() async throws {
            let harness = try ExplorerHarness.windowless()
            for i in 1...40 {
                try "x".write(
                    to: harness.folder.appending(String(format: "file-%02d.txt", i)), atomically: true, encoding: .utf8)
            }
            let tab = try await opened(harness)
            tab.perform(.viewAsDetails)
            let list = try #require(tab.content.pane as? ListViewController)
            tab.window?.contentView?.layoutSubtreeIfNeeded()

            // Nothing selected, even though rows cover the center of the viewport.
            tab.content.selectionChanged(.empty)
            let visible = list.table.visibleRect
            #expect(list.table.row(at: NSPoint(x: visible.midX, y: visible.midY)) >= 0)

            list.prepareForSelectionContextMenu()
            let menu = try #require(list.menuForSelection())
            #expect(titles(menu).contains("New File"))
            #expect(!titles(menu).contains("Rename"))
            #expect(tab.content.selection.isEmpty)

            let anchor = list.table.selectionAnchorRect
            #expect(!anchor.isNull && !anchor.isEmpty)
            #expect(abs(anchor.midX - visible.midX) <= 1)
            #expect(abs(anchor.midY - visible.midY) <= 1)

            await harness.close()
        }

        @Test func listViewScrollsOffscreenSelectedRowIntoViewBeforeAnchoring() async throws {
            let harness = try ExplorerHarness.windowless()
            for i in 1...80 {
                try "x".write(
                    to: harness.folder.appending(String(format: "item-%03d.txt", i)), atomically: true, encoding: .utf8)
            }
            let tab = try await opened(harness)
            tab.perform(.viewAsDetails)
            let list = try #require(tab.content.pane as? ListViewController)
            tab.window?.contentView?.layoutSubtreeIfNeeded()

            let last = try entry(tab, "item-080.txt")
            tab.content.select(paths: [DiskPath(last.path.string)])
            // Scroll back to the top so the selected row is off-screen.
            list.scrollPosition = (top: 0, left: 0)
            let row = try #require(list.rowByPath[DiskPath(last.path.string)])
            #expect(!list.isInView(index: row))

            list.prepareForSelectionContextMenu()
            #expect(list.isInView(index: row))
            let anchor = list.table.selectionAnchorRect
            #expect(list.table.visibleRect.intersects(anchor))
            let rowRect = list.table.rect(ofRow: row)
            #expect(anchor.minY >= rowRect.minY && anchor.maxY <= rowRect.maxY)

            await harness.close()
        }

        @Test func groupedListViewAnchorsAtSelectedEntryRowNotHeader() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await opened(harness)
            tab.perform(.viewAsDetails)
            tab.perform(.groupByKind)
            let list = try #require(tab.content.pane as? ListViewController)
            #expect(await waitUntil { !list.groups.isEmpty })
            tab.window?.contentView?.layoutSubtreeIfNeeded()

            let note = try entry(tab, "note.txt")
            tab.content.select(paths: [DiskPath(note.path.string)])
            let tableRow = try #require(list.rowByPath[DiskPath(note.path.string)])
            let entryPos = try #require(tab.content.entries.firstIndex { $0.path == note.path })
            // Group headers push the entry's table row past its entry index.
            #expect(tableRow > entryPos)

            list.prepareForSelectionContextMenu()
            let menu = try #require(list.menuForSelection())
            #expect(titles(menu).contains("Rename"))
            let rowRect = list.table.rect(ofRow: tableRow)
            let anchor = list.table.selectionAnchorRect
            #expect(anchor.minY >= rowRect.minY && anchor.maxY <= rowRect.maxY)

            await harness.close()
        }

        // MARK: Grid views (Icons, Compact List, Previews)

        @Test func iconViewOpensSelectedMenuAnchoredAtTileAndBackgroundWhenEmpty() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await opened(harness)
            tab.perform(.viewAsIcons)
            let icons = try #require(tab.content.pane as? IconViewController)
            tab.window?.contentView?.layoutSubtreeIfNeeded()
            icons.placeItems()

            let note = try entry(tab, "note.txt")
            let alpha = try entry(tab, "Alpha")
            tab.content.select(paths: [DiskPath(note.path.string)])

            icons.prepareForSelectionContextMenu()
            let menu = try #require(icons.menuForSelection())
            #expect(titles(menu).contains("Open"))
            #expect(titles(menu).contains("Rename"))
            #expect(!titles(menu).contains("New File"))
            #expect(tab.content.selection.paths == [DiskPath(note.path.string)])

            let index = try #require(icons.indexByPath[DiskPath(note.path.string)])
            let frame = icons.itemFrame(at: index, viewport: icons.viewport)
            let anchor = icons.collection.selectionAnchorRect
            #expect(!anchor.isNull && !anchor.isEmpty)
            #expect(frame.contains(NSPoint(x: anchor.midX, y: anchor.midY)))

            // Multi-selection anchors at the lead item and preserves all selected paths.
            tab.content.selectionChanged(
                ContentSelection(
                    paths: [DiskPath(alpha.path.string), DiskPath(note.path.string)],
                    anchorPath: DiskPath(alpha.path.string),
                    leadPath: DiskPath(note.path.string)))
            let multi = try #require(icons.menuForSelection())
            #expect(titles(multi).contains("Rename 2 Items…"))
            #expect(titles(multi).contains("Compress 2 Items"))
            #expect(tab.content.selection.paths == [DiskPath(alpha.path.string), DiskPath(note.path.string)])
            let multiAnchor = icons.collection.selectionAnchorRect
            #expect(frame.contains(NSPoint(x: multiAnchor.midX, y: multiAnchor.midY)))

            // Empty selection opens background menu centered in the visible rect.
            tab.content.selectionChanged(.empty)
            let background = try #require(icons.menuForSelection())
            #expect(titles(background).contains("New File"))
            #expect(tab.content.selection.isEmpty)
            let visible = icons.collection.visibleRect
            let emptyAnchor = icons.collection.selectionAnchorRect
            #expect(abs(emptyAnchor.midX - visible.midX) <= 1)
            #expect(abs(emptyAnchor.midY - visible.midY) <= 1)

            await harness.close()
        }

        @Test func iconViewScrollsOffscreenSelectedItemIntoViewBeforeAnchoring() async throws {
            let harness = try ExplorerHarness.windowless()
            for i in 1...80 {
                try "x".write(
                    to: harness.folder.appending(String(format: "pic-%03d.txt", i)), atomically: true, encoding: .utf8)
            }
            let tab = try await opened(harness)
            tab.perform(.viewAsIcons)
            let icons = try #require(tab.content.pane as? IconViewController)
            tab.window?.contentView?.layoutSubtreeIfNeeded()
            icons.placeItems()

            let last = try entry(tab, "pic-080.txt")
            tab.content.select(paths: [DiskPath(last.path.string)])
            icons.scrollPosition = (top: 0, left: 0)
            let index = try #require(icons.indexByPath[DiskPath(last.path.string)])
            #expect(!icons.isInView(index: index))

            icons.prepareForSelectionContextMenu()
            #expect(icons.isInView(index: index))
            let anchor = icons.collection.selectionAnchorRect
            #expect(icons.collection.visibleRect.intersects(anchor))

            await harness.close()
        }

        @Test func compactListAndPreviewsOpenSelectedMenuAnchoredAtItem() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await opened(harness)
            let note = try entry(tab, "note.txt")

            // Compact List
            tab.perform(.viewAsList)
            let compact = try #require(tab.content.pane as? CompactListViewController)
            tab.window?.contentView?.layoutSubtreeIfNeeded()
            compact.placeItems()
            tab.content.select(paths: [DiskPath(note.path.string)])

            compact.prepareForSelectionContextMenu()
            let compactMenu = try #require(compact.menuForSelection())
            #expect(titles(compactMenu).contains("Rename"))
            let compactIndex = try #require(compact.indexByPath[DiskPath(note.path.string)])
            let compactFrame = compact.itemFrame(at: compactIndex, viewport: compact.viewport)
            let compactAnchor = compact.collection.selectionAnchorRect
            #expect(compactFrame.contains(NSPoint(x: compactAnchor.midX, y: compactAnchor.midY)))

            // Preview Grid
            tab.perform(.viewAsPreviewGrid)
            let previews = try #require(tab.content.pane as? PreviewsViewController)
            tab.window?.contentView?.layoutSubtreeIfNeeded()
            previews.placeItems()
            tab.content.select(paths: [DiskPath(note.path.string)])

            previews.prepareForSelectionContextMenu()
            let previewMenu = try #require(previews.menuForSelection())
            #expect(titles(previewMenu).contains("Rename"))
            let previewIndex = try #require(previews.indexByPath[DiskPath(note.path.string)])
            let previewFrame = previews.itemFrame(at: previewIndex, viewport: previews.viewport)
            let previewAnchor = previews.collection.selectionAnchorRect
            #expect(previewFrame.contains(NSPoint(x: previewAnchor.midX, y: previewAnchor.midY)))

            // Empty selection in Previews gives background menu.
            tab.content.selectionChanged(.empty)
            let previewBg = try #require(previews.menuForSelection())
            #expect(titles(previewBg).contains("New File"))

            // Preview Rows
            tab.perform(.viewAsPreviewRows)
            let rows = try #require(tab.content.pane as? PreviewsViewController)
            tab.window?.contentView?.layoutSubtreeIfNeeded()
            rows.placeItems()
            tab.content.select(paths: [DiskPath(note.path.string)])

            rows.prepareForSelectionContextMenu()
            let rowsMenu = try #require(rows.menuForSelection())
            #expect(titles(rowsMenu).contains("Rename"))
            let rowsIndex = try #require(rows.indexByPath[DiskPath(note.path.string)])
            let rowsFrame = rows.itemFrame(at: rowsIndex, viewport: rows.viewport)
            let rowsAnchor = rows.collection.selectionAnchorRect
            #expect(rowsFrame.contains(NSPoint(x: rowsAnchor.midX, y: rowsAnchor.midY)))

            await harness.close()
        }

        // MARK: Sidebar

        @Test func sidebarOpensSelectedRowsMenuAnchoredAtThatRow() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await opened(harness)
            let sidebar = tab.sidebarController
            tab.window?.contentView?.layoutSubtreeIfNeeded()

            let selectedID = try #require(sidebar.shownSelection)
            let list = sidebar.tree.index(ofItem: selectedID) != nil ? sidebar.tree : sidebar.sections
            let rowIndex = try #require(list.index(ofItem: selectedID))

            list.outline.prepareForSelectionContextMenu()
            let menu = try #require(list.outline.menuForSelection())
            #expect(titles(menu).contains("Open in New Tab"))
            let rowRect = list.outline.rect(ofRow: rowIndex)
            let anchor = list.outline.selectionAnchorRect
            #expect(!anchor.isNull && !anchor.isEmpty)
            #expect(anchor.minY >= rowRect.minY && anchor.maxY <= rowRect.maxY)

            // When no row is selected in the other sidebar list, selectionAnchorRect is null and no menu opens.
            let other = list === sidebar.tree ? sidebar.sections : sidebar.tree
            #expect(other.outline.selectionAnchorRect.isNull)
            #expect(other.outline.menuForSelection() == nil)
            // Calling showContextMenuForSelection when there is no menu returns cleanly without opening anything.
            other.outline.showContextMenuForSelection(nil)

            await harness.close()
        }

        // MARK: Viewer

        @Test func viewerOpensShownFilesMenuFromKeyboardAndHandlesEmptyOrGoneCleanly() async throws {
            let harness = try ExplorerHarness.windowless()
            try TestPictures.writeJPEG(
                width: 200, height: 150, color: .blue, to: harness.folder.appending("photo.jpg"))
            let tab = try await opened(harness)
            tab.perform(.refreshOrApplySearchSort)
            #expect(await waitUntil { tab.content.entries.contains { $0.name == "photo.jpg" } })

            let photo = try entry(tab, "photo.jpg")
            tab.activePane.content.select(paths: [DiskPath(photo.path.string)])
            tab.perform(.viewFile)
            let viewer = try #require(tab.activePane.viewer)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })

            let body = try #require(
                sequence(first: viewer.imageView as NSView, next: \.superview).first { $0 is ViewerBodyView }
                    as? ViewerBodyView)
            let menu = try #require(body.onSelectionMenu?())
            let items = titles(menu)
            #expect(items.contains("Rotate Left"))
            #expect(items.contains("Rotate Right"))
            #expect(items.contains("Copy"))
            #expect(!items.contains("New File"))

            // Anchor rect for the viewer body is centered inside its visible bounds.
            let anchor = body.selectionAnchorRect
            #expect(!anchor.isNull && !anchor.isEmpty)

            // When a file is gone, onSelectionMenu returns nil and showContextMenuForSelection does not recurse or
            // fall through to the folder background menu.
            try FileManager.default.removeItem(atPath: photo.path.string)
            #expect(await waitUntil { viewer.gone == .missing })
            #expect(body.onSelectionMenu?() == nil)
            viewer.view.showContextMenuForSelection(nil)

            await harness.close()
        }

        @Test func contextMenuLeavesOffBareReturnAndSpaceSoKeyboardNavigationExecutesHighlightedItem() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await opened(harness)
            tab.perform(.viewAsDetails)
            let note = try entry(tab, "note.txt")
            tab.content.select(paths: [DiskPath(note.path.string)])

            let list = try #require(tab.content.pane as? ListViewController)
            let menu = try #require(list.menuForSelection())
            let rename = try #require(menu.items.first { $0.title == "Rename" })
            let openInViewer = try #require(menu.items.first { $0.title == "Open in Viewer" })
            let copy = try #require(menu.items.first { $0.title == "Copy" })
            #expect(rename.keyEquivalent.isEmpty)
            #expect(openInViewer.keyEquivalent.isEmpty)
            #expect(copy.keyEquivalent == "c" && copy.keyEquivalentModifierMask == .command)

            // No item anywhere in the context menu uses a bare menu-tracking key (Return, Space, Escape, Tab, arrows).
            for item in menu.items where !item.keyEquivalent.isEmpty {
                let eq = MenuKeyEquivalent(key: item.keyEquivalent, modifiers: item.keyEquivalentModifierMask)
                #expect(!eq.conflictsWithOpenMenuTracking, "item \(item.title) conflicts with open-menu tracking")
            }

            // Switching Return to open in Viewer restores F2 on Rename (F2 does not conflict with menu tracking).
            tab.updatePreferences { $0.returnKeyAction = .viewer }
            let viewerReturnMenu = try #require(list.menuForSelection())
            let renameF2 = try #require(viewerReturnMenu.items.first { $0.title == "Rename" })
            #expect(renameF2.keyEquivalent == String(Character(UnicodeScalar(UInt32(NSF2FunctionKey))!)))
            #expect(renameF2.keyEquivalentModifierMask.isEmpty)

            await harness.close()
        }

        @Test func emptyViewerOpensBackgroundMenuFromKeyboard() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await opened(harness)
            tab.activePane.content.selectionChanged(.empty)
            tab.perform(.viewAsViewer)
            let viewer = try #require(tab.activePane.viewer)
            let body = try #require(
                sequence(first: viewer.imageView as NSView, next: \.superview).first { $0 is ViewerBodyView }
                    as? ViewerBodyView)
            let menu = try #require(body.onSelectionMenu?())
            #expect(titles(menu).contains("New File"))
            #expect(!titles(menu).contains("Rename"))
            await harness.close()
        }
    }
}
