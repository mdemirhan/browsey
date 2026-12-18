// Checks the folder tree's own icons: a Refresh drops those of symbolic links, so the tree draws them again
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

/// The notices counted, posted on the main thread where the test reads them.
private final class Posts: @unchecked Sendable {
    var count = 0
}

@MainActor
@Suite struct SidebarFolderIconsTests {
    // A link's icon is drawn from its original, whose tag may change elsewhere: a Refresh drops the tree's icon of it,
    // says so once, and the row asks for it again. A link the tree never drew is passed over, with nothing said.
    @Test func aRefreshDropsTheTreesIconsOfLinks() async throws {
        try await withTemporaryDirectory(prefix: "sidebar-links") { folder in
            let original = folder.appending("Original")
            try FileManager.default.createDirectory(at: original, withIntermediateDirectories: false)
            let link = folder.appending("Link").path
            try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: original.path)
            let neverDrawn = folder.appending("Never drawn").path
            let icons = SidebarFolderIcons(store: FileIconStore(pressure: MemoryPressure()))
            _ = icons.icon(path: DiskPath(link), alias: true) { _ in }
            #expect(await waitUntil { icons.icon(path: DiskPath(link), alias: true) { _ in } != nil })

            let posts = Posts()
            let observer = NotificationCenter.default.addObserver(
                forName: SidebarFolderIcons.linksForgotten, object: icons, queue: nil
            ) { _ in posts.count += 1 }
            defer { NotificationCenter.default.removeObserver(observer) }

            icons.forgetLinks([neverDrawn].map(DiskPath.init))
            #expect(posts.count == 0)
            icons.forgetLinks([link, neverDrawn].map(DiskPath.init))
            #expect(posts.count == 1)
            #expect(icons.icon(path: DiskPath(link), alias: true) { _ in } == nil)
            #expect(await waitUntil { icons.icon(path: DiskPath(link), alias: true) { _ in } != nil })
        }
    }
}
