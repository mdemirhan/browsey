// A closed explorer window is freed: its tab, window and views go, and with them their observers of the app's state
import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor @Suite struct ClosedWindowTests {
        /// What a window closed by the user leaves behind: nothing. A tab kept alive keeps its sidebar's watch of the
        /// disks, its folder's and its window's observers, and every later window pays for them.
        @Test func aClosedWindowIsFreedWithItsTabAndViews() async throws {
            let harness = try ExplorerHarness.windowless()
            weak var tab: MainWindowController?
            weak var window: NSWindow?
            weak var group: ExplorerTabGroup?
            weak var sidebar: SidebarViewController?
            weak var content: ContentPaneController?
            weak var workspace: WorkspaceView?
            do {
                let opened = try await harness.open()
                tab = opened
                window = opened.window
                group = opened.group
                sidebar = opened.sidebarController
                content = opened.content
                workspace = opened.workspace
            }
            #expect(tab != nil && window != nil && group != nil)
            await harness.close()
            let freed = await waitUntil {
                tab == nil && window == nil && group == nil && sidebar == nil && content == nil && workspace == nil
            }
            #expect(freed)
            let tabFreed = tab == nil
            let windowFreed = window == nil
            let groupFreed = group == nil
            let sidebarFreed = sidebar == nil
            let contentFreed = content == nil
            let workspaceFreed = workspace == nil
            #expect(tabFreed)
            #expect(windowFreed)
            #expect(groupFreed)
            #expect(sidebarFreed)
            #expect(contentFreed)
            #expect(workspaceFreed)
        }

        /// A window opened from a window view is freed too once closed, with its tabs and views: what waits for it to be
        /// shown (its size, full screen) holds it no longer.
        @Test func aClosedWindowOfAWindowViewIsFreed() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let kept = TabViewKeeps(panes: 1, pane: PaneKeeps(folder: DiskPath(harness.folder.appending("Beta").path)))
            tab.updatePreferences {
                $0.windowViews = [WindowView(id: "w1", name: "Work", tabs: [.own(kept), .plain], sizing: .fullScreen)]
            }
            weak var group: ExplorerTabGroup?
            weak var front: MainWindowController?
            weak var other: MainWindowController?
            weak var content: ContentPaneController?
            do {
                harness.windows.openWindowView(id: "w1")
                try #require(await waitUntil { harness.windows.count == 2 })
                let opened = try #require(harness.windows.newestGroup)
                group = opened
                front = opened.tabs[0]
                other = opened.tabs[1]
                content = opened.tabs[0].content
                #expect(await waitUntil { opened.tabs[0].loaded && !opened.tabs[0].isNavigating })
                opened.close()
            }
            #expect(await waitUntil { harness.windows.count == 1 })
            let freed = await waitUntil { group == nil && front == nil && other == nil && content == nil }
            #expect(freed)
            let groupFreed = group == nil
            let tabsFreed = front == nil && other == nil
            let contentFreed = content == nil
            #expect(groupFreed)
            #expect(tabsFreed)
            #expect(contentFreed)
        }
    }
}
