// The Info panel through a reload and from a row of the tree, on a window that is never shown
import AppKit
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct InfoPanelWritesMatrixTests {
        // The folder read again keeps what the panel shows on screen, and asks for the properties
        // again: the new size comes without the selection changing.
        @Test func aReloadKeepsTheInfoOnScreenAndAsksAgain() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            tab.perform(.viewAsDetails)
            tab.perform(.toggleInfoPanel)
            harness.layout(tab)
            let info = try #require(tab.infoController)
            let note = try #require(tab.content.entries.first { $0.name == "note.txt" })
            tab.content.select(paths: [DiskPath(note.path.string)])
            func name() -> String? { (findViews("infoPanel.name", in: info.panel).first as? NSTextField)?.stringValue }
            #expect(await waitUntil { info.resolvedItemPath == note.path.string && name() == "note.txt" })
            #expect(await waitUntil { info.resolved?.item.sizeBytes != nil })

            let bigger = String(repeating: "x", count: 4321)
            try bigger.write(toFile: note.path.string, atomically: true, encoding: .utf8)
            tab.reload(changedPaths: [note.path.string])
            #expect(name() == "note.txt")
            var blanked = false
            let updated = await waitUntil {
                if name() != "note.txt" { blanked = true }
                return info.resolved?.item.sizeBytes == 4321
            }
            #expect(updated)
            #expect(!blanked)
            await harness.close()
        }

        // Get Info on a row of the tree is about that folder, not the list's selection.
        @Test func showInfoOfARowIsAboutThatFolder() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            tab.perform(.viewAsDetails)
            harness.layout(tab)
            let info = try #require(tab.infoController)
            let note = try #require(tab.content.entries.first { $0.name == "note.txt" })
            let alpha = try #require(tab.content.entries.first { $0.name == "Alpha" }?.path.string)
            tab.content.select(paths: [DiskPath(note.path.string)])
            tab.contextMenus.contextMenu(
                perform: .showInfo,
                subject: ContextMenuSubject(surface: .treeFolder, paths: [DiskPath(alpha)], targetPath: alpha)
            )
            #expect(await waitUntil { info.resolvedItemPath == alpha })
            #expect(tab.panels.propertiesOpen)
            #expect(tab.content.selection.leadPath == note.path)
            await harness.close()
        }
    }
}
