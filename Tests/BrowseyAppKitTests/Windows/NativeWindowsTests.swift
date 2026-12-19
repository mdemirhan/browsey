import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyOperations
import BrowseyTestSupport
import Foundation
import Testing
import os

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct NativeWindowsTests {
        /// The app's windows on a state file, as a launch opens them, none of them shown.
        private func launch(_ folder: TemporaryDirectory) -> NativeApp {
            _ = NSApplication.shared
            TestServices.install()
            let store = AppStateStore(
                filePath: DiskPath(folder.appending("app-state.json").path), defaultTheme: .light,
                timer: HeldStateTimer())
            let quit = QuitCoordinator()
            let windows = ExplorerWindows(store: store, quit: quit)
            windows.presentsWindows = false
            windows.home = DiskPath(folder.path)
            return NativeApp(store: store, quit: quit, windows: windows)
        }

        // Merge All Windows leaves a window with a file edited and not saved where it is, and a notification says that
        // one wasn't merged, in place of the beep that said only that something went wrong.
        @Test func mergeAllWindowsSaysAWindowWithAFileNotSavedWasntMerged() async throws {
            let folder = try NativeApp.folders(prefix: "browsey-windows")
            defer { folder.remove() }
            let app = launch(folder)
            var notices: [WindowNotice] = []
            app.windows.showNotice = { notice, _ in notices.append(notice) }
            app.windows.openStartupWindows(folder: DiskPath(folder.path))
            let first = try #require(app.frontTab)
            #expect(await waitUntil { first.loaded })
            first.perform(.newTab)
            let group = try #require(first.group)
            try #require(await waitUntil { group.tabs.count == 2 })
            group.tabs[1].perform(.moveTabToNewWindow)
            #expect(await waitUntil { app.groupCount == 2 && group.tabs.count == 1 })
            let moved = try #require(app.frontTab)
            #expect(await waitUntil { moved.loaded && moved.group !== group })

            // A file edited in the other window, not saved.
            let file = folder.appending("a.txt").path
            #expect(await waitUntil { moved.activePane.content.position(of: DiskPath(file)) != nil })
            moved.activePane.content.select(paths: [DiskPath(file)])
            moved.perform(.viewFile)
            #expect(await waitUntil { moved.activePane.viewer != nil })
            let viewer = try #require(moved.activePane.viewer)
            #expect(await waitUntil { viewer.isText })
            viewer.setEditing(true, chosen: true)
            viewer.textView.insertText("more ", replacementRange: NSRange(location: 0, length: 0))
            #expect(viewer.isDirty)

            first.perform(.mergeAllWindows)
            #expect(await waitUntil { notices.contains(.notMergedForUnsavedFiles(windows: 1)) })
            #expect(app.groupCount == 2 && group.tabs.count == 1)
            #expect(
                WindowNotice.notMergedForUnsavedFiles(windows: 1).title
                    == "A window with unsaved changes wasn\u{2019}t merged")
            #expect(
                WindowNotice.notMergedForUnsavedFiles(windows: 2).title
                    == "2 windows with unsaved changes weren\u{2019}t merged")

            // Saved, so the windows close without asking.
            viewer.save()
            #expect(await waitUntil { !viewer.isDirty })
            await app.closeAll()
        }

        // While a quit waits for its answer (⌘Q asked about a file not saved, in one window), the palette can still be
        // opened in another window. Its Quit is dimmed then, as the menu's is, and does nothing: quitting again while
        // the first quit waits ends the app at once in AppKit, without the question being answered. With no quit
        // waiting, it quits as the menu's Quit does.
        @Test func thePalettesQuitIsDimmedWhileAQuitWaitsForItsAnswer() async throws {
            let folder = try NativeApp.folders(prefix: "browsey-windows")
            defer { folder.remove() }
            let app = launch(folder)
            app.windows.openStartupWindows(folder: DiskPath(folder.path))
            let first = try #require(app.frontTab)
            #expect(await waitUntil { first.loaded })
            first.perform(.newTab)
            let group = try #require(first.group)
            try #require(await waitUntil { group.tabs.count == 2 })
            group.tabs[1].perform(.moveTabToNewWindow)
            #expect(await waitUntil { app.groupCount == 2 && group.tabs.count == 1 })
            let other = try #require(app.frontTab)
            #expect(await waitUntil { other.loaded && other.group !== group })

            // A file edited in the first window, not saved.
            let file = folder.appending("a.txt").path
            #expect(await waitUntil { first.activePane.content.position(of: DiskPath(file)) != nil })
            first.activePane.content.select(paths: [DiskPath(file)])
            first.perform(.viewFile)
            #expect(await waitUntil { first.activePane.viewer != nil })
            let viewer = try #require(first.activePane.viewer)
            #expect(await waitUntil { viewer.isText })
            viewer.setEditing(true, chosen: true)
            viewer.textView.insertText("more ", replacementRange: NSRange(location: 0, length: 0))
            #expect(viewer.isDirty)

            // The palette's menu, the other window having the keyboard.
            let menu = MainMenu(windows: app.windows, focusedWindow: { other.window })
            menu.build()
            var quits = 0
            menu.terminate = { quits += 1 }
            var waiting = false
            menu.quitAwaitsAnswer = { waiting }
            func quitEntry() throws -> CommandPaletteEntry {
                let box = try #require(other.commandPaletteBox)
                return try #require(box.entries.first { $0.run == .system(.quit) })
            }

            // The quit asks about the file in the first window, and waits for the answer.
            waiting = true
            let asked = Task { await MainWindowController.confirmUnsavedFiles(in: first.window) }
            #expect(await waitUntil { first.frontAlert != nil })

            menu.toggleCommandPalette()
            let dimmed = try quitEntry()
            #expect(!dimmed.enabled)
            menu.runPaletteCommand(dimmed, in: other)
            #expect(quits == 0)
            other.commandPaletteBox?.onClose()
            #expect(await waitUntil { other.commandPaletteBox == nil })

            // Cancel: the quit is over, the file still edited, and the palette's Quit quits again.
            try #require(first.frontAlert?.buttons.first { $0.title == "Cancel" }).performClick(nil)
            #expect(await asked.value == false)
            waiting = false
            #expect(viewer.isDirty)
            menu.toggleCommandPalette()
            let enabled = try quitEntry()
            #expect(enabled.enabled)
            other.commandPaletteBox?.onRun(enabled)
            #expect(await waitUntil { quits == 1 })

            viewer.save()
            #expect(await waitUntil { !viewer.isDirty })
            await app.closeAll()
        }

        @Test func closesAndReopensTabsAndStepsThroughThem() async throws {
            let folder = try NativeApp.folders(prefix: "browsey-windows")
            defer { folder.remove() }
            let app = launch(folder)
            app.windows.openStartupWindows(folder: DiskPath(folder.path))
            let first = try #require(app.frontTab)
            #expect(await waitUntil { first.loaded })
            first.perform(.newTab)
            let group = try #require(first.group)
            try #require(await waitUntil { group.tabs.count == 2 })
            group.tabs[1].go(to: DiskPath(folder.appending("Sub").path))
            #expect(await waitUntil { group.tabs[1].folderPath.name == "Sub" })

            group.tabs[1].perform(.selectNextTab)
            #expect(await waitUntil { group.selected === first })
            first.perform(.selectPreviousTab)
            #expect(await waitUntil { group.selected === group.tabs[1] })

            // ⌘W on the tab on screen: the one on its left takes over, as it was last.
            group.tabs[1].perform(.closeTab)
            #expect(await waitUntil { group.tabs.count == 1 && group.selected === first })
            #expect(group.session.closedTabs.map(\.snapshot.currentPath) == [DiskPath(folder.appending("Sub").path)])

            // ⇧⌘T brings it back, at its folder, where it was in the row.
            first.perform(.reopenClosedTab)
            try #require(await waitUntil { group.tabs.count == 2 })
            #expect(group.tabs[1].folderPath == DiskPath(folder.appending("Sub").path))
            #expect(group.selected === group.tabs[1])

            await app.closeAll()
        }

        @Test func duplicatesATabWithItsHistoryRightAfterItAndInFrontButNoTabPastTheLimit() async throws {
            let folder = try NativeApp.folders(prefix: "browsey-windows")
            defer { folder.remove() }
            let app = launch(folder)
            var notices: [WindowNotice] = []
            app.windows.showNotice = { notice, _ in notices.append(notice) }
            app.windows.openStartupWindows(folder: DiskPath(folder.path))
            let first = try #require(app.frontTab)
            #expect(await waitUntil { first.loaded })
            first.go(to: DiskPath(folder.appending("Sub").path))
            #expect(await waitUntil { first.folderPath.name == "Sub" })
            first.perform(.newTab)
            let group = try #require(first.group)
            #expect(await waitUntil { group.tabs.count == 2 })
            group.select(first)
            #expect(await waitUntil { group.selected === first })

            // File › Duplicate Tab, from the menu, to the tab in front.
            let menu = app.menuBar()
            menu.router.focusedWindow = { first.window }
            menu.router.choose(itemID: AppCommand.duplicateTab.rawValue)
            try #require(await waitUntil { group.tabs.count == 3 })
            let copy = group.tabs[1]
            #expect(copy !== first)
            #expect(group.selected === copy)
            #expect(await waitUntil { copy.folderPath == DiskPath(folder.appending("Sub").path) })
            #expect(copy.snapshot.historyPaths == [DiskPath(folder.path), DiskPath(folder.appending("Sub").path)])
            #expect(copy.snapshot.historyIndex == 1)
            #expect(copy.treeRootPath == first.treeRootPath)
            #expect(copy.viewMode == first.viewMode)

            // No copy past the limit; a notice says why. A limit of 5 stands for the 25, which
            // PreferenceKeyTests checks.
            group.tabLimit = 5
            group.addTabs(Array(repeating: first.openTab, count: 120))
            #expect(group.tabs.count == group.tabLimit)
            copy.perform(.duplicateTab)
            #expect(group.tabs.count == group.tabLimit)
            #expect(notices == [.tabLimit])
            await app.closeAll()
        }

        @Test func tabsFollowAFolderRenamedOrMovedByAnyWindow() async throws {
            let folder = try NativeApp.folders(prefix: "browsey-windows")
            defer { folder.remove() }
            try FileManager.default.createDirectory(
                at: folder.appending("Sub/Deep"), withIntermediateDirectories: false)
            let app = launch(folder)
            app.windows.openStartupWindows(folder: DiskPath(folder.path))
            let first = try #require(app.frontTab)
            #expect(await waitUntil { first.loaded })
            first.perform(.newTab)
            let group = try #require(first.group)
            try #require(await waitUntil { group.tabs.count == 2 })
            let deep = group.tabs[1]
            deep.go(to: DiskPath(folder.appending("Sub").path))
            #expect(await waitUntil { deep.folderPath.name == "Sub" })
            deep.go(to: DiskPath(folder.appending("Sub/Deep").path))
            #expect(await waitUntil { deep.folderPath.name == "Deep" })
            group.select(first)
            #expect(await waitUntil { group.selected === first })
            // Another window, on the folder that moves.
            group.openNewWindow(from: first, path: DiskPath(folder.appending("Sub").path))
            #expect(await waitUntil { app.groupCount == 2 && app.frontTab?.loaded == true })
            let other = try #require(app.frontTab)
            #expect(await waitUntil { other.folderPath.name == "Sub" })

            try FileManager.default.moveItem(at: folder.appending("Sub"), to: folder.appending("Moved"))
            // Every window hears the operation's progress: nothing moves while it runs, and the tabs follow it once it
            // has finished.
            let rename = WriteOperationOutcome(
                action: .rename, mode: nil,
                items: [
                    WriteEffectItem(
                        sourcePath: DiskPath(folder.appending("Sub").path),
                        destinationPath: DiskPath(folder.appending("Moved").path))
                ])
            app.windows.writeOperationProgress(WriteOperationProgress(status: .running, result: rename))
            #expect(deep.folderPath == DiskPath(folder.appending("Sub/Deep").path))
            app.windows.writeOperationProgress(WriteOperationProgress(status: .completed, result: rename))

            // The tab in the background goes along, history and all, and reads its folder when it is shown.
            #expect(deep.folderPath == DiskPath(folder.appending("Moved/Deep").path))
            #expect(
                deep.snapshot.historyPaths
                    == [
                        folder.path, folder.appending("Moved").path, folder.appending("Moved/Deep").path,
                    ].map(DiskPath.init))
            #expect(deep.stale)
            // A tab elsewhere stays.
            #expect(first.folderPath == DiskPath(folder.path))
            // The other window's tab on screen reads the folder at its new place.
            #expect(await waitUntil { other.folderPath == DiskPath(folder.appending("Moved").path) })
            #expect(await waitUntil { other.window?.title == "Moved" })

            group.select(deep)
            #expect(await waitUntil { !deep.stale && group.selected === deep })
            #expect(await waitUntil { deep.window?.title == "Deep" })
            await app.closeAll()
        }

        /// A folder of `folder` that the windows take for a disk of its own.
        private func fakeDisk(_ app: NativeApp, _ folder: TemporaryDirectory) throws -> String {
            let disk = folder.appending("Disk")
            try FileManager.default.createDirectory(
                at: folder.appending("Disk/Inner"), withIntermediateDirectories: true)
            let diskPath = disk.path
            app.windows.home = DiskPath(folder.path)
            app.windows.volumeRoot = { path in
                path == DiskPath(diskPath) || path.string.hasPrefix(diskPath + "/")
                    ? DiskPath(diskPath) : ExplorerTabs.volumeRootPath(path)
            }
            return diskPath
        }

        @Test func tabsOnAnUnmountedDiskCloseAndAWindowAllOnItCloses() async throws {
            let folder = try NativeApp.folders(prefix: "browsey-windows")
            defer { folder.remove() }
            let app = launch(folder)
            let disk = try fakeDisk(app, folder)
            app.windows.openStartupWindows(folder: DiskPath(folder.path))
            let first = try #require(app.frontTab)
            #expect(await waitUntil { first.loaded })
            let group = try #require(first.group)
            group.openTab(path: DiskPath(disk), from: first)
            try #require(await waitUntil { group.tabs.count == 2 })
            group.openTab(path: DiskPath(disk + "/Inner"), from: group.tabs[1])
            #expect(await waitUntil { group.tabs.count == 3 && group.selected === group.tabs[2] })
            group.openNewWindow(from: first, path: DiskPath(disk))
            #expect(await waitUntil { app.groupCount == 2 })

            app.windows.disksUnmounted([DiskPath(disk)])

            // The window all on the disk closes; in the other the tabs on it close, and Reopen doesn't offer them.
            #expect(await waitUntil { app.groupCount == 1 && group.tabs.count == 1 })
            #expect(group.tabs.first === first)
            #expect(await waitUntil { group.selected === first })
            #expect(group.session.closedTabs.isEmpty)
            // Another disk's going leaves the window as it is.
            app.windows.disksUnmounted(["/Volumes/BrowseyNoSuchDisk"])
            #expect(group.tabs.count == 1)
            await app.closeAll()
        }

        @Test func anUnmountedDisksItemsComeOffTheClipboard() async throws {
            let folder = try NativeApp.folders(prefix: "browsey-windows")
            defer { folder.remove() }
            let app = launch(folder)
            let disk = try fakeDisk(app, folder)
            let clipboard = app.windows.clipboard
            let home = folder.appending("note.txt").path
            let copied = ClipboardRules.set(
                .copy, [disk + "/Inner", disk + "/Inner/a.txt", home].map(DiskPath.init), capturedAt: "t")
            clipboard.set(copied, from: nil)

            // Another disk's going leaves it as it is, even one whose name starts the same.
            app.windows.disksUnmounted(["/Volumes/BrowseyNoSuchDisk", DiskPath(disk + "2")])
            #expect(clipboard.contents == copied)

            // Only what was on the disk goes, and the rest is still the same copy.
            app.windows.disksUnmounted([DiskPath(disk)])
            #expect(clipboard.contents.sourcePaths == [DiskPath(home)])
            #expect(clipboard.contents.capturedAt == "t")

            // Nothing left of it empties the clipboard; of a cut, only what was on the disk goes, and the rest stays cut.
            clipboard.set(ClipboardRules.set(.copy, [disk + "/a.txt"].map(DiskPath.init), capturedAt: "u"), from: nil)
            app.windows.disksUnmounted([DiskPath(disk)])
            #expect(clipboard.contents == .empty)
            clipboard.set(
                ClipboardRules.set(.cut, [disk + "/a.txt", home].map(DiskPath.init), capturedAt: "v"), from: nil)
            app.windows.disksUnmounted([DiskPath(disk)])
            #expect(clipboard.contents.sourcePaths == [DiskPath(home)])
            #expect(clipboard.contents.mode == .cut)
        }

        @Test func tabsOnAnUnmountedDiskGoHomeWhileASheetIsOpen() async throws {
            let folder = try NativeApp.folders(prefix: "browsey-windows")
            defer { folder.remove() }
            let app = launch(folder)
            let disk = try fakeDisk(app, folder)
            app.windows.openStartupWindows(folder: DiskPath(disk))
            let first = try #require(app.frontTab)
            #expect(await waitUntil { first.loaded })
            let group = try #require(first.group)
            first.perform(.newTab)
            try #require(await waitUntil { group.tabs.count == 2 })
            let background = group.tabs[1]
            background.go(to: DiskPath(disk + "/Inner"))
            #expect(await waitUntil { background.folderPath.name == "Inner" })
            group.select(first)
            #expect(await waitUntil { group.selected === first })
            let window = try #require(first.window)
            let alert = NSAlert()
            alert.messageText = "Busy"
            alert.beginSheetModal(for: window, completionHandler: nil)
            #expect(await waitUntil { window.attachedSheet != nil })

            // While the sheet is open the tabs don't change, and Merge All Windows hears the window is busy.
            first.perform(.newTab)
            first.perform(.selectNextTab)
            first.perform(.closeTab)
            await settle()
            #expect(group.tabs.count == 2)
            #expect(group.selected === first)
            #expect(group.mergeAnswer.busy)
            #expect(group.mergeAnswer.tabs.map(\.path?.string) == [disk, disk + "/Inner"])

            app.windows.disksUnmounted([DiskPath(disk)])

            // The tabs stay; the one in the background goes Home, dropping what of its history was on the disk, and the
            // one on screen opens Home.
            #expect(group.tabs.count == 2)
            #expect(background.folderPath == DiskPath(folder.path))
            #expect(background.snapshot.historyPaths == [DiskPath(folder.path)])
            #expect(background.treeRootPath == DiskPath(folder.path))
            #expect(await waitUntil { first.folderPath == DiskPath(folder.path) })
            #expect(first.snapshot.historyPaths == [DiskPath(disk), DiskPath(folder.path)])
            window.endSheet(alert.window)
            #expect(await waitUntil { window.attachedSheet == nil })
            await app.closeAll()
        }

        @Test func aWaitingTabOnADiskThatDoesNotAnswerIsKeptWithoutWaitingForIt() {
            let held = DispatchSemaphore(value: 0)
            let kept = ScreenGeometry.keepsWaitingTabs(["/folder", "/file", "/stalled"], wait: 0.2) { path in
                switch path {
                case "/folder": return true
                // Answers only once let go, after the check has answered; a check that waited for it would hear
                // "not a folder" after 10 s.
                case "/stalled": return held.wait(timeout: .now() + 10) == .success
                default: return false
                }
            }
            held.signal()
            #expect(kept == [true, false, true])
        }

        // Waiting tabs on more folders of a stalled share than the blocking work runs at once: the check answers in its
        // wait all the same, keeping them, holds no more threads than that work may, and the looks still in line when
        // it answers are never begun.
        @Test func manyWaitingTabsOnAStalledShareHoldNoMoreThreadsThanBlockingWorkMay() async {
            let limit = BlockingWork.limit(for: .userInitiated)
            let begun = OSAllocatedUnfairLock(initialState: 0)
            let held = DispatchSemaphore(value: 0)
            let paths = (0..<(limit + 40)).map { "/Volumes/Stalled/folder \($0)" }
            let ended = OSAllocatedUnfairLock(initialState: false)
            let started = ContinuousClock.now
            let kept = ScreenGeometry.keepsWaitingTabs(
                paths.map(DiskPath.init), wait: 0.3,
                isFolder: { _ in
                    begun.withLock { $0 += 1 }
                    return held.wait(timeout: .now() + 10) == .success
                },
                looksEnded: { ended.withLock { $0 = true } })
            #expect(ContinuousClock.now - started < .seconds(2))
            #expect(kept == Array(repeating: true, count: paths.count))
            #expect(begun.withLock { $0 } <= limit)
            // Let go, the stalled looks end; those that were waiting their turn when the check answered stay unbegun.
            for _ in 0..<paths.count { held.signal() }
            #expect(await waitUntil { ended.withLock { $0 } })
            #expect(begun.withLock { $0 } <= limit)
        }

        // A restored tab waiting behind the front one, whose first pane's folder is gone and whose second pane showed a
        // file in the Viewer view following the first pane: it comes back on that pane alone, in the Viewer view on
        // the file, on its own selection, going back to the view it had before, its tree filtering as it did.
        @Test func aWaitingTabWhoseFirstFolderIsGoneComesBackOnItsSecondPanesViewer() async throws {
            let folder = try NativeApp.folders(prefix: "browsey-windows")
            defer { folder.remove() }
            let app = launch(folder)
            let sub = folder.appending("Sub").path
            let file = folder.appending("Sub/inside.txt").path
            var waiting = tab(folder.appending("Gone").path)
            waiting.secondPane = OpenPanePreference(
                path: DiskPath(sub), viewMode: .viewer, searchViewMode: .details, sortBy: .name, sortDirection: .asc,
                includeHidden: false, foldersFirst: true,
                viewer: ViewerPreference(follows: true, path: DiskPath(file), preview: true, before: .list))
            waiting.activePane = 1
            waiting.treeFilterMode = .contains
            let tabs = [tab(folder.path), waiting]
            add(
                app.store,
                StoredExplorerWindow(
                    id: "window-1",
                    bounds: StoredWindowState(x: nil, y: nil, width: 900, height: 600, maximized: false),
                    session: app.store.createWindowSession {
                        $0.openTabs = tabs
                        $0.activeTabIndex = 0
                    }))
            app.windows.openStartupWindows(folder: nil)
            #expect(await waitUntil { app.frontTab?.loaded == true })
            let group = try #require(app.frontTab?.group)
            try #require(group.tabs.count == 2)
            let restored = group.tabs[1]
            #expect(!restored.loaded)
            group.select(restored)
            #expect(await waitUntil { restored.loaded && restored.folderPath == DiskPath(sub) })
            let pane = restored.activePane
            #expect(restored.panes.count == 1)
            #expect(pane.shownViewMode == .viewer)
            #expect(pane.viewBeforeViewer == .list)
            let viewer = try #require(pane.viewer)
            let showsFile = { viewer.path.map { samePath($0, file) } == true && viewer.textView.string == "inside" }
            #expect(await waitUntil(showsFile), "\(String(describing: viewer.path))")
            #expect(!viewer.follows)
            #expect(restored.snapshot.treeFilterMode == .contains)
            await app.closeAll()
        }

        @Test func restoredTabsWaitUnreadUntilShownAndOnesWhoseFolderIsGoneAreDropped() async throws {
            let folder = try NativeApp.folders(prefix: "browsey-windows")
            defer { folder.remove() }
            let app = launch(folder)
            add(
                app.store,
                storedWindow(
                    app.store, "window-1",
                    [folder.path, folder.appending("Gone").path, folder.appending("Sub").path]))
            app.windows.openStartupWindows(folder: nil)
            #expect(await waitUntil { app.frontTab?.loaded == true })
            let front = try #require(app.frontTab)
            let group = try #require(front.group)
            try #require(
                group.tabs.map(\.folderPath) == [folder.path, folder.appending("Sub").path].map(DiskPath.init))
            #expect(front.folderPath == DiskPath(folder.path))
            let waiting = group.tabs[1]
            #expect(!waiting.loaded)
            group.select(waiting)
            #expect(await waitUntil { waiting.loaded && waiting.window?.title == "Sub" })
            await app.closeAll()
        }
    }
}
