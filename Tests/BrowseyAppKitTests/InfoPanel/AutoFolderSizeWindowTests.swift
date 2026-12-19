// Checks which folders a window measures by itself under each choice of Settings → General ▸ Calculate folder sizes
// automatically: with the Info panel open or closed, Get Info's item, search results, and a tab not yet shown
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct AutoFolderSizeWindowTests {
        /// The harness's folder (Alpha, Beta, Gamma, note.txt) as the tab spells it.
        private func folder(_ harness: ExplorerHarness) -> String {
            guard let resolved = realpath(harness.folder.path, nil) else { return harness.folder.path }
            defer { free(resolved) }
            return String(cString: resolved)
        }

        /// A tab's controller, the folder above the harness's taken as the home folder, so its folders are measured
        /// by themselves, under `mode`.
        private func measuring(
            _ tab: MainWindowController, _ harness: ExplorerHarness, _ mode: AutoFolderSizeMode
        ) throws -> InfoController {
            let info = try #require(tab.infoController)
            info.homePath = DiskPath((folder(harness) as NSString).deletingLastPathComponent)
            tab.updatePreferences { $0.autoFolderSizeMode = mode }
            info.update()
            return info
        }

        private func path(_ name: String, in tab: MainWindowController) -> String {
            tab.content.entries.first { $0.name == name }?.path.string ?? ""
        }

        // With Info Panel measures with the panel open only; Always, closed too, the folder selected,
        // the folder on screen with nothing selected, or the folders among several from the top down; Never, neither.
        @Test func eachChoiceMeasuresWhereItSays() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            let info = try measuring(tab, harness, .infoPanel)
            let alpha = path("Alpha", in: tab)
            let gamma = path("Gamma", in: tab)
            tab.content.select(paths: [DiskPath(alpha)])
            #expect(!tab.panels.propertiesOpen)
            info.update()
            #expect(info.auto.paths.isEmpty)
            tab.perform(.toggleInfoPanel)
            #expect(await waitUntil { info.auto.paths == [alpha].map(DiskPath.init) })
            tab.updatePreferences { $0.autoFolderSizeMode = .never }
            #expect(await waitUntil { info.auto.paths.isEmpty })
            tab.perform(.toggleInfoPanel)
            #expect(await waitUntil { !tab.panels.propertiesOpen })
            tab.updatePreferences { $0.autoFolderSizeMode = .always }
            #expect(await waitUntil { info.auto.paths == [alpha].map(DiskPath.init) })
            #expect(await waitUntil { (tab.folderSizes.cachedEntry(DiskPath(alpha)) ?? .idle) != .idle })
            tab.content.select(paths: [])
            #expect(await waitUntil { info.auto.paths == [tab.folderPath] })
            tab.content.select(paths: [gamma, path("note.txt", in: tab), alpha].map(DiskPath.init))
            #expect(await waitUntil { info.auto.paths == [alpha, gamma].map(DiskPath.init) })
            await harness.close()
        }

        // Two panes, the panel closed, Always: only the active pane's folders are measured, and they follow the pane
        // made active.
        @Test func onlyTheActivePanesFoldersAreMeasured() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            let info = try measuring(tab, harness, .always)
            let left = tab.activePane
            let alpha = path("Alpha", in: tab)
            left.content.select(paths: [DiskPath(alpha)])
            #expect(await waitUntil { info.auto.paths == [alpha].map(DiskPath.init) })
            let right = tab.openSecondPane(at: DiskPath(harness.folder.appending("Beta").path))
            #expect(await waitUntil { right.loaded && right.hasShownFolder && !right.isNavigating })
            tab.activate(right)
            #expect(await waitUntil { tab.activePane === right })
            #expect(await waitUntil { info.auto.paths == [right.content.folderPath].compactMap { $0 } })
            tab.activate(left)
            #expect(await waitUntil { info.auto.paths == [alpha].map(DiskPath.init) })
            await harness.close()
        }

        // Get Info's item is measured while the panel shows it; with the panel closed the selection is, as the status
        // bar shows it, and the item is kept for the panel's return.
        @Test func getInfosItemIsLeftWithThePanelClosed() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            let info = try measuring(tab, harness, .always)
            let alpha = path("Alpha", in: tab)
            let beta = path("Beta", in: tab)
            tab.content.select(paths: [DiskPath(alpha)])
            info.showInfo(for: DiskPath(beta))
            #expect(await waitUntil { info.auto.paths == [beta].map(DiskPath.init) })
            tab.perform(.toggleInfoPanel)
            #expect(await waitUntil { !tab.panels.propertiesOpen })
            #expect(await waitUntil { info.auto.paths == [alpha].map(DiskPath.init) })
            #expect(info.targetOverride == DiskPath(beta))
            await harness.close()
        }

        // Over search results with nothing selected, the panel closed, the folder searched isn't measured: the status
        // bar shows no size there, nor a way to stop it. A folder selected among the results is.
        @Test func searchResultsMeasureOnlyTheFoldersSelected() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, _) = try await harness.openList()
            let engine = FakeSearchEngine()
            let timers = TestTimers()
            tab.search.session.engine = engine
            tab.search.session.timers = timers
            let info = try measuring(tab, harness, .always)
            #expect(await waitUntil { info.auto.paths == [tab.folderPath] })
            engine.finds = { _ in (["Alpha/", "note.txt"], false, false) }
            let field = try #require(tab.searchField)
            field.stringValue = "al"
            tab.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
            timers.advance(0.4)
            #expect(await waitUntil { tab.content.searchDisplay != nil && !tab.content.entries.isEmpty })
            #expect(await waitUntil { info.auto.paths.isEmpty })
            let alpha = path("Alpha", in: tab)
            tab.content.select(paths: [DiskPath(alpha)])
            #expect(await waitUntil { info.auto.paths == [alpha].map(DiskPath.init) })
            await harness.close()
        }

        // A tab not yet shown (restored at launch, or merged in, waiting unread) measures nothing by itself, though no
        // tab is in front of it yet and its panel is open: once its folder is read, it does.
        @Test func aTabNotYetShownMeasuresNothing() async throws {
            let harness = try ExplorerHarness.windowless()
            let startup = StartupTab(
                path: DiskPath(folder(harness)), rootPath: DiskPath(folder(harness)), favoritePath: nil,
                viewMode: .details,
                searchViewMode: .details, sortBy: .name, sortDirection: .asc, includeHidden: false, foldersFirst: true,
                favoritesExpanded: true, locationsExpanded: true)
            let tab = MainWindowController(tab: startup, loadNow: false)
            tab.servicesOverride = harness.services
            // The panel open, as a window restored with it: it describes the folder before it is read.
            tab.updatePreferences { $0.propertiesOpen = true }
            let info = try measuring(tab, harness, .infoPanel)
            #expect(!tab.loaded)
            #expect(tab.panels.propertiesOpen)
            #expect(info.auto.paths.isEmpty)
            // Nor does its panel ask about the folder.
            #expect(info.propertiesLoad.requests == 0)
            tab.ensureLoaded()
            #expect(await waitUntil { info.auto.paths == [folder(harness)].map(DiskPath.init) })
            #expect(info.propertiesLoad.requests > 0)
            tab.window?.close()
            await harness.close()
        }
    }
}
