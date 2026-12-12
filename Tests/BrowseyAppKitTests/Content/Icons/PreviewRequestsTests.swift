// What the views that show previews ask for, and what they keep: the previews of the items a filter or a size change
// no longer shows taken back, a filter that checks no preview kept against its file again, and the shapes learned
// from previews kept for the reading of the folder, movies laid out 16:9 until theirs is known
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

/// Previews made of nothing, each of the shape its file's name asks for, answered only once the gate opens: what is
/// asked for, in order, and whether as a check of a preview kept (`knownVersion`), is written down as it is asked.
final class GatedPreviewProvider: ThumbnailProviding, @unchecked Sendable {
    struct Asked: Equatable {
        var name: String
        var isCheck: Bool
    }

    private let lock = NSLock()
    private var asked: [Asked] = []
    private var isOpen: Bool
    private var waiting: [CheckedContinuation<Void, Never>] = []
    /// The shape of each file's preview by its name, width over height; a square where none is given.
    private let shapes: [String: Double]

    init(open: Bool = false, shapes: [String: Double] = [:]) {
        isOpen = open
        self.shapes = shapes
    }

    var all: [Asked] { lock.withLock { asked } }
    var checks: Int { lock.withLock { asked.filter(\.isCheck).count } }

    func open() {
        let resumed = lock.withLock {
            isOpen = true
            defer { waiting = [] }
            return waiting
        }
        for waiter in resumed { waiter.resume() }
    }

    func response(path: String, size: Int, knownVersion: String?) async -> ThumbnailResponse {
        let name = (path as NSString).lastPathComponent
        let waits = lock.withLock {
            asked.append(Asked(name: name, isCheck: knownVersion != nil))
            return !isOpen
        }
        if waits {
            await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
                let now = lock.withLock {
                    if isOpen { return true }
                    waiting.append(waiter)
                    return false
                }
                if now { waiter.resume() }
            }
        }
        if knownVersion == "1" { return ThumbnailResponse(version: "1", unchanged: true, picture: nil) }
        let aspect = shapes[name] ?? 1
        let side = Double(size)
        let picture = ThumbnailPicture(
            image: NSImage(
                size: aspect >= 1
                    ? NSSize(width: side, height: side / aspect)
                    : NSSize(width: side * aspect, height: side)),
            isOpaque: true)
        return ThumbnailResponse(version: "1", unchanged: false, picture: picture)
    }
}

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct PreviewRequestsTests {
        /// A window on a folder of `names`, in `view`, its pane asking `provider` for its previews.
        private func open(
            _ harness: ExplorerHarness, _ names: [String], view: AppCommand, provider: GatedPreviewProvider
        ) async throws -> (MainWindowController, GridProbe, IconViewController) {
            let folder = try harness.makeFolder(named: "Requests", files: 0)
            for name in names { try Data("x".utf8).write(to: folder.appendingPathComponent(name)) }
            let tab = try await harness.open(folder.path)
            tab.perform(view)
            let probe = GridProbe(tab: tab)
            #expect(await waitUntil { tab.content.entries.count == names.count && probe.icons != nil })
            let pane = try #require(probe.icons)
            pane.storeForTests = ThumbnailStore(provider: provider, pressure: MemoryPressure())
            // Its items ask the test's store from now on.
            pane.reload(scrollToTop: true)
            harness.layout(tab)
            probe.layout()
            return (tab, probe, pane)
        }

        /// Files the view shows previews of: pictures in Icons, which shows previews only of some kinds, files with
        /// no header to read in the Previews view, which would read a picture's ahead of its preview.
        private func names(_ prefix: String, _ count: Int, for view: AppCommand = .viewAsPreviewRows) -> [String] {
            let ext = view == .viewAsIcons ? "png" : "bin"
            return (0..<count).map { String(format: "\(prefix)-%02d.\(ext)", $0) }
        }

        // MARK: Requests taken back

        // A filter typed a key at a time narrows the list through others on the way: the previews of the items those
        // showed, still waiting their turn, are taken back as the items leave, and none of them is made after. The
        // items no longer shown have taken back what they asked for; those shown again ask again.
        @Test(arguments: [AppCommand.viewAsPreviewRows, .viewAsPreviewGrid, .viewAsIcons])
        func previewsOfItemsAFilterTookOutAreNotMade(_ view: AppCommand) async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider()
            let all = names("a", 12, for: view) + names("b", 12, for: view)
            let (tab, probe, pane) = try await open(harness, all, view: view, provider: provider)
            #expect(await waitUntil { !provider.all.isEmpty })
            tab.content.setFilter("b")
            harness.layout(tab)
            probe.layout()
            tab.content.setFilter("b-1")
            harness.layout(tab)
            probe.layout()
            let askedBefore = provider.all.count
            let listed = Set(tab.content.entries.map(\.name))
            #expect(!listed.isEmpty && listed.count < 12 && listed.allSatisfy { $0.hasPrefix("b-") })
            let shown = Set(pane.collection.visibleItems().map(ObjectIdentifier.init))
            for item in pane.madeItems where !shown.contains(ObjectIdentifier(item)) {
                #expect((item as? GridItemView)?.stoppedAsking == true)
            }
            provider.open()
            #expect(await waitUntil { listed.allSatisfy { name in provider.all.contains { $0.name == name } } })
            try await Task.sleep(for: .milliseconds(200))
            let madeAfter = provider.all.dropFirst(askedBefore).map(\.name)
            #expect(madeAfter.allSatisfy { listed.contains($0) }, "made after the filter: \(madeAfter)")

            // The filter cleared: every item shown asks again, and gets its preview.
            tab.content.setFilter("")
            harness.layout(tab)
            probe.layout()
            let askingAgain = await waitUntil {
                probe.layout()
                return pane.collection.visibleItems().allSatisfy { ($0 as? GridItemView)?.stoppedAsking == false }
            }
            #expect(
                askingAgain,
                "stopped: \(pane.collection.visibleItems().filter { ($0 as? GridItemView)?.stoppedAsking == true }.compactMap { ($0 as? GridItemView)?.path })"
            )
            await harness.close()
        }

        // Another size makes the items again: those it no longer shows take back what they asked for.
        @Test func anotherSizeTakesBackTheRequestsOfTheItemsItDropped() async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider()
            let (tab, probe, pane) = try await open(
                harness, names("a", 40), view: .viewAsPreviewGrid, provider: provider)
            #expect(await waitUntil { !provider.all.isEmpty })
            for _ in 0..<4 { tab.perform(.increaseSize) }
            probe.layout()
            let shown = Set(pane.collection.visibleItems().map(ObjectIdentifier.init))
            #expect(pane.collection.visibleItems().count < 40)
            // AppKit keeps some of the items it no longer needs, ready for another place: those took theirs back.
            let dropped = pane.madeItems.filter { !shown.contains(ObjectIdentifier($0)) }
            #expect(dropped.allSatisfy { ($0 as? GridItemView)?.stoppedAsking == true })
            provider.open()
            await harness.close()
        }

        // A view switched to another lets its items go, and with them what they asked for: nothing waiting is made.
        @Test func anotherViewTakesBackWhatTheItemsAskedFor() async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider()
            let (tab, _, _) = try await open(harness, names("a", 30), view: .viewAsPreviewRows, provider: provider)
            #expect(await waitUntil { !provider.all.isEmpty })
            tab.perform(.viewAsDetails)
            #expect(await waitUntil { GridProbe(tab: tab).icons == nil })
            // Let go once the main loop turns, as a load under way is stopped.
            try await Task.sleep(for: .milliseconds(100))
            let askedBefore = provider.all.count
            provider.open()
            try await Task.sleep(for: .milliseconds(300))
            #expect(provider.all.count == askedBefore)
            await harness.close()
        }

        // MARK: Checks against the files

        // A filter typed, changed and cleared shows the same files: no preview kept is checked against its file
        // again. Refresh, and a folder that may have changed while its tab was away, check them as they are drawn.
        @Test(arguments: [AppCommand.viewAsPreviewRows, .viewAsIcons])
        func aFilterChecksNoPreviewAgainButANewReadingDoes(_ view: AppCommand) async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider(open: true)
            let all = names("a", 6, for: view) + names("b", 6, for: view)
            let (tab, probe, pane) = try await open(harness, all, view: view, provider: provider)
            func allShown() -> Bool {
                probe.layout()
                return pane.collection.visibleItems().count == tab.content.entries.count
                    && Set(provider.all.map(\.name)).isSuperset(of: tab.content.entries.map(\.name))
            }
            #expect(await waitUntil { allShown() })
            try await Task.sleep(for: .milliseconds(100))
            #expect(provider.checks == 0)
            for text in ["b", "b-0", "", "a", ""] {
                tab.content.setFilter(text)
                harness.layout(tab)
                probe.layout()
            }
            try await Task.sleep(for: .milliseconds(300))
            #expect(provider.checks == 0)

            // Its tab away and back: the next filter checks each preview it draws, once.
            tab.content.folderWasUnwatched()
            tab.content.setFilter("a")
            harness.layout(tab)
            probe.layout()
            let sixChecked = await waitUntil { provider.checks == 6 }
            #expect(sixChecked, "checks: \(provider.checks), asked: \(provider.all.filter(\.isCheck).map(\.name))")
            tab.content.setFilter("")
            harness.layout(tab)
            probe.layout()
            #expect(await waitUntil { provider.checks == 12 })
            tab.content.setFilter("b")
            harness.layout(tab)
            probe.layout()
            try await Task.sleep(for: .milliseconds(300))
            #expect(provider.checks == 12)

            tab.perform(.refreshOrApplySearchSort)
            #expect(await waitUntil { provider.checks > 12 })
            await harness.close()
        }

        // MARK: Shapes

        /// The shape Rows lays an item out at, width over height.
        private func laidOut(_ previews: PreviewsViewController, _ index: Int) -> Double {
            let places = previews.places
            guard let place = places.place(ofItem: index), let row = places.row(ofItem: index) else { return 0 }
            return place.width / places.rows[row].pictureHeight
        }

        // Movies are laid out 16:9 until their previews say otherwise, in Rows; a TypeScript file, which macOS takes
        // for a movie too, keeps its square. In Grid every place is a square.
        @Test func aMovieIsLaidOutWideUntilItsShapeIsKnown() async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider()
            let names = ["clip.mov", "phone.mp4", "code.ts", "notes.bin"]
            let (tab, probe, pane) = try await open(harness, names, view: .viewAsPreviewRows, provider: provider)
            let previews = try #require(pane as? PreviewsViewController)
            func index(_ name: String) throws -> Int {
                try #require(tab.content.entries.firstIndex { $0.name == name })
            }
            #expect(abs(laidOut(previews, try index("clip.mov")) - 16.0 / 9) < 0.05)
            #expect(abs(laidOut(previews, try index("phone.mp4")) - 16.0 / 9) < 0.05)
            #expect(abs(laidOut(previews, try index("code.ts")) - 1) < 0.05)
            #expect(abs(laidOut(previews, try index("notes.bin")) - 1) < 0.05)
            tab.perform(.viewAsPreviewGrid)
            probe.layout()
            let grid = previews.places
            for name in names {
                let place = try #require(grid.place(ofItem: try index(name)))
                #expect(abs(place.width - (grid.pictureRoom(ofItem: try index(name))?.height ?? 0)) < 1)
            }
            provider.open()
            await harness.close()
        }

        // A movie's shape learned from its preview stays while the folder's reading does: a filter that hides it and
        // is cleared lays it out at its shape at once, with no late move; read again, it takes its shape from the
        // preview kept; edited in place, its new preview's shape is taken.
        @Test func aMoviesShapeIsKeptAcrossFiltersAndReadings() async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider(open: true, shapes: ["phone.mov": 9.0 / 16])
            let names = ["phone.mov"] + self.names("a", 6)
            let (tab, probe, pane) = try await open(harness, names, view: .viewAsPreviewRows, provider: provider)
            let previews = try #require(pane as? PreviewsViewController)
            func movie() -> Int? { tab.content.entries.firstIndex { $0.name == "phone.mov" } }
            #expect(
                await waitUntil {
                    probe.layout()
                    return movie().map { abs(laidOut(previews, $0) - 9.0 / 16) < 0.05 } ?? false
                })
            let moves = previews.lateLayouts
            tab.content.setFilter("a")
            harness.layout(tab)
            probe.layout()
            tab.content.setFilter("")
            harness.layout(tab)
            probe.layout()
            let index = try #require(movie())
            #expect(abs(laidOut(previews, index) - 9.0 / 16) < 0.05, "laid out at its shape at once")
            try await Task.sleep(for: .milliseconds(300))
            probe.layout()
            #expect(previews.lateLayouts == moves)
            #expect(abs(laidOut(previews, index) - 9.0 / 16) < 0.05)

            // Refresh checks it against its file, found as it was: nothing moves.
            tab.perform(.refreshOrApplySearchSort)
            #expect(await waitUntil { provider.checks > 0 })
            try await Task.sleep(for: .milliseconds(300))
            probe.layout()
            #expect(abs(laidOut(previews, try #require(movie())) - 9.0 / 16) < 0.05)
            #expect(previews.lateLayouts == moves)

            // Another reading (a new order): the shapes learned go, and the movie's comes from its preview kept, before
            // any is asked for.
            tab.content.folderWasUnwatched()
            previews.reload(scrollToTop: false)
            probe.layout()
            #expect(abs(laidOut(previews, try #require(movie())) - 9.0 / 16) < 0.05)
            await harness.close()
        }

        // A movie whose preview comes in another shape than the one kept (its file changed), or none at all, is laid
        // out by what it shows now.
        @Test func aMovieTakesTheShapeOfItsLatestPreview() async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider(open: true, shapes: ["film.mov": 2.39])
            let names = ["film.mov"] + self.names("a", 5)
            let (tab, probe, pane) = try await open(harness, names, view: .viewAsPreviewRows, provider: provider)
            let previews = try #require(pane as? PreviewsViewController)
            let index = try #require(tab.content.entries.firstIndex { $0.name == "film.mov" })
            let key = DiskPath(tab.content.entries[index].path)
            // Wider than its 16:9 place: drawn whole inside it until the next layout.
            #expect(await waitUntil { previews.places.aspect(ofItem: index).map { abs($0 - 2.39) < 0.01 } ?? false })
            previews.pictureShapeKnown(of: key, size: NSSize(width: 90, height: 160))
            #expect(await waitUntil { abs(laidOut(previews, index) - 9.0 / 16) < 0.05 })
            // None now: laid out 16:9 again.
            previews.pictureShapeUnknown(of: key)
            #expect(await waitUntil { abs(laidOut(previews, index) - 16.0 / 9) < 0.05 })
            _ = probe
            await harness.close()
        }
    }
}
