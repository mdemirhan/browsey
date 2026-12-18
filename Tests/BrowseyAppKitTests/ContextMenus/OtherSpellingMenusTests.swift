// A folder's menu named by another spelling of a folder's path than its listing gives: the folder on screen and a row
// are found by their bytes, so what the menu does is told where it can be seen
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    /// "café" held composed on this Mac's disk, and a favorite's menu on it spelled so or decomposed, as a favorite a
    /// disk keeping both names holds apart would be. This disk takes the decomposed path to the same folder, so what
    /// the menu writes lands, and only the app's matching of paths tells the two menus apart.
    @MainActor @Suite struct OtherSpellingMenusTests {
        @MainActor private struct Opened {
            let window: WritingWindow
            /// "café" as the disk holds it, and spelled with the accent apart.
            let composed: String
            let decomposed: String
            var tab: MainWindowController { window.tab }
        }

        private func bytes(_ paths: [DiskPath?]) -> [[UInt8]?] { paths.map { $0.map { Array($0.string.utf8) } } }

        /// A tab in List on the harness's folder, which holds "café" made with mkdir(2): Foundation would decompose it.
        private func opened() async throws -> Opened {
            let harness = try ExplorerHarness.windowless()
            let parent = FolderIdentity.realPath(DiskPath(harness.folder.path)).string
            let composed = parent + "/caf\u{E9}"
            #expect(mkdir(composed, 0o755) == 0)
            let window = try await WritingWindow.open(parent, in: harness)
            #expect(await waitUntil { window.tab.content.listedEntry(at: DiskPath(composed)) != nil })
            return Opened(window: window, composed: composed, decomposed: parent + "/cafe\u{301}")
        }

        private func favoriteMenu(_ tab: MainWindowController, _ path: String) throws -> NSMenu {
            let request = SidebarContextMenuRequest(
                item: TreePresentationItem(
                    id: .favorite(DiskPath(path)), kind: .favorite, label: "Favorite", depth: 0, path: DiskPath(path),
                    parentID: nil, expanded: false, canExpand: false),
                subview: .favorites, kind: .favorite)
            return try #require(tab.contextMenus.sidebarMenu(for: request))
        }

        private func choose(_ title: String, in menu: NSMenu) throws {
            let item = try #require(menu.items.first { $0.title == title }, "\(title)")
            _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
        }

        private func go(_ tab: MainWindowController, to path: String) async {
            tab.go(to: DiskPath(path))
            #expect(await waitUntil { tab.shownFolderPath == DiskPath(path) && !tab.isNavigating })
        }

        private func toasts(_ tab: MainWindowController) -> [String] {
            tab.notifications?.toasts.entries.map(\.title) ?? []
        }

        // Paste as File from the menu of the folder on screen spelled as its listing names the file in its row; from
        // the menu spelled otherwise, which is no folder on screen by its bytes, a toast says where the file went.
        @Test func pasteAsFileIntoAFolderSpelledOtherwiseThanTheOneOnScreenSaysWhereItWent() async throws {
            let opened = try await opened()
            let tab = opened.tab
            let pasteboard = opened.window.harness.pasteboard
            await go(tab, to: opened.composed)

            pasteboard.clearContents()
            pasteboard.setString("milk", forType: .string)
            try choose("Paste Text as File into Folder", in: try favoriteMenu(tab, opened.composed))
            let named = DiskPath(opened.composed + "/Pasted Text.txt")
            #expect(await waitUntil { tab.content.inlineRename?.key == named })
            #expect(!toasts(tab).contains { $0.hasPrefix("Saved") })
            tab.content.endRename()
            #expect(await waitUntil { !tab.isWriteLocked })

            pasteboard.clearContents()
            pasteboard.setString("eggs", forType: .string)
            try choose("Paste Text as File into Folder", in: try favoriteMenu(tab, opened.decomposed))
            #expect(await waitUntil { toasts(tab).contains { $0.hasPrefix("Saved \u{201C}Pasted Text 2.txt") } })
            #expect(opened.window.exists("caf\u{E9}/Pasted Text 2.txt"))
            #expect(tab.content.inlineRename == nil)
            #expect(bytes([tab.shownFolderPath]) == bytes([DiskPath(opened.composed)]))
            await opened.window.close()
        }

        // Calculate Size on a favorite: one spelled as a row of the List's Size column is measured there, and the Info
        // panel stays closed; one spelled otherwise, which no row shows by its bytes, is measured under its own path,
        // shown in the Info panel. The same for the folder on screen, whose size the status bar shows.
        @Test func calculateSizeOnAFavoriteSpelledOtherwiseThanItsRowShowsTheInfoPanel() async throws {
            let opened = try await opened()
            let tab = opened.tab
            let info = try #require(tab.infoController)
            let sizes = tab.folderSizes

            try choose("Calculate Size", in: try favoriteMenu(tab, opened.composed))
            #expect(await waitUntil { sizes.readySize(DiskPath(opened.composed)) != nil })
            #expect(!tab.panels.propertiesOpen)

            try choose("Calculate Size", in: try favoriteMenu(tab, opened.decomposed))
            #expect(tab.panels.propertiesOpen)
            #expect(await waitUntil { sizes.readySize(DiskPath(opened.decomposed)) != nil })
            #expect(await waitUntil { bytes([info.resolvedItemPath]) == bytes([DiskPath(opened.decomposed)]) })

            // The folder on screen.
            tab.updatePanels { $0.propertiesOpen = false }
            await go(tab, to: opened.composed)
            try choose("Calculate Size", in: try favoriteMenu(tab, opened.composed))
            #expect(!tab.panels.propertiesOpen)
            try choose("Calculate Size", in: try favoriteMenu(tab, opened.decomposed))
            #expect(tab.panels.propertiesOpen)
            await opened.window.close()
        }
    }
}
