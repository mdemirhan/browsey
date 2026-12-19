// Open held down on the keyboard: an archive is extracted and a disk image mounted once per press, and a folder or a
// file opens as it always did
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct OpenKeyRepeatTests {
        /// Return pressed, or held down.
        private func returnKey(repeating: Bool) -> NSEvent? {
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: repeating, keyCode: 36)
        }

        private func names(_ window: WritingWindow) throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: window.folder.path).sorted()
        }

        @Test func aHeldKeyExtractsAnArchiveOnce() async throws {
            // A folder of its own, holding the archive before the window reads it.
            let maker = try TemporaryDirectory(prefix: "browsey-zip-maker")
            defer { maker.remove() }
            try FileManager.default.createDirectory(atPath: "\(maker.path)/Box", withIntermediateDirectories: false)
            try FileManager.default.createDirectory(atPath: "\(maker.path)/Shown", withIntermediateDirectories: false)
            try Data("x".utf8).write(to: URL(fileURLWithPath: "\(maker.path)/Box/inside.txt"))
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            process.arguments = ["-q", "-r", "Shown/Box.zip", "Box"]
            process.currentDirectoryURL = URL(fileURLWithPath: maker.path)
            try process.run()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
            let window = try await WritingWindow.open("\(maker.path)/Shown")
            let tab = window.tab
            #expect(await waitUntil { tab.content.entries.contains { $0.name == "Box.zip" } })

            window.select(["Box.zip"])
            tab.currentEvent = { returnKey(repeating: false) }
            tab.openSelection(nil)
            #expect(await waitUntil { (try? names(window))?.contains("Box") == true })
            #expect(await waitUntil { tab.writeActions?.session.activeOperationId == nil })

            // The key is still down, and what came out is selected now: its repeats don't open that.
            #expect(await waitUntil { tab.content.selectedEntries.map(\.name) == ["Box"] })
            let shown = tab.shownFolderPath
            let session = try #require(tab.writeActions?.session)
            let asked = session.writesAsked
            tab.currentEvent = { returnKey(repeating: true) }
            for _ in 0..<3 { tab.openSelection(nil) }
            // Nor do they open the archive again, which would extract it once more.
            window.select(["Box.zip"])
            for _ in 0..<3 { tab.openSelection(nil) }
            // An extraction the repeats wrongly began would be asked for in a task of the main actor's, and a folder
            // they wrongly opened would be navigated to: both are over once the tab has settled.
            await tab.settled()
            #expect(session.writesAsked == asked)
            #expect(tab.shownFolderPath == shown)
            #expect(tab.writeActions?.session.activeOperationId == nil)
            #expect(try names(window).filter { $0.hasPrefix("Box") } == ["Box", "Box.zip"])

            // Let go and pressed again, the key opens the folder that came out.
            window.select(["Box"])
            tab.currentEvent = { returnKey(repeating: false) }
            tab.openSelection(nil)
            #expect(await waitUntil { tab.shownFolderPath == shown?.appending("Box") })
            await window.close()
        }

        // Each repeat would open the disk in another window.
        @Test func aHeldKeyMountsADiskImageOnce() async throws {
            let harness = try ExplorerHarness.windowless()
            try "x".write(to: harness.folder.appending("image.dmg"), atomically: true, encoding: .utf8)
            let tab = try await harness.open()
            let image = try #require(tab.content.listed.first { $0.name == "image.dmg" })
            var mounted: [String] = []
            harness.windows.mountDiskImage = {
                mounted.append($0.string)
                return DiskImageOpenResponse(status: .handedOff)
            }
            var handedToMacOS: [URL] = []
            tab.openFile = { handedToMacOS.append($0) }

            tab.currentEvent = { returnKey(repeating: false) }
            tab.open([image])
            #expect(await waitUntil { mounted == [image.path.string] })
            tab.currentEvent = { returnKey(repeating: true) }
            for _ in 0..<3 { tab.open([image]) }
            await tab.settled()
            #expect(mounted == [image.path.string])

            // The key let go of and pressed again opens it again.
            tab.currentEvent = { returnKey(repeating: false) }
            tab.open([image])
            #expect(await waitUntil { mounted == [image.path.string, image.path.string] })
            #expect(handedToMacOS.isEmpty)
            await harness.close()
        }

        @Test func aHeldKeyMountsADiskImageALinkLeadsToOnce() async throws {
            let harness = try ExplorerHarness.windowless()
            try "x".write(to: harness.folder.appending("image.dmg"), atomically: true, encoding: .utf8)
            try FileManager.default.createSymbolicLink(
                at: harness.folder.appending("Link"), withDestinationURL: harness.folder.appending("image.dmg"))
            let tab = try await harness.open()
            let link = try #require(tab.content.listed.first { $0.name == "Link" })
            var mounted: [String] = []
            harness.windows.mountDiskImage = {
                mounted.append($0.string)
                return DiskImageOpenResponse(status: .handedOff)
            }
            let image = harness.folder.appending("image.dmg").path
            tab.currentEvent = { returnKey(repeating: false) }
            tab.open([link])
            #expect(await waitUntil { mounted == [image] })
            tab.currentEvent = { returnKey(repeating: true) }
            for _ in 0..<3 { tab.open([link]) }
            // A mount the repeats wrongly asked for is asked once the link's original is looked up off the main thread,
            // in a task of the main actor's.
            #expect(await waitUntil { tab.originalLookups == 0 })
            await drainMainQueue()
            #expect(mounted == [image])
            await harness.close()
        }

        // macOS is given the file on every repeat, as before: an open document or app comes to the front.
        @Test func aHeldKeyOpensAFileAsBefore() async throws {
            // No key held since an earlier test's took an archive apart.
            MainWindowController.heldKeyTookApart = false
            let harness = try ExplorerHarness.windowless()
            try "x".write(to: harness.folder.appending("notes.txt"), atomically: true, encoding: .utf8)
            let tab = try await harness.open()
            let file = try #require(tab.content.listed.first { $0.name == "notes.txt" })
            var handedToMacOS: [URL] = []
            tab.openFile = { handedToMacOS.append($0) }
            tab.currentEvent = { returnKey(repeating: false) }
            tab.open([file])
            tab.currentEvent = { returnKey(repeating: true) }
            for _ in 0..<2 { tab.open([file]) }
            #expect(handedToMacOS.map(\.path) == Array(repeating: file.path.string, count: 3))
            await harness.close()
        }

        @Test func aHeldKeyOpensAFolderAsBefore() async throws {
            // No key held since an earlier test's took an archive apart.
            MainWindowController.heldKeyTookApart = false
            let window = try await WritingWindow.open()
            let tab = window.tab
            window.select(["Alpha"])
            tab.currentEvent = { returnKey(repeating: true) }
            tab.openSelection(nil)
            #expect(
                await waitUntil { tab.shownFolderPath == DiskPath(window.folder.appendingPathComponent("Alpha").path) })
            await window.close()
        }

        // The rule that a held key starts no file operation again is asked where keys arrive: the window's own keys
        // and the list's. A repeat of ⌘D there is taken and makes no copy; the press itself makes one.
        @Test func aRepeatOfAKeyThatStartsAFileOperationStartsNoneWhereverItArrives() async throws {
            let window = try await WritingWindow.open()
            let tab = window.tab
            let number = try #require(tab.window).windowNumber
            func commandD(repeating: Bool) throws -> NSEvent {
                try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0,
                        windowNumber: number, context: nil, characters: "d", charactersIgnoringModifiers: "d",
                        isARepeat: repeating, keyCode: 2))
            }
            func copies() throws -> [String] {
                try FileManager.default.contentsOfDirectory(atPath: window.folder.path)
                    .filter { $0.hasPrefix("note") }.sorted()
            }
            window.select(["note.txt"])
            tab.content.focusList()
            let pane = try #require(tab.content.pane as? ListViewController)

            let session = try #require(tab.writeActions?.session)
            let asked = session.writesAsked
            // The window's keys.
            #expect(tab.windowKeyDown(try commandD(repeating: true)))
            // The list's.
            #expect(pane.handleKeyDown(try commandD(repeating: true)))
            // A copy the repeats wrongly began would be asked for at once, or in a task of the main actor's.
            await drainMainQueue()
            #expect(session.writesAsked == asked)
            #expect(tab.writeActions?.session.activeOperationId == nil)
            #expect(try copies() == ["note.txt"])

            // Pressed, it makes its copy, through either.
            #expect(pane.handleKeyDown(try commandD(repeating: false)))
            #expect(await waitUntil { (try? copies())?.count == 2 })
            #expect(await waitUntil { tab.writeActions?.session.activeOperationId == nil })
            window.select(["note.txt"])
            #expect(tab.windowKeyDown(try commandD(repeating: false)))
            #expect(await waitUntil { (try? copies())?.count == 3 })
            await window.close()
        }
    }
}
