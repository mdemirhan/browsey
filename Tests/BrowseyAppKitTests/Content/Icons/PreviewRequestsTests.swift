// What the views that show previews ask for, and what they keep: the previews of the items a filter or a size change
// no longer shows taken back, a filter that checks no preview kept against its file again, and the shapes learned
// from previews kept for the reading of the folder, movies laid out 16:9 until theirs is known
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

/// Previews made of nothing, each of the shape its file's name is given, answered only once the gate opens: what is
/// asked for, in order, and whether as a check of a preview kept (`knownVersion`), is written down as it is asked. A
/// file's shape changed, or taken away (no preview), is a new version of it, which its next check finds.
final class GatedPreviewProvider: ThumbnailProviding, @unchecked Sendable {
    struct Asked: Equatable {
        var name: String
        var isCheck: Bool
    }

    private let lock = NSLock()
    private var asked: [Asked] = []
    private var isOpen: Bool
    private var waiting: [CheckedContinuation<Void, Never>] = []
    /// Each file's preview's shape by its name, width over height, a square where none is given; `.some(nil)`: none.
    private var shapes: [String: Double?]
    private var versions: [String: Int] = [:]

    init(open: Bool = false, shapes: [String: Double] = [:]) {
        isOpen = open
        self.shapes = shapes.mapValues { $0 }
    }

    var all: [Asked] { lock.withLock { asked } }
    var checks: Int { lock.withLock { asked.filter(\.isCheck).count } }

    /// The file's preview is of `shape` from now on, nil for none: another version of the file.
    func change(_ name: String, to shape: Double?) {
        lock.withLock {
            shapes[name] = .some(shape)
            versions[name, default: 1] += 1
        }
    }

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
        let (version, shape) = lock.withLock { ("\(versions[name] ?? 1)", shapes[name] ?? .some(1)) }
        if knownVersion == version { return ThumbnailResponse(version: version, unchanged: true, picture: nil) }
        guard let aspect = shape else { return ThumbnailResponse(version: version, unchanged: false, picture: nil) }
        let side = Double(size)
        let picture = ThumbnailPicture(
            image: NSImage(
                size: aspect >= 1
                    ? NSSize(width: side, height: side / aspect) : NSSize(width: side * aspect, height: side)),
            isOpaque: true)
        return ThumbnailResponse(version: version, unchanged: false, picture: picture)
    }
}

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct PreviewRequestsTests {
        /// A window on a folder of `names`, in `view`, its pane asking `store` (the test's, kept by the test) for its
        /// previews.
        private func open(
            _ harness: ExplorerHarness, _ names: [String], view: AppCommand, store: ThumbnailStore
        ) async throws -> (MainWindowController, GridProbe, IconViewController) {
            let folder = try harness.makeFolder(named: "Requests", files: 0)
            for name in names { try Data("x".utf8).write(to: folder.appendingPathComponent(name)) }
            let tab = try await harness.open(folder.path)
            tab.perform(view)
            let probe = GridProbe(tab: tab)
            #expect(await waitUntil { tab.content.entries.count == names.count && probe.icons != nil })
            let pane = try #require(probe.icons)
            pane.storeForTests = store
            // Its items ask the test's store from now on.
            pane.reload(scrollToTop: true)
            harness.layout(tab)
            probe.layout()
            return (tab, probe, pane)
        }

        private func store(_ provider: GatedPreviewProvider) -> ThumbnailStore {
            ThumbnailStore(provider: provider, pressure: MemoryPressure())
        }

        /// Files the view shows previews of, named so that no filter used here matches another prefix's: pictures in
        /// Icons, which shows previews only of some kinds; files with no header to read in the Previews view, which
        /// would read a picture's ahead of its preview.
        private func names(_ prefix: String, _ count: Int, for view: AppCommand = .viewAsPreviewRows) -> [String] {
            let ext = view == .viewAsIcons ? "png" : "dat"
            return (0..<count).map { String(format: "\(prefix)-%02d.\(ext)", $0) }
        }

        private func filter(_ text: String, _ tab: MainWindowController, _ harness: ExplorerHarness, _ probe: GridProbe)
        {
            tab.content.setFilter(text)
            harness.layout(tab)
            probe.layout()
        }

        /// The items made and kept that the collection doesn't show.
        private func notShown(_ pane: IconViewController) -> [NSCollectionViewItem] {
            let shown = Set(pane.collection.visibleItems().map(ObjectIdentifier.init))
            return pane.madeItems.filter { !shown.contains(ObjectIdentifier($0)) }
        }

        // MARK: Requests taken back

        // A filter typed a key at a time narrows the list through others on the way: the previews of the items those
        // showed, still waiting their turn, are taken back as the items leave, and none of them is made after. The
        // items no longer shown have taken back what they asked for; cleared, every item shown asks again and has its
        // preview.
        @Test(arguments: [AppCommand.viewAsPreviewRows, .viewAsPreviewGrid, .viewAsIcons])
        func previewsOfItemsAFilterTookOutAreNotMade(_ view: AppCommand) async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider()
            let store = store(provider)
            let all = names("x", 12, for: view) + names("y", 12, for: view)
            let (tab, probe, pane) = try await open(harness, all, view: view, store: store)
            #expect(await waitUntil { !provider.all.isEmpty })
            filter("y", tab, harness, probe)
            #expect(tab.content.entries.count == 12)
            filter("y-1", tab, harness, probe)
            let askedBefore = provider.all.count
            let listed = Set(tab.content.entries.map(\.name))
            #expect(!listed.isEmpty && listed.count < 12 && listed.allSatisfy { $0.hasPrefix("y-") })
            let dropped = notShown(pane)
            #expect(!dropped.isEmpty)
            #expect(dropped.allSatisfy { ($0 as? GridItemView)?.stoppedAsking == true })
            provider.open()
            #expect(
                await waitUntil {
                    listed.allSatisfy { name in provider.all.contains { $0.name == name } } && !store.hasPendingLoads
                })
            await drainMainQueue()
            let madeAfter = provider.all.dropFirst(askedBefore).map(\.name)
            #expect(madeAfter.allSatisfy { listed.contains($0) }, "made after the filter: \(madeAfter)")

            filter("", tab, harness, probe)
            #expect(
                await waitUntil {
                    probe.layout()
                    return !pane.collection.visibleItems().isEmpty
                        && pane.collection.visibleItems().allSatisfy {
                            ($0 as? GridItemView)?.stoppedAsking == false
                        }
                })
            if view != .viewAsIcons {
                #expect(
                    await waitUntil {
                        probe.layout()
                        let items = probe.previewItems.values
                        return !items.isEmpty && items.allSatisfy { $0.picture.image != nil }
                    })
            }
            await harness.close()
        }

        // Another size makes the items again: those it no longer shows take back what they asked for.
        @Test func anotherSizeTakesBackTheRequestsOfTheItemsItDropped() async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider()
            let store = store(provider)
            let (tab, probe, pane) = try await open(
                harness, names("x", 40), view: .viewAsPreviewGrid, store: store)
            #expect(await waitUntil { !provider.all.isEmpty })
            let shownBefore = pane.collection.visibleItems().count
            for _ in 0..<4 { tab.perform(.increaseSize) }
            probe.layout()
            #expect(pane.collection.visibleItems().count < shownBefore)
            let dropped = notShown(pane)
            #expect(!dropped.isEmpty)
            #expect(dropped.allSatisfy { ($0 as? GridItemView)?.stoppedAsking == true })
            provider.open()
            await harness.close()
        }

        // Items scrolled away take back what they asked for: scrolled to the end of a long folder before any preview
        // came, none is made for the files at its top, which no longer show; scrolled back to, they ask again and have
        // their previews.
        @Test func itemsScrolledAwayAskAgainWhenScrolledBackTo() async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider()
            let store = store(provider)
            let names = self.names("x", 300)
            let (tab, probe, pane) = try await open(harness, names, view: .viewAsPreviewGrid, store: store)
            let previews = try #require(pane as? PreviewsViewController)
            #expect(await waitUntil { !provider.all.isEmpty })
            let top = Set(pane.collection.visibleItems().compactMap { ($0 as? GridItemView)?.path })
            #expect(!top.isEmpty)
            previews.scrollClamped(to: NSPoint(x: 0, y: previews.places.contentHeight))
            probe.layout()
            // Taken back once the main loop turns, as a load under way is stopped.
            await drainMainQueue()
            let askedBefore = provider.all.count
            provider.open()
            #expect(
                await waitUntil {
                    probe.layout()
                    let items = probe.previewItems.values
                    return !items.isEmpty && items.allSatisfy { $0.picture.image != nil } && !store.hasPendingLoads
                })
            await drainMainQueue()
            let topNames = Set(top.map { ($0 as NSString).lastPathComponent })
            let madeAfter = provider.all.dropFirst(askedBefore).map(\.name)
            #expect(
                madeAfter.allSatisfy { !topNames.contains($0) },
                "made for the top: \(madeAfter.filter { topNames.contains($0) })")

            previews.scrollClamped(to: .zero)
            probe.layout()
            #expect(
                await waitUntil {
                    probe.layout()
                    let items = probe.previewItems.values
                    return !items.isEmpty && items.allSatisfy { $0.picture.image != nil }
                })
            _ = tab
            await harness.close()
        }

        // A view switched to another lets its items go, and with them what they asked for: nothing waiting is made.
        @Test func anotherViewTakesBackWhatTheItemsAskedFor() async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider()
            let store = store(provider)
            let (tab, _, _) = try await open(harness, names("x", 30), view: .viewAsPreviewRows, store: store)
            #expect(await waitUntil { !provider.all.isEmpty })
            tab.perform(.viewAsDetails)
            #expect(await waitUntil { GridProbe(tab: tab).icons == nil })
            // Let go once the main loop turns, as a load under way is stopped.
            await drainMainQueue()
            let askedBefore = provider.all.count
            provider.open()
            #expect(await waitUntil { !store.hasPendingLoads })
            await drainMainQueue()
            #expect(provider.all.count == askedBefore)
            withExtendedLifetime(store) {}
            await harness.close()
        }

        // MARK: Checks against the files

        // A filter typed, changed and cleared shows the same files: the pane keeps its listing, and no preview kept is
        // checked against its file again. A folder that may have changed while its tab was away gets another, which the
        // next drawing checks each preview for, once; Refresh checks them again.
        @Test(arguments: [AppCommand.viewAsPreviewRows, .viewAsIcons])
        func aFilterChecksNoPreviewAgainButANewReadingDoes(_ view: AppCommand) async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider(open: true)
            let store = store(provider)
            let all = names("x", 6, for: view) + names("y", 6, for: view)
            let (tab, probe, pane) = try await open(harness, all, view: view, store: store)
            func allShown() -> Bool {
                probe.layout()
                return pane.collection.visibleItems().count == tab.content.entries.count
                    && Set(provider.all.map(\.name)).isSuperset(of: tab.content.entries.map(\.name))
            }
            #expect(await waitUntil { allShown() && !store.hasPendingLoads })
            await drainMainQueue()
            #expect(provider.checks == 0)
            let listing = pane.listing
            for text in ["y", "y-0", "", "x", ""] { filter(text, tab, harness, probe) }
            #expect(await waitUntil { !store.hasPendingLoads })
            await drainMainQueue()
            #expect(provider.checks == 0)
            #expect(pane.listing === listing)

            // Its tab away and back: the next filter checks each preview it draws, once.
            tab.content.folderWasUnwatched()
            #expect(pane.listing !== listing)
            filter("x", tab, harness, probe)
            let sixChecked = await waitUntil { provider.checks == 6 }
            #expect(sixChecked, "checks: \(provider.checks)")
            filter("", tab, harness, probe)
            #expect(await waitUntil { provider.checks == 12 })
            filter("y", tab, harness, probe)
            #expect(await waitUntil { !store.hasPendingLoads })
            await drainMainQueue()
            #expect(provider.checks == 12)

            tab.perform(.refreshOrApplySearchSort)
            #expect(await waitUntil { provider.checks > 12 })
            await harness.close()
        }

        // A tab come back whose folder changed while it was away takes a new reading, however the list is drawn: read
        // again with one file put in, which only puts its item in (no list drawn whole), the pane is on the new
        // reading, whose previews it checks as it draws them.
        @Test func aTabComeBackTakesANewReadingThoughAFileIsOnlyPutIn() async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider(open: true)
            let store = store(provider)
            let all = names("x", 6)
            let (tab, probe, pane) = try await open(harness, all, view: .viewAsPreviewRows, store: store)
            #expect(await waitUntil { Set(provider.all.map(\.name)).isSuperset(of: all) })
            let listing = pane.listing
            tab.content.folderWasUnwatched()
            let folder = URL(fileURLWithPath: tab.content.folderPath)
            try Data("x".utf8).write(to: folder.appendingPathComponent("x-99.dat"))
            let redraws = tab.content.wholeRedraws
            tab.perform(.refreshOrApplySearchSort)
            #expect(await waitUntil { tab.content.entries.count == 7 })
            #expect(tab.content.wholeRedraws == redraws)
            probe.layout()
            #expect(pane.listing !== listing)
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
            let store = store(provider)
            let names = ["clip.mov", "phone.mp4", "code.ts", "notes.dat"]
            let (tab, probe, pane) = try await open(harness, names, view: .viewAsPreviewRows, store: store)
            let previews = try #require(pane as? PreviewsViewController)
            func index(_ name: String) throws -> Int {
                try #require(tab.content.entries.firstIndex { $0.name == name })
            }
            #expect(abs(laidOut(previews, try index("clip.mov")) - 16.0 / 9) < 0.05)
            #expect(abs(laidOut(previews, try index("phone.mp4")) - 16.0 / 9) < 0.05)
            #expect(abs(laidOut(previews, try index("code.ts")) - 1) < 0.05)
            #expect(abs(laidOut(previews, try index("notes.dat")) - 1) < 0.05)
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

        // A movie's shape learned from its preview (one whose header says none) stays while the folder's reading does:
        // a filter that hides it and is cleared lays it out at its shape at once, with no late shape to take in; Refresh, finding it as it was, moves
        // nothing; another reading lays it out by its preview kept, before any is asked for.
        @Test func aMoviesShapeIsKeptAcrossFiltersAndReadings() async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider(open: true, shapes: ["phone.mov": 9.0 / 16])
            let store = store(provider)
            let names = ["phone.mov"] + self.names("x", 6)
            let (tab, probe, pane) = try await open(harness, names, view: .viewAsPreviewRows, store: store)
            let previews = try #require(pane as? PreviewsViewController)
            func movie() -> Int? { tab.content.entries.firstIndex { $0.name == "phone.mov" } }
            // Its header unreadable (not a movie), its shape is its preview's, drawn inside its place at first.
            #expect(
                await waitUntil {
                    probe.layout()
                    return movie().flatMap { previews.places.aspect(ofItem: $0) }.map { abs($0 - 9.0 / 16) < 0.01 }
                        ?? false
                })
            let moves = previews.lateSettles
            filter("x", tab, harness, probe)
            // Its preview let go of meanwhile (memory short): the shape learned stays.
            store.dropCached()
            filter("", tab, harness, probe)
            let index = try #require(movie())
            #expect(abs(laidOut(previews, index) - 9.0 / 16) < 0.05, "laid out at its shape at once")
            #expect(await waitUntil { !store.hasPendingLoads && !previews.hasPendingLateShapes })
            await drainMainQueue()
            probe.layout()
            #expect(previews.lateSettles == moves)
            #expect(abs(laidOut(previews, index) - 9.0 / 16) < 0.05)

            tab.perform(.refreshOrApplySearchSort)
            #expect(await waitUntil { provider.checks > 0 && !store.hasPendingLoads && !previews.hasPendingLateShapes })
            await drainMainQueue()
            probe.layout()
            #expect(abs(laidOut(previews, try #require(movie())) - 9.0 / 16) < 0.05)
            #expect(previews.lateSettles == moves)

            tab.content.folderWasUnwatched()
            previews.reload(scrollToTop: false)
            probe.layout()
            #expect(abs(laidOut(previews, try #require(movie())) - 9.0 / 16) < 0.05)
            await harness.close()
        }

        // A movie edited into another shape takes it once its preview is checked against the file; one that no longer
        // has a preview is laid out 16:9 again. Its old picture, shown meanwhile, says nothing of its shape.
        @Test func aMovieChangedTakesTheShapeOfItsNewPreview() async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider(open: true, shapes: ["film.mov": 9.0 / 16])
            let store = store(provider)
            let names = ["film.mov"] + self.names("x", 5)
            let (tab, probe, pane) = try await open(harness, names, view: .viewAsPreviewRows, store: store)
            let previews = try #require(pane as? PreviewsViewController)
            let index = try #require(tab.content.entries.firstIndex { $0.name == "film.mov" })
            let key = DiskPath(tab.content.entries[index].path.string)
            func shape() -> Double {
                probe.layout()
                return laidOut(previews, index)
            }
            #expect(
                await waitUntil {
                    probe.layout()
                    return previews.places.aspect(ofItem: index).map { abs($0 - 9.0 / 16) < 0.01 } ?? false
                })
            // Edited into a film's shape, wider than its place: laid out by it with the rows after it.
            provider.change("film.mov", to: 2.0)
            previews.filesChanged(paths: [key])
            #expect(await waitUntil { abs(shape() - 2.0) < 0.05 })
            // No preview any more: 16:9 again.
            provider.change("film.mov", to: nil)
            previews.filesChanged(paths: [key])
            #expect(await waitUntil { abs(shape() - 16.0 / 9) < 0.05 })
            await harness.close()
        }

        // Shapes that come together, as the items of a screen are made with their previews kept, are taken in at once:
        // one pass for them all.
        @Test func lateShapesThatComeTogetherAreTakenInOnce() async throws {
            let harness = try ExplorerHarness.windowless()
            let provider = GatedPreviewProvider(open: true)
            let store = store(provider)
            let names = self.names("x", 12)
            let (tab, probe, pane) = try await open(harness, names, view: .viewAsPreviewRows, store: store)
            let previews = try #require(pane as? PreviewsViewController)
            #expect(
                await waitUntil {
                    probe.layout()
                    return probe.previewItems.count == names.count && !store.hasPendingLoads
                        && !previews.hasPendingLateShapes
                })
            await drainMainQueue()
            let before = previews.lateSettles
            for entry in tab.content.entries.prefix(6) {
                previews.pictureShapeKnown(of: DiskPath(entry.path.string), size: NSSize(width: 100, height: 200))
            }
            #expect(await waitUntil { previews.lateSettles > before && !previews.hasPendingLateShapes })
            await drainMainQueue()
            #expect(previews.lateSettles == before + 1)
            await harness.close()
        }
    }
}
