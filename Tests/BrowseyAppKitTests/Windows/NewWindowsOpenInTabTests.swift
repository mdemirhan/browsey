import AppKit
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    // Settings ▸ New windows and tabs open in, from a window: New Tab and New Window open on the folder it names, as a
    // folder opened in a new tab or window does; on the folder already shown, as Current Folder does.
    @MainActor
    @Suite struct NewWindowsOpenInTabTests {
        private func real(_ url: URL) -> String {
            guard let resolved = realpath(url.path, nil) else { return url.path }
            defer { free(resolved) }
            return String(cString: resolved)
        }

        private func opened(_ tab: MainWindowController, after count: Int) async throws -> MainWindowController {
            let group = try #require(tab.group)
            try #require(await waitUntil { group.tabs.count == count + 1 })
            let index = try #require(group.tabs.firstIndex { $0 === tab })
            try #require(group.tabs.indices.contains(index + 1))
            let new = group.tabs[index + 1]
            new.servicesOverride = tab.servicesOverride
            #expect(await waitUntil { new.activePane.firstReadFinished && !new.isNavigating })
            return new
        }

        @Test func newTabAndNewWindowOpenOnTheFolderItNames() async throws {
            let harness = try ExplorerHarness.windowless()
            let homeURL = harness.folder.appending("Home")
            try FileManager.default.createDirectory(at: homeURL, withIntermediateDirectories: true)
            try "x".write(to: harness.folder.appending("note.txt"), atomically: false, encoding: .utf8)
            let home = real(homeURL)
            harness.windows.home = DiskPath(home)
            let tab = try await harness.open()
            let shown = tab.activePane.shownFolderPath
            let group = try #require(tab.group)
            tab.updatePreferences { $0.newWindowsOpenIn = .home }

            group.openNewTab(from: tab)
            let new = try await opened(tab, after: 1)
            #expect(new.activePane.shownFolderPath == DiskPath(home))
            #expect(tab.activePane.shownFolderPath == shown)

            group.openNewWindow(from: tab, path: nil)
            let window = try #require(harness.windows.front as? MainWindowController)
            #expect(window.group !== group)
            window.servicesOverride = harness.services
            window.ensureLoaded()
            #expect(
                await waitUntil {
                    window.workspace.isReady && window.activePane.firstReadFinished && !window.isNavigating
                })
            #expect(window.activePane.shownFolderPath == DiskPath(home))

            // From the folder it names, a new tab is the copy Current Folder opens, its selection along.
            let note = real(harness.folder.appending("note.txt"))
            tab.updatePreferences {
                $0.newWindowsOpenIn = .other
                $0.newWindowsFolder = shown
            }
            tab.content.select(paths: [DiskPath(note)])
            group.openNewTab(from: tab)
            let copy = try await opened(tab, after: 2)
            #expect(copy.activePane.shownFolderPath == shown)
            #expect(copy.selectedPaths == [DiskPath(note)])
            await harness.close()
        }

        // A chosen folder that is gone (a disk not connected): New Tab opens Home, as New Window does, not the nearest
        // folder above it.
        @Test func newTabOnAGoneFolderOpensHome() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            let group = try #require(tab.group)
            tab.updatePreferences {
                $0.newWindowsOpenIn = .other
                $0.newWindowsFolder = "/Volumes/No Such Disk For Browsey Tests/Photos"
            }

            group.openNewTab(from: tab)
            let new = try await opened(tab, after: 1)
            #expect(new.activePane.shownFolderPath == DiskPath.home)
            #expect(!new.firstFolderGivesWayToHome)
            await harness.close()
        }
    }
}
