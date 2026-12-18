// Checks what a viewer's file tracking tells the viewer of the file it shows: a sidecar changed beside a picture, a
// file changed, deleted or renamed by another app, moved by Browsey, and nothing while a save writes it
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

/// A viewer as the tracking sees it, noting what it is told.
@MainActor
private final class TrackedViewer: ViewerFileTrackingHost {
    var path: DiskPath?
    var showsSeveralItems = false
    var isSaving = false
    var knownModified: Date?
    var moved: [String] = []
    lazy var onMoved: (DiskPath, DiskPath) -> Void = { [unowned self] old, new in moved.append("\(old) → \(new)") }
    var sidecarChecks = 0
    var changes: [Date?] = []
    var went: [ViewerController.GoneFile] = []
    var cameBack = 0
    var shownMoves: [String] = []
    var besideFollowed: [[PathMove]] = []
    var severalFollowed: [[PathMove]] = []
    var saveMoves: [String] = []

    func sidecarMayHaveChanged() { sidecarChecks += 1 }
    func fileChangedOnDisk(modified: Date?) { changes.append(modified) }
    func fileWent(_ how: ViewerController.GoneFile) { went.append(how) }
    func fileCameBack() { cameBack += 1 }
    func shownFileMoved(from old: DiskPath, to new: DiskPath) {
        path = new
        shownMoves.append("\(old) → \(new)")
    }
    func shownLinkMoved(to new: DiskPath) { path = new }
    func showMovedBeforeRead(_ path: DiskPath) { self.path = path }
    func saveTargetMoved(from old: DiskPath, to new: DiskPath) { saveMoves.append("\(old) → \(new)") }
    func followPicturesBeside(_ moves: [PathMove]) { besideFollowed.append(moves) }
    func followSeveral(_ moves: [PathMove]) { severalFollowed.append(moves) }
    func refreshChrome() {}
}

/// Folder watches as the tests drive them: each is told of a change only when a test says so, and begins at once.
@MainActor
private final class Watches {
    private(set) var folders: [String] = []
    private var listeners: [(id: Int, onChange: @MainActor (String?) -> Void)] = []
    private var next = 0

    func watch(
        _ folder: String, onChange: @escaping @MainActor (String?) -> Void, onFail: @escaping @MainActor () -> Void,
        onStart: @escaping @MainActor () -> Void
    ) -> @Sendable () -> Void {
        next += 1
        let id = next
        folders.append(folder)
        listeners.append((id, onChange))
        onStart()
        return { [weak self] in MainActor.assumeIsolated { self?.listeners.removeAll { $0.id == id } } }
    }

    var watching: Int { listeners.count }

    func tell(_ name: String?) {
        for listener in listeners { listener.onChange(name) }
    }
}

@MainActor
struct ViewerFileTrackingTests {
    private struct Shown {
        let folder: TemporaryDirectory
        let path: String
        let viewer: TrackedViewer
        let tracking: ViewerFileTracking
        let watches: Watches
    }

    /// `name` written in a folder of its own and shown, as the viewer shows a file once it is read: watched, its date
    /// known, and the first look at the disk (as its watch begins) answered.
    private func shown(_ name: String) async throws -> Shown {
        let folder = try TemporaryDirectory.shallow(prefix: "viewer-tracking")
        let path = folder.appending(name).path
        try Data("one".utf8).write(to: URL(fileURLWithPath: path))
        let viewer = TrackedViewer()
        viewer.path = DiskPath(path)
        viewer.knownModified = try modified(path)
        let tracking = ViewerFileTracking()
        tracking.host = viewer
        let watches = Watches()
        tracking.watchFolder = { watches.watch($0.string, onChange: $1, onFail: $2, onStart: $3) }
        tracking.took(ViewerFile(path: DiskPath(path), content: .other, modified: viewer.knownModified, size: 3))
        tracking.watch(DiskPath(path))
        #expect(await waitUntil { tracking.diskChecksInFlight == 0 })
        return Shown(folder: folder, path: path, viewer: viewer, tracking: tracking, watches: watches)
    }

    private func modified(_ path: String) throws -> Date? {
        try URL(fileURLWithPath: path).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    /// The file written by another app, dated a minute after it was.
    private func writtenByAnotherApp(_ path: String) throws {
        let before = try #require(try modified(path))
        try Data("two".utf8).write(to: URL(fileURLWithPath: path))
        try FileManager.default.setAttributes([.modificationDate: before.addingTimeInterval(60)], ofItemAtPath: path)
    }

    // A sidecar written beside the picture shown, whatever the spelling of its name, has the picture look at its
    // sidecars; the disk isn't asked about the picture itself, which didn't change. The picture written itself is.
    @Test func aSidecarChangedBesideAPictureIsToldAndThePictureIsntCheckedForIt() async throws {
        let shown = try await shown("IMG_1.jpg")
        defer { shown.folder.remove() }
        shown.watches.tell("img_1.JPG.xmp")
        shown.watches.tell("IMG_1.xmp")
        #expect(shown.viewer.sidecarChecks == 2)
        #expect(shown.tracking.diskChecksInFlight == 0 && shown.viewer.changes.isEmpty)

        try writtenByAnotherApp(shown.path)
        shown.watches.tell("IMG_1.jpg")
        #expect(await waitUntil { shown.viewer.changes.count == 1 })
        #expect(shown.viewer.changes == [try modified(shown.path)])
        #expect(shown.viewer.sidecarChecks == 2)
    }

    // A PDF another app deleted while it shows is gone, and the viewer told once, however often its folder changes
    // after.
    @Test func aPDFDeletedWhileShownIsGoneAndToldOnce() async throws {
        let shown = try await shown("manual.pdf")
        defer { shown.folder.remove() }
        try FileManager.default.removeItem(atPath: shown.path)
        shown.watches.tell("manual.pdf")
        #expect(await waitUntil { shown.tracking.gone == .missing })
        shown.watches.tell(nil)
        #expect(await waitUntil { shown.tracking.diskChecksInFlight == 0 })
        #expect(shown.viewer.went == [.missing])
        #expect(shown.viewer.moved.isEmpty)
    }

    // A file another app renamed is found by what it is, and shown, watched and saved where it is now.
    @Test func aFileRenamedByAnotherAppIsFollowedByWhatItIs() async throws {
        let shown = try await shown("a.txt")
        defer { shown.folder.remove() }
        let renamed = shown.folder.appending("b.txt").path
        try FileManager.default.moveItem(atPath: shown.path, toPath: renamed)
        shown.watches.tell("a.txt")
        #expect(await waitUntil { shown.viewer.path == DiskPath(renamed) })
        #expect(shown.tracking.file?.path == DiskPath(renamed) && shown.tracking.filePath == DiskPath(renamed))
        #expect(shown.viewer.shownMoves == ["\(shown.path) → \(renamed)"])
        #expect(shown.viewer.moved == ["\(shown.path) → \(renamed)"])
        #expect(shown.viewer.saveMoves == ["\(shown.path) → \(renamed)"])
        #expect(shown.viewer.went.isEmpty && shown.tracking.gone == nil)
        #expect(shown.watches.watching == 1, "the watch before stopped")
    }

    // A picture renamed by Browsey: the pictures shown beside it are given the write's moves, and the picture goes on
    // where the write says it is now, its identity taken there, without being told it changed or went. Its watch,
    // begun where it is now, then looks at the disk as each watch does.
    @Test func aPictureRenamedByBrowseyGoesOnWhereTheWriteSaysAndTellsThePicturesBeside() async throws {
        let shown = try await shown("select.jpg")
        defer { shown.folder.remove() }
        let renamed = shown.folder.appending("kept.jpg").path
        try FileManager.default.moveItem(atPath: shown.path, toPath: renamed)
        let moves = [PathMove(from: DiskPath(shown.path), to: DiskPath(renamed))]
        shown.tracking.follow(moves)
        #expect(shown.viewer.besideFollowed.count == 1 && shown.viewer.besideFollowed[0].first?.to == DiskPath(renamed))
        #expect(shown.viewer.path == DiskPath(renamed) && shown.tracking.file?.path == DiskPath(renamed))
        #expect(shown.viewer.moved == ["\(shown.path) → \(renamed)"])
        #expect(shown.tracking.file?.identity != nil)
        #expect(await waitUntil { shown.tracking.diskChecksInFlight == 0 })
        #expect(shown.viewer.went.isEmpty && shown.viewer.changes.isEmpty)
    }

    // Several shown have no file of their own: Browsey's moves go to them, and their folder's changes ask nothing of
    // the disk.
    @Test func severalShownFollowTheirMovesAndAskTheDiskNothing() async throws {
        let shown = try await shown("a.jpg")
        defer { shown.folder.remove() }
        shown.viewer.showsSeveralItems = true
        let moves = [PathMove(from: DiskPath(shown.path), to: DiskPath(shown.folder.appending("b.jpg").path))]
        shown.tracking.follow(moves)
        #expect(shown.viewer.severalFollowed.count == 1 && shown.viewer.shownMoves.isEmpty)
        try writtenByAnotherApp(shown.path)
        shown.watches.tell("a.jpg")
        #expect(shown.tracking.diskChecksInFlight == 0 && shown.viewer.changes.isEmpty)
    }

    // A look at the disk under way as a save begins is set aside: its answer, from before the save's own write, is
    // never taken for another app's change.
    @Test func aLookAtTheDiskUnderWayAsASaveBeginsIsSetAside() async throws {
        let shown = try await shown("a.txt")
        defer { shown.folder.remove() }
        try writtenByAnotherApp(shown.path)
        shown.tracking.changedOnDisk()
        #expect(shown.tracking.diskChecksInFlight == 1)
        shown.tracking.setAsideChecksBegun()
        #expect(await waitUntil { shown.tracking.diskChecksInFlight == 0 })
        await drainMainQueue()
        #expect(shown.viewer.changes.isEmpty)
    }

    // While a save writes the file, its folder's changes are its own: the disk is looked at once it ends, not before.
    @Test func aSaveUnderWayHoldsBackTheLookAtTheDisk() async throws {
        let shown = try await shown("a.txt")
        defer { shown.folder.remove() }
        shown.viewer.isSaving = true
        try writtenByAnotherApp(shown.path)
        shown.watches.tell("a.txt")
        #expect(shown.tracking.diskChecksInFlight == 0 && shown.viewer.changes.isEmpty)
        shown.viewer.isSaving = false
        shown.tracking.changedOnDisk()
        #expect(await waitUntil { shown.viewer.changes.count == 1 })
    }
}
