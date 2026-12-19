// A Viewer tab saved on a file spelled otherwise than its row comes back on that row, unless something else was chosen
// while the disk was asked
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

/// Calls to the disk of one kind, which wait while held, for a test to do something before the disk answers.
private final class Held: @unchecked Sendable {
    private let lock = NSLock()
    private var gate: DispatchSemaphore?
    private var holds: (@Sendable (DiskPath) -> Bool)?
    private var askedCount = 0
    private var answeredCount = 0
    private var waitingCount = 0

    var asked: Int { lock.withLock { askedCount } }
    /// The calls that have returned.
    var answered: Int { lock.withLock { answeredCount } }

    /// From now, each call (or each for a path `only` takes) waits for `release`.
    func hold(only: (@Sendable (DiskPath) -> Bool)? = nil) {
        lock.withLock {
            gate = DispatchSemaphore(value: 0)
            holds = only
        }
    }

    func release() {
        let (gate, waiting) = lock.withLock {
            let held = (self.gate, waitingCount)
            self.gate = nil
            waitingCount = 0
            return held
        }
        for _ in 0..<waiting { gate?.signal() }
    }

    func pass<T>(_ path: DiskPath, _ call: () throws -> T) rethrows -> T {
        let gate = lock.withLock { () -> DispatchSemaphore? in
            askedCount += 1
            guard let gate = self.gate, holds?(path) ?? true else { return nil }
            waitingCount += 1
            return gate
        }
        gate?.wait()
        defer { lock.withLock { answeredCount += 1 } }
        return try call()
    }
}

/// The disk, whose `realpath` and folder reads each wait while held.
private final class HeldDisk: ExplorerFileSystem, @unchecked Sendable {
    private let real = NativeFileSystem()
    let realPaths = Held()
    let listings = Held()

    func readDirectory(_ path: DiskPath) throws -> [DirectoryRecord] {
        try listings.pass(path) { try real.readDirectory(path) }
    }
    func stat(_ path: DiskPath) throws -> FileStats { try real.stat(path) }
    func lstat(_ path: DiskPath) throws -> FileStats { try real.lstat(path) }
    func realpath(_ path: DiskPath) throws -> DiskPath { try realPaths.pass(path) { try real.realpath(path) } }
}

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct RestoredViewerFileTests {
        private struct Opened {
            let harness: ExplorerHarness
            let tab: MainWindowController
            let disk: HeldDisk
            /// "café.txt" as the folder holds it (composed), and as a launch saved it (decomposed).
            let composed: DiskPath
            let decomposed: DiskPath
            let other: DiskPath
        }

        private func bytes(_ paths: [DiskPath]) -> [[UInt8]] { paths.map { Array($0.string.utf8) } }

        /// Holds the main thread until `done`, and a little after: what the disk answered meanwhile waits for it.
        private func blockingTheMainThread(until done: () -> Bool) {
            while !done() { Thread.sleep(forTimeInterval: 0.001) }
            Thread.sleep(forTimeInterval: 0.05)
        }

        /// A tab on a folder holding "café.txt", its "é" one scalar, and "other.txt", in List.
        private func opened() async throws -> Opened {
            let harness = try ExplorerHarness.windowless()
            let folder = FolderIdentity.realPath(DiskPath(harness.folder.path))
            // open(2) keeps the name as given; Foundation would decompose it.
            for name in ["caf\u{E9}.txt", "other.txt"] {
                let file = Darwin.open(folder.appending(name).string, O_CREAT | O_WRONLY, 0o644)
                #expect(file >= 0)
                close(file)
            }
            let disk = HeldDisk()
            harness.services.directoryService = DirectoryService(fileSystem: disk)
            let tab = try await harness.open(folder.string)
            tab.perform(.viewAsDetails)
            let composed = folder.appending("caf\u{E9}.txt")
            #expect(await waitUntil { tab.content.listedEntry(at: composed) != nil })
            return Opened(
                harness: harness, tab: tab, disk: disk, composed: composed,
                decomposed: folder.appending("cafe\u{301}.txt"),
                other: folder.appending("other.txt"))
        }

        /// The restore asks the disk for the saved file's row, and holds there; its look at the disk once it began.
        private func restoreAsking(
            _ opened: Opened, in pane: BrowserPane, holdingOnly only: (@Sendable (DiskPath) -> Bool)? = nil
        ) async throws -> Task<Bool, Never> {
            let asked = opened.disk.realPaths.asked
            opened.disk.realPaths.hold(only: only)
            pane.restoredFileLook = nil
            opened.tab.restoreViewer(ViewerPreference(path: opened.decomposed), in: pane)
            #expect(await waitUntil { opened.disk.realPaths.asked > asked })
            return try #require(pane.restoredFileLook)
        }

        // Saved decomposed, the file is its composed row: selected once the disk has said which row it is.
        @Test func aViewerSavedOnAFileSpelledOtherwiseComesBackOnItsRow() async throws {
            let opened = try await opened()
            let tab = opened.tab
            tab.restoreViewer(ViewerPreference(path: opened.decomposed), in: tab.activePane)
            #expect(tab.activePane.viewMode == .viewer)
            #expect(await waitUntil { bytes(tab.content.selection.paths) == bytes([opened.composed]) })
            await opened.harness.close()
        }

        // Saved on "Photos/a.txt" and its folder renamed "photos" by case while the app was closed: the tab comes back on
        // the file, as the folder read is the one it was saved in under another spelling.
        @Test func aViewerSavedInAFolderSinceRenamedByCaseComesBackOnItsFile() async throws {
            let harness = try ExplorerHarness.windowless()
            let real = FolderIdentity.realPath(DiskPath(harness.folder.path)).appending("photos")
            try FileManager.default.createDirectory(atPath: real.string, withIntermediateDirectories: false)
            #expect(FileManager.default.createFile(atPath: real.appending("a.txt").string, contents: Data()))
            let saved = real.parent.appending("Photos")
            var startup = StartupTab(
                path: saved, rootPath: saved, favoritePath: nil, viewMode: .details, searchViewMode: .details,
                sortBy: .name, sortDirection: .asc, includeHidden: false, foldersFirst: true, favoritesExpanded: true,
                locationsExpanded: true)
            startup.viewer = ViewerPreference(path: saved.appending("a.txt"))
            let tab = MainWindowController(tab: startup, loadNow: false)
            tab.servicesOverride = harness.services
            tab.ensureLoaded()
            #expect(await waitUntil { bytes(tab.content.selection.paths) == bytes([real.appending("a.txt")]) })
            tab.window?.close()
            await harness.close()
        }

        // A file chosen while the disk is asked stays chosen; so does the list a person went back to.
        @Test func whatIsChosenWhileTheDiskIsAskedWins() async throws {
            let opened = try await opened()
            let (tab, disk) = (opened.tab, opened.disk)
            let pane = tab.activePane

            var look = try await restoreAsking(opened, in: pane)
            pane.content.select(paths: [opened.other])
            disk.realPaths.release()
            #expect(await look.value == false)
            #expect(bytes(pane.content.selection.paths) == bytes([opened.other]))

            // The Viewer view left for the list: nothing is chosen in it.
            pane.content.select(paths: [])
            look = try await restoreAsking(opened, in: pane)
            tab.perform(.viewAsDetails)
            #expect(pane.viewMode != .viewer)
            disk.realPaths.release()
            #expect(await look.value == false)
            #expect(pane.content.selection.paths.isEmpty)
            await opened.harness.close()
        }

        // The folder on screen opened again while the disk is asked (its path bar segment, its sidebar row) is still
        // the folder: the file is selected.
        @Test func theFolderOpenedAgainWhileTheDiskIsAskedKeepsTheFile() async throws {
            let opened = try await opened()
            let (tab, disk) = (opened.tab, opened.disk)
            let pane = tab.activePane

            let look = try await restoreAsking(opened, in: pane)
            // Read from the disk, not the listing kept, so the navigation waits there.
            tab.services.directoryService.cache.clear()
            disk.listings.hold()
            let listed = disk.listings.asked
            let navigation = Task { await tab.navigate(to: opened.composed.parent) }
            #expect(await waitUntil { pane.isNavigating })
            disk.realPaths.release()
            #expect(await waitUntil { disk.listings.asked > listed })
            #expect(pane.isNavigating)
            disk.listings.release()
            _ = await navigation.value
            // Decided once the folder is shown again, whichever came first.
            #expect(await look.value == true)
            #expect(bytes(pane.content.selection.paths) == bytes([opened.composed]))
            #expect(!pane.isNavigating)
            await opened.harness.close()
        }

        // A filter typed while the disk is asked stays: selecting the file would clear it to show the row.
        @Test func aFilterTypedWhileTheDiskIsAskedStays() async throws {
            let opened = try await opened()
            let pane = opened.tab.activePane

            let look = try await restoreAsking(opened, in: pane)
            pane.content.setFilter("other")
            opened.disk.realPaths.release()
            #expect(await look.value == false)
            #expect(pane.content.filter == "other")
            #expect(!bytes(pane.content.selection.paths).contains(Array(opened.composed.string.utf8)))
            await opened.harness.close()
        }

        // A filter chosen in the bar while the disk is asked stays: selecting the file would take it off to show the row.
        @Test func aFilterChosenInTheBarWhileTheDiskIsAskedStays() async throws {
            let opened = try await opened()
            let pane = opened.tab.activePane

            let look = try await restoreAsking(opened, in: pane)
            let filters = PaneFilters(isShown: true, names: [NameFilter(text: "other", mode: .contains)])
            pane.content.setPaneFilters(filters)
            opened.disk.realPaths.release()
            #expect(await look.value == false)
            #expect(pane.content.paneFilters == filters)
            await opened.harness.close()
        }

        // The pane gone to another folder while the disk is asked is saved there, with no file of the folder it left;
        // and the disk is no longer asked.
        @Test func aPaneGoneElsewhereWhileTheDiskIsAskedIsSavedWhereItIs() async throws {
            let opened = try await opened()
            let (tab, disk) = (opened.tab, opened.disk)
            let pane = tab.activePane
            let folder = opened.composed.parent
            let elsewhere = folder.appending("Elsewhere")
            #expect(mkdir(elsewhere.string, 0o755) == 0)
            let look = try await restoreAsking(opened, in: pane, holdingOnly: { $0 == folder })
            #expect(await tab.navigate(to: elsewhere))
            #expect(pane.shownFolderPath == elsewhere)
            // What a session would save for the pane while its viewer shows nothing.
            #expect(pane.viewerComingBack == nil)
            #expect(tab.savedViewer(of: pane)?.path == nil)
            disk.realPaths.release()
            #expect(await look.value == false)
            #expect(tab.savedViewer(of: pane)?.path == nil)
            await opened.harness.close()
        }

        // The Viewer view left while the disk is asked: a session saved then has no file of it.
        @Test func theViewerLeftWhileTheDiskIsAskedIsSavedWithoutItsFile() async throws {
            let opened = try await opened()
            let (tab, disk) = (opened.tab, opened.disk)
            let pane = tab.activePane

            let look = try await restoreAsking(opened, in: pane)
            tab.perform(.viewAsDetails)
            #expect(pane.viewMode != .viewer)
            #expect(pane.viewerComingBack == nil)
            #expect(tab.savedViewer(of: pane)?.path == nil)
            disk.realPaths.release()
            #expect(await look.value == false)
            await opened.harness.close()
        }

        // A session saved while the disk is asked keeps the file the tab came back on, then the row the disk named.
        @Test func aSessionSavedWhileTheDiskIsAskedKeepsTheFile() async throws {
            let opened = try await opened()
            let (tab, disk) = (opened.tab, opened.disk)
            let pane = tab.activePane

            let look = try await restoreAsking(opened, in: pane)
            #expect(bytes(tab.savedViewer(of: pane)?.path.map { [$0] } ?? []) == bytes([opened.decomposed]))
            disk.realPaths.release()
            #expect(await look.value == true)
            #expect(
                await waitUntil {
                    bytes(tab.savedViewer(of: pane)?.path.map { [$0] } ?? []) == bytes([opened.composed])
                })
            await opened.harness.close()
        }

        // The folder on screen asked for again as the disk answers, before its navigation is under way, is waited for:
        // the file is selected once the pane has arrived, which would otherwise empty the selection after it.
        @Test func theFolderAskedForAgainAsTheDiskAnswersKeepsTheFile() async throws {
            let opened = try await opened()
            let (tab, disk) = (opened.tab, opened.disk)
            let pane = tab.activePane

            let look = try await restoreAsking(opened, in: pane)
            tab.services.directoryService.cache.clear()
            disk.listings.hold()
            let listed = disk.listings.asked
            let answered = disk.realPaths.answered
            disk.realPaths.release()
            // The disk's answer waits for the main thread before the navigation is asked for, so it comes first.
            blockingTheMainThread(until: { disk.realPaths.answered > answered })
            pane.go(to: opened.composed.parent, cause: .command)
            #expect(pane.navigationsAsked == 1 && !pane.isNavigating)
            #expect(await waitUntil { disk.listings.asked > listed })
            disk.listings.release()
            #expect(await look.value == true)
            #expect(bytes(pane.content.selection.paths) == bytes([opened.composed]))
            await opened.harness.close()
        }

        // The folder on screen opened again by another spelling while the disk is asked (a link to it) is the folder
        // once its listing says so: the file is selected.
        @Test func theFolderOpenedAgainByAnotherSpellingKeepsTheFile() async throws {
            let opened = try await opened()
            let (tab, disk) = (opened.tab, opened.disk)
            let pane = tab.activePane
            let link = opened.composed.parent.appending("Here")
            #expect(symlink(".", link.string) == 0)
            tab.perform(.refreshOrApplySearchSort)
            #expect(await waitUntil { pane.content.listedEntry(at: link) != nil })

            let look = try await restoreAsking(opened, in: pane)
            tab.services.directoryService.cache.clear()
            disk.listings.hold()
            let listed = disk.listings.asked
            let navigation = Task { await tab.navigate(to: link) }
            #expect(await waitUntil { pane.isNavigating })
            #expect(pane.opensAnotherFolder)
            disk.realPaths.release()
            #expect(await waitUntil { disk.listings.asked > listed })
            disk.listings.release()
            _ = await navigation.value
            #expect(await look.value == true)
            #expect(bytes(pane.shownFolderPath.map { [$0] } ?? []) == bytes([opened.composed.parent]))
            #expect(bytes(pane.content.selection.paths) == bytes([opened.composed]))
            await opened.harness.close()
        }

        // A look called off while it waits for the pane's navigation ends at once, and leaves the file the pane came
        // back with to the look after it.
        @Test func aLookCalledOffEndsAtOnceAndLeavesTheNextLooksFile() async throws {
            let opened = try await opened()
            let (tab, disk) = (opened.tab, opened.disk)
            let pane = tab.activePane

            let look = try await restoreAsking(opened, in: pane)
            tab.services.directoryService.cache.clear()
            disk.listings.hold()
            let navigation = Task { await tab.navigate(to: opened.composed.parent) }
            #expect(await waitUntil { pane.isNavigating })
            let answered = disk.realPaths.answered
            disk.realPaths.release()
            #expect(await waitUntil { disk.realPaths.answered > answered })
            look.cancel()
            // The next look's, saved alike.
            let next = ViewerPreference(path: opened.decomposed)
            pane.viewerComingBack = next
            #expect(await look.value == false)
            #expect(pane.isNavigating)
            #expect(pane.viewerComingBack == next)
            disk.listings.release()
            _ = await navigation.value
            await opened.harness.close()
        }

        // A tab in the background whose folder was moved, or whose disk went, takes its new place: what it came back
        // on is let go of, and the disk is no longer asked.
        @Test func aPaneTakingAnotherPlaceLetsGoOfTheFile() async throws {
            let opened = try await opened()
            let (tab, disk) = (opened.tab, opened.disk)
            let pane = tab.activePane
            let elsewhere = opened.composed.parent.appending("Elsewhere")
            #expect(mkdir(elsewhere.string, 0o755) == 0)

            let look = try await restoreAsking(opened, in: pane)
            #expect(pane.viewerComingBack != nil)
            #expect(pane.takePlace(path: elsewhere, historyPaths: [elsewhere], historyIndex: 0))
            #expect(pane.viewerComingBack == nil)
            #expect(tab.savedViewer(of: pane)?.path == nil)
            disk.realPaths.release()
            #expect(await look.value == false)
            await opened.harness.close()
        }

        // A file saved in the pane's own folder under another spelling of the folder is selected there: the disk
        // names it once, and the folder isn't read again by the saved spelling.
        @Test func aFileSavedInTheFolderSpelledOtherwiseIsSelectedWithoutAnotherRead() async throws {
            let opened = try await opened()
            let (tab, disk) = (opened.tab, opened.disk)
            let pane = tab.activePane
            let parent = opened.composed.parent
            // mkdir(2) and open(2) keep the names as given; Foundation would decompose them.
            let folder = parent.appending("\u{C9}t\u{E9}")
            #expect(mkdir(folder.string, 0o755) == 0)
            let file = Darwin.open(folder.appending("x.txt").string, O_CREAT | O_WRONLY, 0o644)
            #expect(file >= 0)
            close(file)
            #expect(await tab.navigate(to: folder))
            #expect(await waitUntil { pane.content.listedEntry(at: folder.appending("x.txt")) != nil })
            let saved = parent.appending("E\u{301}te\u{301}").appending("x.txt")
            let listed = disk.listings.asked

            tab.restoreViewer(ViewerPreference(path: saved), in: pane)
            #expect(await waitUntil { bytes(pane.content.selection.paths) == bytes([folder.appending("x.txt")]) })
            #expect(pane.shownFolderPath == folder)
            #expect(disk.listings.asked == listed, "not read again")
            await opened.harness.close()
        }

        /// A folder "name" beside the harness's files, with "x.txt" in it.
        private func folder(_ name: String, in opened: Opened) -> DiskPath {
            let folder = opened.composed.parent.appending(name)
            #expect(mkdir(folder.string, 0o755) == 0)
            let file = Darwin.open(folder.appending("x.txt").string, O_CREAT | O_WRONLY, 0o644)
            #expect(file >= 0)
            close(file)
            return folder
        }

        // A file saved in another folder that can't be opened: the pane stays where it is and lets go of the file, so
        // it isn't saved, nor gone to again at the next launch.
        @Test func aFileSavedInAFolderThatCantBeOpenedIsLetGoOf() async throws {
            let opened = try await opened()
            let tab = opened.tab
            let pane = tab.activePane
            let locked = folder("Locked", in: opened)
            // Its items can't be listed; its name can still be looked up.
            #expect(chmod(locked.string, 0o311) == 0)
            defer { chmod(locked.string, 0o755) }
            pane.restoredFileLook = nil
            tab.restoreViewer(ViewerPreference(path: locked.appending("x.txt")), in: pane)
            let look = try #require(pane.restoredFileLook)
            #expect(await look.value == false)
            #expect(await waitUntil { !pane.isNavigating && pane.navigationsAsked == 0 })
            #expect(pane.shownFolderPath == opened.composed.parent)
            #expect(pane.viewerComingBack == nil)
            #expect(tab.savedViewer(of: pane)?.path == nil)
            #expect(chmod(locked.string, 0o755) == 0)
            await opened.harness.close()
        }

        // Another folder chosen as the disk answers for a file saved in a third, before its navigation is under way:
        // the pane goes where it was sent, not to the file's folder.
        @Test func aFolderChosenAsTheDiskAnswersForAFileElsewhereWins() async throws {
            let opened = try await opened()
            let (tab, disk) = (opened.tab, opened.disk)
            let pane = tab.activePane
            let other = folder("Other", in: opened)
            let chosen = folder("Chosen", in: opened)
            let asked = disk.realPaths.asked
            disk.realPaths.hold(only: { $0 == other })
            pane.restoredFileLook = nil
            tab.restoreViewer(ViewerPreference(path: other.appending("x.txt")), in: pane)
            #expect(await waitUntil { disk.realPaths.asked > asked })
            let look = try #require(pane.restoredFileLook)

            let answered = disk.realPaths.answered
            disk.realPaths.release()
            // The disk's answer waits for the main thread before the navigation is asked for, so it comes first.
            blockingTheMainThread(until: { disk.realPaths.answered > answered })
            pane.go(to: chosen, cause: .command)
            #expect(pane.navigationsAsked == 1 && !pane.isNavigating)
            _ = await look.value
            #expect(await waitUntil { !pane.isNavigating && pane.navigationsAsked == 0 })
            #expect(pane.shownFolderPath == chosen)
            #expect(pane.viewerComingBack == nil)
            await opened.harness.close()
        }

        // Another tab's save while the disk is asked writes the file the pane came back on; the disk then naming no row
        // (the file went meanwhile), the session is saved again without it.
        @Test func aFileSavedByAnotherTabWhileTheDiskIsAskedIsSavedAgainWithoutItOnceItWent() async throws {
            let opened = try await opened()
            let (tab, disk) = (opened.tab, opened.disk)
            let pane = tab.activePane
            let group = try #require(tab.group)
            let store = opened.harness.store
            func savedFile() -> DiskPath? { store.windowPreferences(group.recordID).openTabs.first?.viewer?.path }

            let look = try await restoreAsking(opened, in: pane)
            group.saveSession()
            #expect(bytes(savedFile().map { [$0] } ?? []) == bytes([opened.decomposed]))
            #expect(unlink(opened.composed.string) == 0)
            disk.realPaths.release()
            #expect(await look.value == false)
            #expect(pane.viewerComingBack == nil)
            #expect(savedFile() == nil)
            await opened.harness.close()
        }

        // Search results opened in the Viewer view while the disk is asked: the folder's file is no longer what the
        // pane shows.
        @Test func searchResultsOpenedWhileTheDiskIsAskedLetGoOfTheFile() async throws {
            let opened = try await opened()
            let (tab, disk) = (opened.tab, opened.disk)
            let pane = tab.activePane
            pane.searchViewMode = .viewer

            let look = try await restoreAsking(opened, in: pane)
            tab.search.session.engine = FakeSearchEngine()
            tab.search.session.timers = TestTimers()
            let field = try #require(tab.searchField)
            field.stringValue = "other"
            tab.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
            _ = tab.search.session.submit("other")
            #expect(await waitUntil { tab.search.showsResults })
            #expect(pane.viewerComingBack == nil)
            disk.realPaths.release()
            #expect(await look.value == false)
            await opened.harness.close()
        }

        // A link is the link: saved under another spelling, or hidden from the list, the item it leads to isn't taken
        // for it.
        @Test func aSavedLinkIsTheLinkNotWhereItLeads() async throws {
            let opened = try await opened()
            let folder = opened.composed.parent
            let content = opened.tab.content
            let service = opened.tab.services.directoryService
            #expect(symlink(opened.other.string, folder.appending("caf\u{E9} link").string) == 0)
            #expect(symlink(opened.other.string, folder.appending(".caf\u{E9} hidden").string) == 0)
            opened.tab.perform(.refreshOrApplySearchSort)
            let link = folder.appending("caf\u{E9} link")
            #expect(await waitUntil { content.listedEntry(at: link) != nil })

            let found = await MainWindowController.restoredFile(
                saved: folder.appending("cafe\u{301} link"), in: content, itemPath: { await service.itemPath($0) })
            #expect(bytes(found.map { [$0] } ?? []) == bytes([link]))
            let hidden = await MainWindowController.restoredFile(
                saved: folder.appending(".caf\u{E9} hidden"), in: content, itemPath: { await service.itemPath($0) })
            #expect(hidden == nil)
            await opened.harness.close()
        }
    }
}
