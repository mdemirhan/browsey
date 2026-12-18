// A disk that keeps "café" twice, its accent composed and apart: what the window does in one twin is never taken for
// the other, as each comparison of paths goes by their bytes
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct TwinFoldersInWindowTests: SidebarTesting {
        private struct Twins {
            let harness: ExplorerHarness
            let tab: MainWindowController
            let disk: TwoSpellingsDisk
            let operations: AppWriteOperations
            let parent: String
            let composed: String
            let decomposed: String
            /// The notices shown, and the names asked for in a prompt.
            let dialogs: Dialogs
        }

        final class Dialogs {
            var notices: [String] = []
            var prompts: [NamePrompt] = []
        }

        private func bytes(_ paths: [DiskPath?]) -> [[UInt8]?] { paths.map { $0.map { Array($0.string.utf8) } } }

        /// A window in List on the disk's folder holding the twins, each with `files`, and the app's file operations.
        private func twins(files: [String] = ["two.txt"], leftOut: [String] = []) async throws -> Twins {
            let harness = try ExplorerHarness.windowless()
            let parent = listed(harness, "")
            let (disk, composed, decomposed) = TwoSpellingsDisk.twins(in: parent, files: files)
            disk.leftOut = leftOut
            harness.services.directoryService = DirectoryService(fileSystem: disk)
            let tab = try await harness.open(parent)
            let operations = AppWriteOperations(
                userData: harness.folder.url, directoryService: harness.services.directoryService,
                windows: harness.windows, trash: .standIn, emptyTrash: { (true, nil) }, log: { _ in })
            let dialogs = Dialogs()
            operations.dialogs.show = { title, _, _ in dialogs.notices.append(title) }
            operations.dialogs.askName = { prompt, _, _ in dialogs.prompts.append(prompt) }
            tab.perform(.viewAsDetails)
            return Twins(
                harness: harness, tab: tab, disk: disk, operations: operations, parent: parent, composed: composed,
                decomposed: decomposed, dialogs: dialogs)
        }

        private func go(_ tab: MainWindowController, to path: String) async {
            tab.go(to: DiskPath(path))
            #expect(await waitUntil { tab.shownFolderPath == DiskPath(path) && !tab.isNavigating })
        }

        private func close(_ twins: Twins) async {
            withExtendedLifetime(twins.operations) {}
            await twins.harness.close()
        }

        // MARK: The path bar

        // In search results the bar ends with the selected result: that path chosen on the bar opens the result, and
        // its twin chosen (the folder menu of the separator before it lists both) opens the twin.
        @Test func theTwinOfTheSelectedResultChosenOnThePathBarOpensTheTwin() async throws {
            let twins = try await twins()
            let tab = twins.tab
            let bar = tab.activePane.content.contentShell.pathBarRow
            for chosen in [twins.composed, twins.decomposed] {
                await go(tab, to: twins.parent)
                let engine = FakeSearchEngine()
                tab.search.session.engine = engine
                tab.search.session.timers = TestTimers()
                engine.finds = { _ in (["caf\u{E9}/", "cafe\u{301}/"], false, false) }
                tab.search.session.submit("caf")
                #expect(await waitUntil { tab.search.showsResults && tab.content.entries.count == 2 })
                tab.content.select(paths: [DiskPath(twins.composed)])
                // The bar's last crumb is the result, by its bytes.
                #expect(await waitUntil { bytes([bar.path]) == bytes([DiskPath(twins.composed)]) })
                #expect(bytes([PathBarModel.segments(bar.path).last?.path]) == bytes([DiskPath(twins.composed)]))

                bar.onNavigate(DiskPath(chosen))
                #expect(
                    await waitUntil { tab.shownFolderPath == DiskPath(chosen) && !tab.isNavigating }, "\(chosen)")
                #expect(tab.searchRootPath == nil)
            }
            await close(twins)
        }

        // MARK: Rename

        // A rename refused after the person opened the twin of its folder is said in a dialog: the twin's row of the
        // same name is another item. One refused after they came back to its folder has its row there again, and
        // nothing is said in a dialog.
        @Test func aRenameRefusedAfterTheTwinWasOpenedIsSaidInADialog() async throws {
            let twins = try await twins()
            let tab = twins.tab
            @MainActor final class Rename {
                var gate = AsyncGate()
                var returned = false
            }
            let rename = Rename()
            tab.renameItem = { @MainActor _, _ in
                await rename.gate.wait()
                rename.returned = true
                return .refused("An item named \u{201C}x\u{201D} already exists.")
            }
            let item = DiskPath(twins.composed + "/two.txt")
            for (away, said) in [(false, [String]()), (true, ["Couldn\u{2019}t Rename \u{201C}two.txt\u{201D}"])] {
                rename.gate = AsyncGate()
                rename.returned = false
                await go(tab, to: twins.composed)
                tab.content.select(paths: [item])
                tab.renameSelected()
                #expect(tab.content.inlineRename?.key == item)
                tab.content.renameSubmitted("x")
                await go(tab, to: twins.decomposed)
                #expect(await waitUntil { tab.content.inlineRename == nil })
                if !away { await go(tab, to: twins.composed) }
                rename.gate.open()
                #expect(await waitUntil { rename.returned })
                #expect(twins.dialogs.notices == said, "\(away)")
            }
            await close(twins)
        }

        // Rename from the menu of a row: one listed is renamed in its row; one whose twin is listed but not itself
        // (a listing that hasn't caught up) has no row to rename in, and the Rename dialog asks for its name.
        @Test func renameFromTheMenuOfASpellingNotListedAsksInTheDialog() async throws {
            let twins = try await twins(leftOut: ["cafe\u{301}"])
            let tab = twins.tab
            #expect(await waitUntil { tab.content.listedEntry(at: DiskPath(twins.composed)) != nil })
            #expect(tab.content.listedEntry(at: DiskPath(twins.decomposed)) == nil)
            func rename(_ path: String) {
                let subject = ContextMenuSubject(
                    surface: .content, scope: .selection, paths: [DiskPath(path)], targetPath: DiskPath(path),
                    entries: [CommandEntry(path: DiskPath(path), kind: .directory)])
                tab.contextMenus.contextMenu(perform: .rename, subject: subject)
            }

            rename(twins.composed)
            #expect(bytes([tab.content.inlineRename?.key]) == bytes([DiskPath(twins.composed)]))
            #expect(twins.dialogs.prompts.isEmpty)
            tab.content.endRename()

            rename(twins.decomposed)
            #expect(await waitUntil { !twins.dialogs.prompts.isEmpty })
            #expect(twins.dialogs.prompts.map { Array($0.initialName.utf8) } == [Array("cafe\u{301}".utf8)])
            #expect(tab.content.inlineRename == nil)
            await close(twins)
        }

        // MARK: New Folder's name field

        // The name field of a folder just made opens in its row once its folder's read has listed it, in the pane on
        // that folder (`renamePendingFolder`): a pane that opened the twin meanwhile has a row of the same name, which
        // is another item, and no field opens there. Asked of the pane as the write's end asks it, as no write can be
        // held between its end and the pane's read here.
        @Test func aNewFoldersNameFieldDoesNotOpenInTheTwinOpenedBeforeTheWriteEnded() async throws {
            let twins = try await twins(files: ["untitled folder"])
            let tab = twins.tab
            let session = try #require(tab.writeActions?.session)
            let made = DiskPath(twins.composed + "/untitled folder")

            await go(tab, to: twins.decomposed)
            session.pendingInlineRenamePath = made
            tab.renamePendingFolder(session, in: tab.activePane)
            #expect(tab.content.inlineRename == nil)
            #expect(session.pendingInlineRenamePath == nil)

            await go(tab, to: twins.composed)
            session.pendingInlineRenamePath = made
            tab.renamePendingFolder(session, in: tab.activePane)
            #expect(bytes([tab.content.inlineRename?.key]) == bytes([made]))
            tab.content.endRename()
            await close(twins)
        }

        // MARK: Sidecars

        // Pictures of both twins asked about in one call (a copy, a move): each twin's are asked of the pane on it, so
        // each takes its own folder's sidecar, and neither is taken for the other's.
        @Test func eachTwinsPicturesTakeTheSidecarsOfThePaneOnIt() async throws {
            let twins = try await twins(files: ["a.jpg", "a.xmp"])
            let tab = twins.tab
            await go(tab, to: twins.composed)
            tab.perform(.viewAsPreviewGrid)
            _ = tab.openSecondPane(at: DiskPath(twins.decomposed))
            try #require(
                await waitUntil {
                    tab.panes.count == 2 && tab.panes[1].shownFolderPath == DiskPath(twins.decomposed)
                        && !tab.panes[1].isNavigating
                })
            tab.activate(tab.panes[1])
            tab.perform(.viewAsPreviewGrid)
            #expect(await waitUntil { tab.panes.allSatisfy { $0.content.foldsSidecars } })
            let pictures = [DiskPath(twins.composed + "/a.jpg"), DiskPath(twins.decomposed + "/a.jpg")]
            let sidecars = [DiskPath(twins.composed + "/a.xmp"), DiskPath(twins.decomposed + "/a.xmp")]
            #expect(
                await waitUntil {
                    bytes(tab.sidecarsCarried(with: pictures, onlyWhenAllGo: false).map(\.path)) == bytes(sidecars)
                })
            await close(twins)
        }

        // MARK: Tab View Options

        // The folder a tab view keeps, when it is a folder on screen, is that folder's row of the Folder pop-up; its
        // twin, chosen in the system's picker, is a row of its own beside it.
        @Test func aTabViewsKeptFolderIsOneRowOfTheFolderPopUpAndItsTwinAnother() async throws {
            let twins = try await twins()
            let tab = twins.tab
            await go(tab, to: twins.composed)
            final class Answer: @unchecked Sendable { var path: String? }
            let answer = Answer()
            answer.path = twins.decomposed
            MainWindowController.pickDirectory = { _, _ in answer.path.map(DiskPath.init) }
            tab.perform(.saveTabView)
            let sheet = try SheetInput.tabSheet(tab)
            try SheetInput.click("tabViewOptions.keep.Folder", in: sheet)
            let popUp = try #require(SheetInput.control("tabViewOptions.folder", in: sheet, as: NSPopUpButton.self))
            #expect(bytes([sheet.draft.keeps.pane?.folder]) == bytes([DiskPath(twins.composed)]))
            #expect(popUp.numberOfItems == 2)
            #expect(popUp.indexOfSelectedItem == 0)

            try SheetInput.choose("Choose Folder\u{2026}", in: "tabViewOptions.folder", of: sheet)
            #expect(await waitUntil { bytes([sheet.draft.keeps.pane?.folder]) == bytes([DiskPath(twins.decomposed)]) })
            #expect(popUp.numberOfItems == 3)
            #expect(popUp.indexOfSelectedItem == 1)
            await close(twins)
        }
    }
}
