// Files crossing the system's clipboard in a window that is never shown, with the app's real file operations on a
// temporary folder and a system's clipboard of the test's own: what Finder copies pasted, moved and added to in
// Browsey, a gathered list kept to put back, what Browsey copies written out, and the list's note and Copy Again row
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct SystemClipboardWindowTests: ListTesting {
        /// The window, with a system's clipboard of the test's own that its shared clipboard keeps in step with.
        @MainActor
        private struct Bridged {
            let window: WritingWindow
            let pasteboard: NSPasteboard
            var tab: MainWindowController { window.tab }

            static func open() async throws -> Bridged {
                let window = try await WritingWindow.open()
                let pasteboard = NSPasteboard(name: NSPasteboard.Name("browsey.test.\(UUID().uuidString)"))
                window.tab.services.clipboard.system = SystemFileClipboard(pasteboard: pasteboard, canRead: { true })
                return Bridged(window: window, pasteboard: pasteboard)
            }

            func path(_ relative: String) -> String {
                window.folder.appendingPathComponent(relative).path
            }

            func write(_ relative: String, _ text: String = "x") throws {
                let url = window.folder.appendingPathComponent(relative)
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try text.write(to: url, atomically: true, encoding: .utf8)
            }

            /// Finder copies these files, after what Browsey wrote.
            func finderCopies(_ relative: [String]) async {
                await tab.services.clipboard.system?.settled()
                pasteboard.clearContents()
                pasteboard.writeObjects(relative.map { URL(fileURLWithPath: path($0)) as NSURL })
            }

            /// Another app copies text, after what Browsey wrote.
            func copiesText(_ text: String) async {
                await tab.services.clipboard.system?.settled()
                pasteboard.clearContents()
                pasteboard.setString(text, forType: .string)
            }

            /// What the system's clipboard holds once Browsey's writes are done.
            var addresses: [String] {
                get async {
                    await tab.services.clipboard.system?.settled()
                    return pasteboard.pasteboardItems?.compactMap { $0.string(forType: .fileURL) } ?? []
                }
            }

            func open(_ folder: String, showing names: [String] = []) async {
                tab.go(to: DiskPath(window.folder.appendingPathComponent(folder).path))
                #expect(
                    await waitUntil {
                        NodePath.basename(tab.folderPath.string) == folder
                            && names.allSatisfy { name in tab.content.entries.contains { $0.name == name } }
                    })
            }

            func select(_ relative: [String]) {
                tab.content.select(paths: relative.map(path).map(DiskPath.init))
                tab.content.focusList()
            }

            func toast(_ title: String) async -> Bool {
                await waitUntil { tab.notifications?.toasts.entries.contains { $0.title == title } == true }
            }

            func close() async {
                await window.close()
                tab.services.clipboard.system = nil
                pasteboard.releaseGlobally()
            }
        }

        /// ⌘V pastes what Finder copied, as copies: the originals stay, and so does the list, to be pasted again.
        @Test func pasteCopiesWhatFinderCopied() async throws {
            let bridged = try await Bridged.open()
            try bridged.write("Alpha/a.txt", "a")
            try bridged.write("Alpha/b.txt", "b")
            await bridged.finderCopies(["Alpha/a.txt", "Alpha/b.txt"])
            await bridged.open("Gamma")
            bridged.tab.perform(.pasteSelection)
            #expect(await waitUntil { bridged.window.exists("Gamma/a.txt") && bridged.window.exists("Gamma/b.txt") })
            #expect(bridged.window.exists("Alpha/a.txt") && bridged.window.exists("Alpha/b.txt"))
            let contents = bridged.tab.services.clipboard.contents
            #expect(
                contents.sourcePaths == [DiskPath(bridged.path("Alpha/a.txt")), DiskPath(bridged.path("Alpha/b.txt"))])
            #expect(contents.mode == .copy)
            #expect(bridged.window.recorder.shown.isEmpty)
            await bridged.close()
        }

        /// ⌥⌘V moves what Finder copied, as Finder's Move Item Here does; the list is used up, and so is the system's
        /// clipboard, which would otherwise name files no longer there.
        @Test func moveItemsHereMovesWhatFinderCopied() async throws {
            let bridged = try await Bridged.open()
            try bridged.write("Alpha/a.txt", "a")
            await bridged.finderCopies(["Alpha/a.txt"])
            await bridged.open("Gamma")
            bridged.tab.perform(.moveItemsHere)
            #expect(await waitUntil { bridged.window.exists("Gamma/a.txt") && !bridged.window.exists("Alpha/a.txt") })
            #expect(await waitUntil { !bridged.tab.services.clipboard.contents.hasItems })
            await bridged.tab.services.clipboard.system?.settled()
            #expect(await waitUntil { bridged.pasteboard.pasteboardItems?.isEmpty != false })
            await bridged.close()
        }

        /// Add to Cut Items adds to what Finder copied: Finder's files are taken in first, and the whole list is
        /// written back, so Finder pastes it too.
        @Test func anAddAddsToWhatFinderCopied() async throws {
            let bridged = try await Bridged.open()
            try bridged.write("Alpha/a.txt", "a")
            try bridged.write("Beta/b.txt", "b")
            await bridged.finderCopies(["Alpha/a.txt"])
            await bridged.open("Beta", showing: ["b.txt"])
            bridged.select(["Beta/b.txt"])
            bridged.tab.perform(.addToCut)
            #expect(await waitUntil { bridged.tab.services.clipboard.contents.picks.count == 2 })
            let contents = bridged.tab.services.clipboard.contents
            #expect(contents.copiedPaths == [DiskPath(bridged.path("Alpha/a.txt"))])
            #expect(contents.cutPaths == [DiskPath(bridged.path("Beta/b.txt"))])
            #expect(
                await bridged.addresses
                    == [bridged.path("Alpha/a.txt"), bridged.path("Beta/b.txt")].map {
                        DiskPath($0).url(isDirectory: false).absoluteString
                    })
            await bridged.close()
        }

        /// A Copy in Browsey goes on the system's clipboard, so Finder pastes it.
        @Test func aCopyInBrowseyIsWrittenForOtherApps() async throws {
            let bridged = try await Bridged.open()
            bridged.window.select(["note.txt"])
            bridged.tab.perform(.copySelection)
            #expect(
                await bridged.addresses == [DiskPath(bridged.path("note.txt")).url(isDirectory: false).absoluteString])
            await bridged.tab.services.clipboard.system?.settled()
            #expect(bridged.pasteboard.string(forType: .string) == "note.txt")
            await bridged.close()
        }

        /// Finder's copy over a gathered list: ⌘V takes it in and pastes it, the toast offers Put Back, the button
        /// shows its mark and says so in its tooltip, and Put Back brings the gathered list back for every app.
        @Test func finderCopyOverAGatheredListOffersPutBack() async throws {
            let bridged = try await Bridged.open()
            let tab = bridged.tab
            try bridged.write("Alpha/a.txt", "a")
            try bridged.write("Beta/b.txt", "b")
            try bridged.write("Finder/f.txt", "f")
            await bridged.open("Alpha", showing: ["a.txt"])
            bridged.select(["Alpha/a.txt"])
            tab.perform(.copySelection)
            await bridged.open("Beta", showing: ["b.txt"])
            bridged.select(["Beta/b.txt"])
            tab.perform(.addToCopied)
            #expect(await waitUntil { tab.services.clipboard.contents.picks.count == 2 })
            let gathered = tab.services.clipboard.contents

            await bridged.finderCopies(["Finder/f.txt"])
            await bridged.open("Gamma")
            tab.perform(.pasteSelection)
            #expect(await waitUntil { bridged.window.exists("Gamma/f.txt") })
            let title = "1 item copied in another app replaced the 2 you added"
            #expect(await bridged.toast(title))
            #expect(tab.services.clipboard.previous == gathered)
            bridged.window.harness.layout(tab)
            let button = try #require(tab.explorerToolbar.clipboardButton)
            #expect(tab.explorerToolbar.item(.clipboard)?.badge != nil)
            #expect(button.tooltip == "f.txt copied\nPut back the 2 items you added")

            let entry = try #require(tab.notifications?.toasts.entries.first { $0.title == title })
            tab.notifications?.toasts.performAction(entry.id)
            #expect(tab.services.clipboard.contents == gathered)
            #expect(await bridged.addresses.count == 2)
            // Put back, the badge goes, though Finder's file can be put back in turn from the list's footer.
            bridged.window.harness.layout(tab)
            #expect(tab.services.clipboard.previous != nil)
            #expect(tab.explorerToolbar.item(.clipboard)?.badge == nil)
            #expect(button.tooltip == "2 items copied")
            await bridged.close()
        }

        /// The toast offers Put Back only while the gathered list can still be put back: cleared while the look went
        /// on, it is gone, and no toast offers a button that would do nothing.
        @Test func noPutBackIsOfferedForAListClearedWhileTheLookWentOn() async throws {
            let bridged = try await Bridged.open()
            let tab = bridged.tab
            let clipboard = tab.services.clipboard
            try bridged.write("Alpha/a.txt", "a")
            try bridged.write("Beta/b.txt", "b")
            try bridged.write("Finder/f.txt", "f")
            await bridged.open("Alpha", showing: ["a.txt"])
            bridged.select(["Alpha/a.txt"])
            tab.perform(.copySelection)
            await bridged.open("Beta", showing: ["b.txt"])
            bridged.select(["Beta/b.txt"])
            tab.perform(.addToCopied)
            #expect(await waitUntil { clipboard.contents.picks.count == 2 })
            await bridged.finderCopies(["Finder/f.txt"])
            let taken = try #require(await clipboard.lookAtSystem())
            #expect(taken.kept != nil && clipboard.offersPutBack)
            clipboard.set(.empty, from: nil)
            tab.clipboardUI.clipboardTookIn(taken)
            #expect(tab.notifications?.toasts.entries.contains { $0.actionTitle == "Put Back" } != true)
            await bridged.close()
        }

        /// Text copied elsewhere leaves the list: ⌘V still pastes it here, and its list says it pastes in Browsey only,
        /// with Copy Again for Other Apps, which puts it back on the system's clipboard and goes.
        @Test func afterTextIsCopiedTheListOffersToCopyItAgain() async throws {
            let bridged = try await Bridged.open()
            let tab = bridged.tab
            bridged.window.select(["note.txt"])
            tab.perform(.copySelection)
            await bridged.copiesText("https://example.com")
            bridged.window.harness.layout(tab)
            tab.perform(.showClipboard)
            #expect(await waitUntil { tab.clipboardUI.isOpen })
            let menu = try #require(tab.clipboardUI.menu)
            #expect(menu.modelForTests.offersCopyAgain)
            #expect(menu.modelForTests.copyAgainIndex == 1)
            // The keys reach it, and Return runs it.
            func key(_ code: UInt16) {
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                    characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
                _ = tab.clipboardUI.intercept(event)
            }
            key(125)
            key(125)
            #expect(menu.modelForTests.activeIndex == 1)
            key(36)
            #expect(
                await bridged.addresses == [DiskPath(bridged.path("note.txt")).url(isDirectory: false).absoluteString])
            #expect(!menu.modelForTests.offersCopyAgain)
            // The row went from under the keys: a second Return does nothing.
            #expect(menu.modelForTests.activeIndex == -1)
            key(36)
            #expect(tab.services.clipboard.contents.hasItems)
            tab.clipboardUI.close()
            await bridged.close()
        }

        /// Clear Clipboard clears what was copied last: Finder's files are taken in first, quietly (no toast offers to
        /// put back the list Clear lets go of), then cleared, here and on the system's clipboard, which held them.
        @Test func clearClearsWhatFinderCopied() async throws {
            let bridged = try await Bridged.open()
            let tab = bridged.tab
            try bridged.write("Alpha/a.txt", "a")
            try bridged.write("Beta/b.txt", "b")
            await bridged.open("Alpha", showing: ["a.txt"])
            bridged.select(["Alpha/a.txt"])
            tab.perform(.copySelection)
            await bridged.open("Beta", showing: ["b.txt"])
            bridged.select(["Beta/b.txt"])
            tab.perform(.addToCopied)
            #expect(await waitUntil { tab.services.clipboard.contents.picks.count == 2 })
            try bridged.write("Gamma/g.txt", "g")
            await bridged.finderCopies(["Gamma/g.txt"])
            tab.perform(.clearClipboard)
            #expect(await waitUntil { !tab.services.clipboard.contents.hasItems })
            #expect(tab.notifications?.toasts.entries.contains { $0.title.contains("copied in another app") } != true)
            // Clear's own write done, nothing is left to look at, and the system's clipboard is empty.
            await tab.services.clipboard.system?.settled()
            #expect(!tab.services.clipboard.hasUnlookedChange)
            #expect(bridged.pasteboard.pasteboardItems?.isEmpty != false)
            await bridged.close()
        }

        /// A Copy made while Clear waited for its look is what was done last: Clear leaves it.
        @Test func aCopyMadeWhileClearWaitedStays() async throws {
            let bridged = try await Bridged.open()
            let tab = bridged.tab
            try bridged.write("Alpha/a.txt", "a")
            await bridged.finderCopies(["Alpha/a.txt"])
            tab.perform(.clearClipboard)
            // Before Clear's look ends, a Copy.
            bridged.window.select(["note.txt"])
            tab.perform(.copySelection)
            #expect(await waitUntil { !tab.services.clipboard.hasPendingSystemWork })
            await drainMainQueue()
            #expect(tab.services.clipboard.contents.sourcePaths == [DiskPath(bridged.path("note.txt"))])
            await bridged.close()
        }

        /// With nothing copied anywhere, ⌘V beeps and pastes nothing, as before.
        @Test func withNothingCopiedPasteDoesNothing() async throws {
            let bridged = try await Bridged.open()
            await bridged.copiesText("just text")
            bridged.tab.perform(.pasteSelection)
            #expect(await waitUntil { !bridged.tab.services.clipboard.hasPendingSystemWork })
            await drainMainQueue()
            #expect(!bridged.tab.services.clipboard.contents.hasItems)
            #expect(bridged.window.recorder.shown.isEmpty)
            await bridged.close()
        }
    }
}
