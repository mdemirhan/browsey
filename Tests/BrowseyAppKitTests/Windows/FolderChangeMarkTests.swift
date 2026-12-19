// A change of the folder on screen, applied, is marked for a measured run (scripts/stalls.sh), in a debug build
#if DEBUG
    import AppKit
    import BrowseyFoundation
    import BrowseyTestSupport
    import Foundation
    import Testing

    @testable import BrowseyAppKit

    extension ExplorerWindowlessTests {
        @MainActor
        @Suite struct FolderChangeMarkTests {
            // Each change applied to the folder on screen is marked once it is shown: which folder, how many items its read
            // found, and how many items the change named, when it named them.
            @Test func eachFolderChangeAppliedIsMarked() async throws {
                let harness = try ExplorerHarness.windowless()
                let tab = try await harness.open()
                let folder = try #require(tab.shownFolderPath)
                let listed = tab.content.entries.count
                var marked: [[String: any Sendable]] = []
                BrowserPane.markChangeApplied = { marked.append($0) }

                tab.activePane.reload(changedPaths: [folder.appending("note.txt")])
                #expect(await waitUntil { marked.contains { $0["named"] as? Int == 1 } })
                let named = try #require(marked.first { $0["named"] as? Int == 1 })
                #expect(named["folder"] as? String == folder.name)
                #expect(named["items"] as? Int == listed)

                // A change that names nothing (the whole folder read again) is marked without a count of named items.
                marked = []
                tab.activePane.reload(changedPaths: nil)
                #expect(await waitUntil { !marked.isEmpty })
                #expect(marked.allSatisfy { $0["named"] == nil && $0["folder"] as? String == folder.name })
                await harness.close()
            }
        }
    }
#endif
