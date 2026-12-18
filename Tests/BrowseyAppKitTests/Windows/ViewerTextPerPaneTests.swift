import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    /// How the viewer shows text (its size, Wrap Lines and Line Numbers) is each pane's, as the picture tools are:
    /// a pane that never chose starts with the last choice made in any pane, which is the app's,
    /// and a choice made in a pane is that pane's from then on and the app's, leaving the other pane's as it was.
    @MainActor
    @Suite struct ViewerTextPerPaneTests {
        private func real(_ harness: ExplorerHarness, _ name: String = "") -> String {
            let path = name.isEmpty ? harness.folder.path : harness.folder.path + "/" + name
            guard let resolved = realpath(path, nil) else { return path }
            defer { free(resolved) }
            return String(cString: resolved)
        }

        /// A tab on the harness's folder with two texts, read.
        private func tabWithTexts(_ harness: ExplorerHarness) async throws -> MainWindowController {
            for name in ["a.txt", "b.txt"] {
                try Data(String(repeating: "a long line of text ", count: 40).utf8)
                    .write(to: harness.folder.appending(name))
            }
            let tab = try await harness.open()
            tab.perform(.refreshOrApplySearchSort)
            #expect(await waitUntil { tab.activePane.content.listedEntry(at: DiskPath(real(harness, "b.txt"))) != nil })
            return tab
        }

        private func arrived(_ pane: BrowserPane) async {
            #expect(await waitUntil { pane.loaded && pane.hasShownFolder && !pane.isNavigating })
            await settle()
        }

        /// `name` shown in place of `pane`'s folder, its text read.
        private func view(
            _ name: String, in pane: BrowserPane, of tab: MainWindowController, _ harness: ExplorerHarness
        ) async throws -> ViewerController {
            tab.focusPane(pane)
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(real(harness, name))) != nil })
            pane.content.select(paths: [DiskPath(real(harness, name))])
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.path.map { samePath($0, real(harness, name)) } == true })
            #expect(await waitUntil { !viewer.textView.string.isEmpty })
            return viewer
        }

        /// What `viewer` shows of its text: its size, its lines wrapped, its line numbers.
        private func shown(_ viewer: ViewerController) -> ViewerTextLook {
            ViewerTextLook(
                fontSize: Double(viewer.textView.font?.pointSize ?? 0),
                wrapLines: viewer.textView.textContainer?.widthTracksTextView == true,
                lineNumbers: viewer.scrollView.rulersVisible)
        }

        // Bigger Text and Wrap Lines in one pane, Line Numbers in the other: each pane shows its own, and the app's
        // take each as chosen last.
        @Test func twoPanesShowTheirOwnSizeAndLines() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tabWithTexts(harness)
            let left = tab.activePane
            let right = tab.openSecondPane(at: DiskPath(real(harness)))
            await arrived(right)
            let leftViewer = try await view("a.txt", in: left, of: tab, harness)
            let rightViewer = try await view("b.txt", in: right, of: tab, harness)
            let first = ViewerTextLook()
            #expect(shown(leftViewer) == first && shown(rightViewer) == first)

            #expect(leftViewer.zoom(.zoomIn) && leftViewer.zoom(.zoomIn))
            #expect(leftViewer.runBarCommand(.viewerWrapLines))
            let leftLook = ViewerTextLook(fontSize: first.fontSize + 2, wrapLines: false, lineNumbers: true)
            #expect(left.viewSizes?.viewerText == leftLook && shown(leftViewer) == leftLook)
            #expect(right.viewSizes?.viewerText == first && shown(rightViewer) == first)
            #expect(tab.preferences.textViewerSettings.text == leftLook)

            // Line Numbers off on the right: the left keeps its own, the app's takes it with the left's size and wrap.
            #expect(rightViewer.runBarCommand(.viewerLineNumbers))
            let rightLook = ViewerTextLook(fontSize: first.fontSize, wrapLines: true, lineNumbers: false)
            #expect(right.viewSizes?.viewerText == rightLook && shown(rightViewer) == rightLook)
            #expect(left.viewSizes?.viewerText == leftLook && shown(leftViewer) == leftLook)
            #expect(
                tab.preferences.textViewerSettings.text
                    == ViewerTextLook(fontSize: 15, wrapLines: false, lineNumbers: false))

            // Default Text Size in the left: the right's size stays.
            #expect(leftViewer.zoom(.actualSize))
            #expect(left.viewSizes?.viewerText.fontSize == first.fontSize && shown(rightViewer) == rightLook)

            // A viewer opened again in a pane starts with the pane's, not the app's.
            #expect(await tab.closeViewer(in: right))
            let again = try await view("a.txt", in: right, of: tab, harness)
            #expect(shown(again) == rightLook)
        }

        // A new window's pane, which never chose, starts with the last choice made in any pane.
        @Test func aPaneThatNeverChoseStartsWithTheLastChoice() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tabWithTexts(harness)
            let viewer = try await view("a.txt", in: tab.activePane, of: tab, harness)
            #expect(viewer.zoom(.zoomOut))
            #expect(viewer.runBarCommand(.viewerLineNumbers))

            let fresh = try await harness.open()
            #expect(fresh !== tab)
            let there = try await view("b.txt", in: fresh.activePane, of: fresh, harness)
            #expect(shown(there) == ViewerTextLook(fontSize: 12, wrapLines: true, lineNumbers: false))
            fresh.window?.close()
        }

        // A pane opened as a copy of the active one, a new tab (⌘T) and the saved tab carry the pane's own.
        @Test func aPaneOpenedFromAnotherAndTheSavedTabCarryIt() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tabWithTexts(harness)
            let left = tab.activePane
            let viewer = try await view("a.txt", in: left, of: tab, harness)
            #expect(viewer.zoom(.zoomIn))
            #expect(viewer.runBarCommand(.viewerWrapLines))
            #expect(await tab.closeViewer(in: left))
            // The app's then changed, as another pane would: the left keeps its own.
            tab.updatePreferences { $0.textViewerSettings.text = ViewerTextLook() }
            let own = ViewerTextLook(fontSize: 14, wrapLines: false, lineNumbers: true)
            #expect(left.viewSizes?.viewerText == own)

            tab.focusPane(left)
            let right = tab.openSecondPane()
            await arrived(right)
            #expect(right.viewSizes?.viewerText == own)
            let rightViewer = try await view("b.txt", in: right, of: tab, harness)
            #expect(shown(rightViewer) == own)
            #expect(tab.openTab.viewSizes?.viewerText == own)
            #expect(tab.openTab.secondPane?.viewSizes?.viewerText == own)

            // ⌘T from the pane: the new tab's pane has its own, not the app's.
            #expect(await tab.closeViewer(in: right))
            let group = try #require(tab.group)
            group.openNewTab(from: tab)
            #expect(await waitUntil { group.tabs.count == 2 })
            let new = try #require(group.tabs.first { $0 !== tab })
            new.servicesOverride = tab.servicesOverride
            #expect(await waitUntil { new.panes.allSatisfy { $0.loaded && !$0.isNavigating } })
            #expect(new.activePane.viewSizes?.viewerText == own)
            let newViewer = try await view("a.txt", in: new.activePane, of: new, harness)
            #expect(shown(newViewer) == own)
            group.closeTab(new)
        }

        // A second pane closed with ⌘\ keeps its own for Tab View Options, which shows it where Two Panes would bring
        // it back.
        @Test func aClosedSecondPaneKeepsItsOwnForTabViews() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tabWithTexts(harness)
            let right = tab.openSecondPane(at: DiskPath(real(harness)))
            await arrived(right)
            let viewer = try await view("a.txt", in: right, of: tab, harness)
            #expect(viewer.zoom(.zoomIn))
            #expect(viewer.runBarCommand(.viewerLineNumbers))
            #expect(await tab.closeViewer(in: right))
            let own = ViewerTextLook(fontSize: 14, wrapLines: true, lineNumbers: false)
            #expect(right.viewSizes?.viewerText == own)
            tab.focusPane(tab.panes[0])
            tab.closeOtherPane()
            #expect(!tab.showsTwoPanes)
            #expect(tab.tabViewState.closedPane?.viewerText == own)
        }

        // Kept at quit and brought back at launch, each pane's own.
        @Test func eachPanesOwnComesBackAtLaunch() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await tabWithTexts(harness)
            let left = tab.activePane
            let right = tab.openSecondPane(at: DiskPath(real(harness)))
            await arrived(right)
            let viewer = try await view("a.txt", in: right, of: tab, harness)
            #expect(viewer.zoom(.zoomIn) && viewer.zoom(.zoomIn) && viewer.zoom(.zoomIn))
            #expect(viewer.runBarCommand(.viewerWrapLines))
            #expect(await tab.closeViewer(in: right))
            let rightLook = ViewerTextLook(fontSize: 16, wrapLines: false, lineNumbers: true)
            tab.updatePreferences { $0.textViewerSettings.text = ViewerTextLook(fontSize: 10) }
            #expect(left.viewSizes?.viewerText == ViewerTextLook() && right.viewSizes?.viewerText == rightLook)
            tab.group?.saveSession()
            harness.store.flush()

            let again = try ExplorerHarness(onScreen: false, startingAgainOn: harness.folder)
            again.windows.home = harness.windows.home
            let restored = try await again.openWhatWasKept()
            try #require(await waitUntil { restored.panes.count == 2 && restored.panes.allSatisfy(\.loaded) })
            #expect(restored.panes[0].viewSizes?.viewerText == ViewerTextLook())
            #expect(restored.panes[1].viewSizes?.viewerText == rightLook)
            #expect(restored.preferences.textViewerSettings.text == ViewerTextLook(fontSize: 10))
            let shownAgain = try await view("b.txt", in: restored.panes[1], of: restored, again)
            #expect(shown(shownAgain) == rightLook)
            for each in again.windows.allTabs { each.window?.close() }
            await settle()
            await harness.close()
        }
    }
}
