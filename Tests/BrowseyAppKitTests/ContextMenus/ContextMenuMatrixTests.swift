import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ContextMenuMatrixTests {
        private func choose(_ title: String, in menu: NSMenu?) throws {
            let item = try #require(menu?.items.first { $0.title == title }, "\(title)")
            _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
        }

        // With nothing right-clicked, the menu's actions are on the folder on screen, whatever is selected.
        @Test func theBackgroundsActionsRunOnTheFolderOnScreen() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            let spy = OpenSpy()
            tab.opener = spy.opener
            tab.contextMenus.opener = spy.opener
            let folder = (tab.shownFolderPath?.string ?? "")
            let note = try #require(tab.content.listed.first { $0.name == "note.txt" })

            try choose("Copy Path", in: tab.contextMenus.contentMenu(for: nil))
            #expect(await waitUntil { harness.pasteboard.string(forType: .string) == folder })

            try choose("Show in Finder", in: tab.contextMenus.contentMenu(for: nil))
            #expect(await waitUntil { spy.all.count == 1 })
            #expect(spy.all.last?.hasSuffix(folder) == true)
            #expect(spy.all.last?.contains(note.name) == false)

            try choose("Open in Terminal", in: tab.contextMenus.contentMenu(for: nil))
            #expect(await waitUntil { spy.all.count == 2 })
            #expect(spy.all.last?.contains("Terminal") == true)
            #expect(spy.all.last?.hasSuffix(folder) == true)

            try choose("Get Info", in: tab.contextMenus.contentMenu(for: nil))
            #expect(tab.infoController?.targetPath == DiskPath(folder))
            #expect(tab.panels.propertiesOpen)
            await harness.close()
        }

        // A folder alias opens the folder it points to, in a new tab.
        @Test func anAliasOfAFolderOpensInANewTabAtItsFolder() async throws {
            let harness = try ExplorerHarness.windowless()
            try FileManager.default.createSymbolicLink(
                atPath: harness.folder.appending("Link").path,
                withDestinationPath: harness.folder.appending("Alpha").path)
            let tab = try await harness.open()
            let group = try #require(tab.group)
            let link = try #require(tab.content.listed.first { $0.name == "Link" })
            #expect(link.kind == .symlinkDirectory)
            let alpha = URL(fileURLWithPath: tab.folderPath.string).appendingPathComponent("Alpha").path

            try choose("Open in New Tab", in: tab.contextMenus.contentMenu(for: [link]))
            #expect(await waitUntil { group.tabs.count == 2 })
            let opened = try #require(group.tabs.last)
            #expect(await waitUntil { opened.shownFolderPath == DiskPath(alpha) && !opened.isNavigating })
            #expect(opened.historyPaths == [DiskPath(alpha)])
            #expect(group.selected === opened)
            await harness.close()
        }

        // The folder an alias leads to is opened by its path as the disk spells it, whichever way the alias
        // spells it.
        @Test func anAliasOpensAFolderStoredWithAComposedAccentAsTheDiskSpellsIt() async throws {
            let harness = try ExplorerHarness.windowless()
            let composed = harness.folder.path + "/caf\u{E9}"
            #expect(mkdir(composed, 0o755) == 0)
            #expect(symlink(harness.folder.path + "/cafe\u{301}", harness.folder.path + "/Link") == 0)
            let tab = try await harness.open()
            let group = try #require(tab.group)
            let link = try #require(tab.content.listed.first { $0.name == "Link" })
            #expect(link.kind == .symlinkDirectory)
            let real = try #require(realpath(composed, nil))
            defer { free(real) }
            let expected = String(cString: real)

            try choose("Open in New Tab", in: tab.contextMenus.contentMenu(for: [link]))
            #expect(await waitUntil { group.tabs.count == 2 })
            let opened = try #require(group.tabs.last)
            #expect(await waitUntil { opened.shownFolderPath == DiskPath(expected) && !opened.isNavigating })
            #expect(Array((opened.shownFolderPath?.string ?? "").utf8) == Array(expected.utf8))
            #expect(opened.historyPaths.map { Array($0.string.utf8) } == [Array(expected.utf8)])
            await harness.close()
        }

        // Always Open With cancelled changes nothing and opens nothing.
        @Test func alwaysOpenWithCancelledChangesAndOpensNothing() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            let spy = OpenSpy()
            let notices = NoticeSpy()
            notices.answer = false
            tab.contextMenus.opener = spy.opener
            tab.contextMenus.notices = notices
            var changed: [String] = []
            tab.contextMenus.setDefaultApplication = { appPath, _ in
                changed.append(appPath.string)
                return .success
            }
            let note = try #require(tab.content.listed.first { $0.name == "note.txt" })
            tab.contextMenus.contextMenu(
                open: [note.path],
                with: .application(
                    id: "zed", label: "Zed", appPath: "/Applications/Zed.app", appName: "Zed", always: true),
                kind: OpenWithKind(contentType: "public.plain-text", name: "Plain Text Document", isFolder: false))
            #expect(await waitUntil { !notices.asked.isEmpty })
            await drainMainQueue()
            #expect(changed.isEmpty)
            #expect(spy.all.isEmpty)
            #expect(notices.shown.isEmpty)
            await harness.close()
        }
    }
}
